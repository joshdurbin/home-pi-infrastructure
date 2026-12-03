# OpenSearch

The cluster's log store and shared search cluster. Why OpenSearch, the shipper, topology and retention:
[ADR 0009](../../docs/adr/0009-opensearch-shared-log-and-search-store.md). This file covers how it is put together
and operated.

**Not Kibana** - Elastic revoked Kibana's OSS license in 2021; OpenSearch forked it into a
separately-maintained product called OpenSearch Dashboards. Same job, different name.

## Layout

The OpenSearch Kubernetes Operator reconciles the cluster ([ADR 0013](../../docs/adr/0013-prefer-operators.md)).

Two Argo CD Applications ([ADR 0008](../../docs/adr/0008-sync-waves-and-split-applications.md)): `opensearch-operator`
(`application.yaml`, wave 1) installs the operator and CRDs; `opensearch` (`cluster/application.yaml`, wave 2) installs
Vector and the custom resources.

Everything OpenSearch-specific is a custom resource in `apps/opensearch/manifests/`, reconciled by the
operator:

- **`cluster.yaml`** (`OpenSearchCluster`) - the `client` and `data` node pools (each with Longhorn PVCs) and Dashboards.
- **`ism-policy.yaml`** (`OpenSearchISMPolicy`) - log retention.
- **`index-template.yaml`** (`OpensearchIndexTemplate`) - replica count and mappings for `logs-*`.
- **`users.yaml`** - per-consumer users, roles and bindings.

All three custom resources were validated against the operator's own bundled CRD schemas
(`opensearch.org_opensearchclusters.yaml` etc., extracted from the chart) with `jsonschema` before being
committed - not just guessed from examples.

**Before the first deploy**, set `opensearch_admin_password` in the Vault
([setup](../../README.md#setup-one-time)).

## Security

- **`opensearch_admin_password`** (Vault, `group_vars/all/main.yaml`) + a fixed `opensearch_admin_username: admin`
  (`group_vars/all/cluster_secrets.yaml`, non-secret) are seeded into an `opensearch-admin-credentials`
  Secret by `k8s_secrets`. `cluster.yaml`'s `security.config.adminCredentialsSecret` and
  `dashboards.opensearchCredentialsSecret` both reference it, and so does
  `apps/opensearch/values-vector.yaml`'s Vector config (via `envFrom` + `${username}`/`${password}`
  interpolation in its sink `auth` blocks) - one credential, three consumers.
- **Dashboards' own TLS is independently toggleable** from the cluster's (confirmed via the CRD schema:
  `dashboards.tls.enable` is a separate field from `security.tls.http.enabled`) - kept **off**
  (`tls.enable: false`), since Tailscale still terminates TLS for browser access here, same as every
  other UI. Dashboards still authenticates to the (TLS+auth-secured) OpenSearch backend behind it using
  the same credentials Secret - that leg isn't optional.
- **Vector** trusts the operator's self-signed cert (`tls.verify_certificate: false` - there's no real
  CA here, and nothing outside the cluster ever talks to `https://opensearch:9200` directly) and
  authenticates with basic auth over that TLS connection.

## Scaling

- **Run lean** (one of each, no redundancy): `replicas: 1` for the pools and Dashboards and
  `number_of_replicas: 0` in `manifests/index-template.yaml`, then once for existing indices
  `PUT logs-*,logs-host-*/_settings {"index":{"number_of_replicas":0}}`.
- **Scale down safely**: never just lower `replicas` - with index replicas at 0 the operator removes the pod
  before its shards move and the cluster goes red (this happened once). Exclude the node from allocation first
  (`PUT _cluster/settings {"persistent":{"cluster.routing.allocation.exclude._name":"opensearch-data-1"}}`), wait
  until `_cat/shards` shows nothing on it, then lower `replicas`, then clear the setting (`null`). For the client
  pool also `POST _cluster/voting_config_exclusions?node_names=opensearch-client-1` first and `DELETE` it after.
- **Cosmetic yellow**: with one data node two internal ISM system-index replicas can't allocate (that index is
  protected, so it can't be edited); it clears with two data nodes.
- Leftover PVCs (`data-opensearch-*-1`) from a scale-down are not removed automatically.

## Log shipping

Vector (chart from `https://helm.vector.dev`) has two sinks, container and host logs, to `https://opensearch:9200`
with daily `logs-*` / `logs-host-*` indices. Memory and I/O are bounded for the Pi 4Bs (see the comments in
`values-vector.yaml`).

**Existing indices**: the index template applies to new indices only. Raise older ones once with
`PUT logs-*,logs-host-*/_settings {"index":{"number_of_replicas":1}}`.

## Metrics

The `prometheus-exporter` plugin (`general.pluginsList` in `cluster.yaml`, version-matched to OpenSearch; changing it
restarts the nodes) serves `/_prometheus/metrics` on 9200. `manifests/vmservicescrape.yaml` scrapes it over HTTPS with
the admin Secret. Dashboard: grafana.com 20827.

## Consumers and their users

Nothing but the operator and Dashboards uses the admin credentials. Each consumer has its own user, role and
binding in `manifests/users.yaml`, with a password Secret seeded by Ansible (see
`group_vars/all/cluster_secrets.yaml`; run `make deploy-secrets` after changing it):

| User | Role | Can do |
|---|---|---|
| `vector` | `vector-logs-writer` | create/write `logs-*` only |
| `temporal` | `temporal-visibility` | everything on `temporal_visibility*`, plus index-template calls |

To add a consumer: a Secret (here, plus a copy in its namespace), a user/role/binding triple, and an egress rule to
`opensearch:9200` if its namespace has a NetworkPolicy.

## Resource footprint

About 7Gi of container memory limits: client 2 x 1536Mi + data 2 x 1536Mi + dashboards 2 x 512Mi, plus the operator
(256Mi); half the OpenSearch part when run lean.

## VictoriaLogs is scaled to zero, not removed

To bring it back, restore the replica counts, the Grafana datasource, the Ingress and the sinks.
`apps/victoria-logs/` sets `replicaCount: 0` on the server and the vlagent and excludes the Grafana datasource
ConfigMap, so its 5Gi PVCs, config, Ingress/Service (commented) and the `vlogs`/`vlogs_host` Vector sinks (git history)
remain. Delete the app (and `kubectl -n monitoring delete pvc -l app.kubernetes.io/instance=vls`) to reclaim the space.

## Taking OpenSearch down again

Exclude the four files with a `directory.exclude` on the `apps/opensearch/manifests` source in
`cluster/application.yaml` (`replicas: 0` doesn't work: the operator can't remove the last master-eligible voter).
The operator deletes the pods **and the PVCs** (a fresh cluster on return - the indices are gone). The ISM policy and
index template carry finalizers; if the prune hangs, clear them with
`kubectl -n opensearch patch <kind>/<name> --type=merge -p '{"metadata":{"finalizers":null}}'`.
