---
name: bump-versions
description: Review and update container images and Helm charts in this cluster, driven by upstream releases and Trivy findings. Use when asked to check for updates, patch CVEs or bump a specific app.
---

# Bump versions

1. **Inventory.** Versions live in two places:
   - Chart: `targetRevision` in `apps/<app>/application.yaml` (and `apps/opensearch/cluster/application.yaml`, `apps/victoria-logs/application.yaml` hold two charts).
   - Image: `tag:` in `apps/<app>/values.yaml` (or `manifests/*.yaml` for redis, proxysql, opensearch `version`).
   - Outside `apps/`: Argo CD chart in `roles/argocd/defaults/main.yaml`, k3s in `group_vars/k3s_cluster/k3s.yaml` (use skill `upgrade-k3s`).
   - Running state: `kubectl get pods -A -o jsonpath='{..image}' | tr ' ' '\n' | sort -u`.
2. **Upstream.** Charts: `helm repo add/update` then `helm search repo <repo>/<chart>` (repo URLs are in each `application.yaml`).
   Images: GitHub `releases/latest` (unauthenticated `curl` works; `gh` may not be logged in). Many charts lag the app: override the image tag
   in `values.yaml` if the chart pins an older one.
3. **Trivy.** Reports are in-cluster:
   `kubectl get vulnerabilityreports -A -o json` and filter `summary.criticalCount/highCount`. Prioritise critical, then images
   with fixes available. Findings in an upstream image are fixed only by an upstream release.
   Trivy only sees packages inside images. Also read published advisories:
   - GitHub: `https://api.github.com/repos/<owner>/<repo>/security-advisories` (60 requests an hour unauthenticated).
   - Elsewhere: the Kubernetes official CVE feed, postgresql.org/support/security, tailscale.com/security-bulletins,
     Grafana release notes.
   - Compare the **running** version with the pin. A pin can be ahead of the cluster until its Make target is run
     (Argo CD was, December 2026).
4. **Risk tiers.**
   - Inspect the workload, PVCs and external databases for each candidate. Check for schema migrations, rollback compatibility and data that must survive an upgrade. Open WebUI keeps Postgres data and files on a PVC. Zot stores locally built images alongside its pull-through cache. For each locally built artifact, verify a recovery or rebuild path.
   - Careful: operators and CRDs (CNPG, redis-operator, opensearch-operator, prometheus CRDs), OpenSearch minor (check cluster green first),
     Longhorn (needs k8s support; replaces CSI images), Temporal (schema), Argo CD (apply via `make deploy-argocd`).
   - Special: Postgres image is pinned by digest (re-pull the tag, update the digest in `apps/postgres/cluster/cluster.yaml`); ProxySQL operator image is
     built into Zot (`make build-proxysql-operator`) and must be rebuilt when its chart `targetRevision` moves.
5. **Read release notes** for minor/major jumps (DNS, auth, schema, CRD changes).
6. For an update review, report current and proposed versions, fixes, migration risks and the verification plan. Stop there. For requested edits, update the pins and inspect the rendered changes. When deploying, commit the version changes, push to master, refresh the affected Applications and check their sync and health status. Apply Ansible-managed chart upgrades through their Make targets.
7. Re-check telemetry opt-outs for the upgraded services (ADR 0006): new versions add new phone-home calls.

WARNING: do not bump several operators or stateful apps in one commit; separate them so a failure is attributable.
