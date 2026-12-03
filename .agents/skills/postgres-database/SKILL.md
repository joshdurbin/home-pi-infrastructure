---
name: postgres-database
description: Add a database and login role for a new app on the shared CloudNativePG cluster, with credentials and network access. Use when an app needs Postgres.
---

# Add a database

Apps use the shared `postgres` cluster in namespace `postgres` and connect **only** through the PgBouncer poolers
`postgres-pooler-rw` (and `-ro` for read-only users). Never point an app at `postgres-rw` directly (ADR 0004).

For a review, trace the role, Secret references, pooler and network policy and report gaps. Apply the following steps when provisioning a database.

1. `apps/postgres/manifests/<app>-database.yaml`: a `DatabaseRole` (login, `passwordSecret: <app>-db-credentials`) and a `Database` (owner = role).
   Copy `flagsmith-database.yaml`. Extensions: list them on the `Database` (see `open-webui-database.yaml` for pgvector).
2. Credentials: add `<app>_db_password` to the Vault, and entries in `group_vars/all/cluster_secrets.yaml` for (a) the basic-auth Secret
   `<app>-db-credentials` in namespace `postgres` and (b) the app's own Secret/URL in its namespace. Trim values. `make deploy-secrets`.
3. NetworkPolicy: the app's egress must allow the pooler on 5432 in namespace `postgres`. Postgres pods accept ingress only from poolers,
   the CNPG operator and vmagent; if a new client truly needs direct access, edit `apps/postgres/manifests/networkpolicy.yaml` and explain why.
4. Connect via `postgres-pooler-rw.postgres.svc`; session pooling mode is in use, so prepared statements and `SET` work.
5. GRANTs beyond ownership are the app's job (migrations/init SQL).
6. Verify: `kubectl -n postgres get databases.postgresql.cnpg.io,databaseroles.postgresql.cnpg.io` show applied, then check app logs.

Notes: no backups exist, so treat data as replicated-but-not-backed-up. Failover and storage-mode procedures are in `docs/OPERATIONS.md#postgres-cloudnativepg`.
