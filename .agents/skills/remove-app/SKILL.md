---
name: remove-app
description: Remove an application and optionally its data from the cluster and repository. Use when asked to remove, delete or decommission an app, or to stop one while keeping it.
---

# Remove an application

First decide: **stop** it (keep recipe and data) or **remove** it. For stopping, set its replicas to 0 and comment out
its Ingress and Homepage entry; nothing else.

Deleting data is permanent (there are no backups). List what exists and get explicit approval before step 3.

## Order

Git removal does not remove data. In order:

1. Delete `apps/<app>/`, its database manifests, OpenSearch user, Ingress, Homepage entry, entries in
   `group_vars/all/cluster_secrets.yaml`, Vault values and docs. Commit, push, refresh.
2. Wait until the Application is gone, then remove its AppProject entries and run `make deploy-argocd`.
3. *(destructive)* Database and role, Temporal namespace, OpenSearch indices, Secrets seeded by Ansible (they are not
   pruned), the Kubernetes namespace. Logs and metrics expire after 7 days, or delete them as in `docs/OPERATIONS.md`.

## Find everything

`grep -rni <app>` in the repo, then check live: Postgres databases, roles and extensions; Temporal namespaces and
schedules; OpenSearch indices, users and roles; `kubectl get secrets,ns -A`; VictoriaMetrics series.

- Database resources are reclaim `retain`. Check whether the app was the only user of an extension or image variant.
- Temporal schedules keep firing after the workers are gone.
- App logs sit in shared daily `logs-*` indices. Let 7-day retention remove them: deleting by query was very slow,
  and deleting an index removes every app's logs.

## Verify

Argo CD applications Synced and Healthy; nothing left for the name in the cluster or repo.
