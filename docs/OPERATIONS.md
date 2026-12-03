# Operations guide

How to operate what the cluster's operators manage. Design and configuration are in [REFERENCE.md](REFERENCE.md);
reasons are in the [ADRs](adr/README.md). Run commands from a machine with the cluster's kubeconfig.

## Ground rules

- **Argo CD reverts manual edits** (`selfHeal`, `prune`). To change a custom resource, change git. Imperative actions
  (failover, restart, queries, deleting leftover data) are fine because they don't edit what git declares.
- Do one disruptive action at a time and confirm health before the next ([ADR 0007](adr/0007-one-node-at-a-time-availability-model.md)).
- **There are no backups.** Anything deleted here is gone.
- WARNING: commands marked *(destructive)* delete data. Check the target first.

| Operator | Manages | Namespace of operator |
|---|---|---|
| [CloudNativePG](#postgres-cloudnativepg) | Postgres, PgBouncer, roles, databases | `cnpg-system` |
| [Redis (OT-Container-Kit)](#redis) | replication and Sentinel | `redis-operator` |
| [OpenSearch](#opensearch) | cluster, users, roles, index templates, retention | `opensearch` |
| [VictoriaMetrics](#victoriametrics) | metrics cluster, agents, alerting, scrapes | `monitoring` |
| [Longhorn](#longhorn) | volumes and replicas | `longhorn` |
| [Tailscale](#tailscale-operator) | tailnet Ingresses and proxies | `tailscale` |
| [Trivy](#trivy-operator) | image and config scanning | `trivy-system` |
| [ProxySQL](#proxysql-scaled-to-zero) | scaled to zero | `proxysql-system` |

Also here: [Temporal](#temporal), [Argo CD](#argo-cd), [nodes and k3s](#nodes-and-k3s), [removing an app](#remove-an-application).

## Postgres (CloudNativePG)

Cluster `postgres` in namespace `postgres`. Needs the `kubectl cnpg` plugin.

### Health

```bash
# Cluster + pooler health
kubectl -n postgres get cluster,pooler,pods

# Which pod is currently primary
kubectl -n postgres get cluster postgres -o jsonpath='{.status.currentPrimary}'

# CNPG's own view of the cluster
kubectl -n postgres cnpg status postgres   # requires the kubectl-cnpg plugin

# Poolers actually reachable
kubectl -n postgres get svc postgres-pooler-rw postgres-pooler-ro
```

### Failover and switchover

CNPG fails over on its own. To trigger it:

```bash
kubectl cnpg status postgres -n postgres                  # who is primary, replication state

# Planned switchover: clean, no data loss, the old primary becomes the replica
kubectl cnpg promote postgres <replica-instance> -n postgres        # e.g. postgres-2

# Crash simulation: kill the primary and let CNPG fail over
kubectl -n postgres delete pod <primary-instance>                   # add --grace-period=0 --force for a hard kill
watch kubectl cnpg status postgres -n postgres          # or re-run status until healthy
```
Done when `status` shows a healthy primary and a streaming replica again. The `postgres-rw` Service and the
`postgres-pooler-rw` PgBouncer follow the new primary on their own; apps reconnect without config changes. A failover
takes a few seconds to tens of seconds (`failoverDelay: 0`); a planned `promote` is quicker.

### Restart

```bash
kubectl cnpg restart postgres -n postgres   # rolling restart
kubectl cnpg reload postgres -n postgres    # reload configuration
```

### SQL shell

```bash
P=$(kubectl -n postgres get cluster postgres -o jsonpath='{.status.currentPrimary}')
kubectl -n postgres exec -it $P -c postgres -- psql -U postgres
```

### Add a database or role

Declare `DatabaseRole` and `Database` resources: [postgres-database skill](../.agents/skills/postgres-database/SKILL.md).

### Drop a database or role *(destructive)*

Both are reclaim `retain`: removing the resource from git keeps the data. Remove it from git first, sync, then in the
SQL shell:
```sql
DROP DATABASE <name> WITH (FORCE);
DROP ROLE <name>;
```
Then delete its `<app>-db-credentials` Secret.

### Change the image

Change tag and digest of `imageName` in `apps/postgres/cluster/cluster.yaml`, commit and push. The replica rolls
first, then a switchover. Before leaving an image that provides extensions, check every database:
`select extname, extversion from pg_extension;`

### Switch storage mode

From one storage component to the other (e.g. `local` -> `longhorn`). The
database stays up throughout (one instance at a time), but redundancy is reduced while a replacement
instance is rebuilding:
1. Flip the component line in `apps/postgres/cluster/kustomization.yaml`, commit, push, let Argo CD sync.
   Existing pods keep their old PVCs and stay where they are; CNPG may roll them once for the changed spec.
2. Replace the **replica** first: find it (`kubectl cnpg status postgres -n postgres`), then delete its PVC
   and pod: `kubectl -n postgres delete pvc <replica> --wait=false && kubectl -n postgres delete pod
   <replica>`. CNPG recreates it as a new instance (next serial number) on the new StorageClass and
   rebuilds it from the primary. Wait until `kubectl cnpg status` shows it streaming and healthy.
3. Switch over: `kubectl cnpg promote postgres <new-instance> -n postgres`. Confirm the apps are fine.
4. Replace the old primary the same way as step 2 (delete its PVC and pod); wait for the rebuild.
5. Done when both instances' PVCs show the new StorageClass: `kubectl -n postgres get pvc`.
There is no WAL archive or backup, so confirm both instances are healthy between steps.

## Redis

Namespace `redis`: `blocky-cache`, `searxng-cache` and one shared Sentinel.

### Health

```bash
# Cluster health
kubectl -n redis get pods,pvc,redisreplication,redissentinel

# Which pod is master right now
kubectl -n redis get redisreplication blocky-cache

# Does the shared Sentinel monitor all three groups?
kubectl -n redis exec redis-sentinels-sentinel-0 -- redis-cli -p 26379 sentinel masters | grep -A1 '^name'

# Actual Service names the operator created (don't assume - check)
kubectl -n redis get svc

# Confirm Blocky actually connected (look for "sentinel: new master=..." not "no such host")
kubectl -n blocky logs deployment/blocky | grep -i redis
```

### Failover

Sentinel fails over on its own. To trigger it:

```bash
NS=redis
CACHE=blocky-cache                                        # or searxng-cache

# Which pod is master now (the redis-role label is maintained by the operator)
kubectl -n $NS get pods -l app=$CACHE,redis-role=master
kubectl -n $NS exec redis-sentinels-sentinel-0 -- redis-cli -p 26379 sentinel get-master-addr-by-name $CACHE

# Ask Sentinel to fail over to the replica
kubectl -n $NS exec redis-sentinels-sentinel-0 -- redis-cli -p 26379 sentinel failover $CACHE

# Crash simulation instead: delete the master pod
kubectl -n $NS delete pod $(kubectl -n $NS get pods -l app=$CACHE,redis-role=master -o name | cut -d/ -f2)
```
After a few seconds the `redis-role=master` label and `get-master-addr-by-name` point at the other pod. Blocky
discovers the new master through Sentinel and SearXNG follows the `searxng-cache-master` Service; neither needs a
change. Check `sentinel master $CACHE` shows `num-slaves 1` once the old master has rejoined as the
replica.

### Sentinel crashes with `Duplicate master name`

A sentinel container restarted in place. Delete the pod to get a fresh volume:
`kubectl -n redis delete pod redis-sentinels-sentinel-<n>`.

## OpenSearch

Custom resources are in `apps/opensearch/manifests/`. API calls need the admin password:

```bash
kubectl -n opensearch port-forward svc/opensearch 9200:9200 &
os() { curl -sk -u admin "https://localhost:9200$@"; }   # prompts for the password
```

### Health

```bash
kubectl -n opensearch get opensearchclusters,pods,pdb
os '/_cluster/health?pretty'
os '/_cat/nodes?v'
os '/_cat/indices?v&s=index'
os '/_cat/shards?v' | grep -v STARTED
os '/_cluster/allocation/explain?pretty'   # why a shard is unassigned
```

### Restart, upgrade, scale

The operator restarts one node at a time and waits for green. Data-node draining is off
([ADR 0013](adr/0013-prefer-operators.md)). Never just lower `replicas`: follow
[Scaling](../apps/opensearch/README.md#scaling).

### Users, retention, removal

[Add a consumer](../apps/opensearch/README.md#consumers-and-their-users). Retention is
`manifests/ism-policy.yaml`. [Taking the cluster down](../apps/opensearch/README.md#taking-opensearch-down-again).

### Delete data *(destructive)*

```bash
os '/<index>' -X DELETE
os '/logs-*/_delete_by_query?conflicts=proceed&wait_for_completion=false' -X POST \
  -H 'Content-Type: application/json' -d '{"query":{"term":{"kubernetes.pod_namespace.keyword":"<namespace>"}}}'
os '/_tasks/<task id>?pretty'   # progress
```

## VictoriaMetrics

```bash
kubectl -n monitoring get vmcluster,vmagent,vmalert,vmalertmanager,pods
```
Change replicas or retention in `apps/victoria-metrics/values.yaml`. To run lean, lower `replicationFactor` and let it
roll out before scaling `vmstorage` down. New scrape targets are `VMServiceScrape` / `VMPodScrape` resources.

### Delete series *(destructive)*

Needs a POST. Check the selector with the `series` query first.
```bash
kubectl -n monitoring port-forward svc/vmselect-vmks-victoria-metrics-k8s-stack 8481:8481 &
curl -s http://localhost:8481/select/0/prometheus/api/v1/series --data-urlencode 'match[]={namespace="<ns>"}'
curl -X POST http://localhost:8481/delete/0/prometheus/api/v1/admin/tsdb/delete_series --data-urlencode 'match[]={namespace="<ns>"}'
```

## Longhorn

```bash
kubectl -n longhorn get volumes.longhorn.io,nodes.longhorn.io
```
UI: `https://longhorn.<tailnet>.ts.net`.

- **Drain**: allowed while every volume has a second healthy replica. Wait for rebuilds between nodes.
- **Settings**: `defaultSettings` apply only on first install. Patch the live setting as well as git:
  `kubectl -n longhorn patch settings.longhorn.io <name> --type merge -p '{"value":"<value>"}'`
- **Grow a StatefulSet volume**: see "Resizing the volume" under [Zot](REFERENCE.md#local-registry-zot).

## Tailscale operator

Expose a service by adding an Ingress to `apps/tailscale-operator/manifests/ingresses.yaml`.

```bash
kubectl -n tailscale get pods,proxygroup
kubectl -n tailscale logs deployment/operator
kubectl -n tailscale rollout restart statefulset ingress-proxies
```
Symptoms and fixes: [troubleshooting](REFERENCE.md#exposing-uis-via-tailscale-operator).

## Trivy operator

```bash
# Reports across the whole cluster
kubectl get vulnerabilityreports,configauditreports,exposedsecretreports -A

# A specific image's findings
kubectl get vulnerabilityreport -n <namespace> -l trivy-operator.resource.name=<deployment-name> -o yaml
```

To rescan a workload, delete its report; the operator creates a new one:
`kubectl -n <namespace> delete vulnerabilityreport <name>`.

## ProxySQL (scaled to zero)

To bring it back: [REFERENCE](REFERENCE.md#postgres-cloudnativepg), and the reason it was rolled back in
[ADR 0004](adr/0004-postgres-cnpg-with-pgbouncer.md).

## Temporal

Not run by an operator.

```bash
t() { kubectl -n temporal exec deploy/temporal-admintools -- temporal "$@" --address temporal-frontend:7233; }
t operator namespace list
t schedule list -n <namespace>
t schedule toggle -n <namespace> --schedule-id <id> --pause --reason "<why>"
t workflow count -n <namespace>
t operator namespace delete -n <namespace> --yes     # (destructive) also removes schedules and history
```
If `temporal-history` crash-loops with `failed to start ringpop`, restart the four services together:
`kubectl -n temporal rollout restart deploy/temporal-frontend deploy/temporal-history deploy/temporal-matching deploy/temporal-worker`.

## Argo CD

```bash
kubectl -n argocd get applications
kubectl -n argocd annotate applications --all argocd.argoproj.io/refresh=hard --overwrite   # after every push
```
Argo CD itself and its project are applied by Ansible: `make deploy-argocd`.

## Nodes and k3s

- [Node maintenance](REFERENCE.md#node-maintenance): drain, reboot, return.
- [k3s upgrade](../.agents/skills/upgrade-k3s/SKILL.md): `make upgrade-k3s`; server settings: `make reconfigure-k3s`.
- CoreDNS (after a sinkhole change): `kubectl -n kube-system rollout restart deploy/coredns`.

## Remove an application

Git removal does not remove data. In order:

1. Delete `apps/<app>/`, its database manifests, OpenSearch user, Ingress, Homepage entry, entries in
   `group_vars/all/cluster_secrets.yaml`, Vault values and docs. Commit, push, refresh.
2. Wait until the Application is gone, then remove its AppProject entries and run `make deploy-argocd`.
3. *(destructive)* Database and role, Temporal namespace, OpenSearch indices, Secrets seeded by Ansible (they are not
   pruned), the Kubernetes namespace. Logs and metrics expire after 7 days, or delete them as above.

To keep an app but stop it, set its replicas to 0 and comment out its Ingress and Homepage entry.
