# 0014. Grafana is the dashboard system for metrics, not logs

Status: accepted

Date: 2026-10-13 (reconstructed)

## Context

The cluster has several web UIs that can chart or search data.

## Decision

Metrics dashboards live in Grafana, backed by VictoriaMetrics. Logs are searched and visualised in OpenSearch Dashboards ([ADR 0009](0009-opensearch-shared-log-and-search-store.md)); Grafana has no active log datasource.

Grafana runs two replicas with state in the shared Postgres cluster. Dashboards come from the chart, from ConfigMaps in `apps/`, or from grafana.com through `make deploy-dashboards`. Dashboards that should survive a rebuild belong in one of those three, not only in the UI.

## Consequences

Grafana depends on Postgres. VictoriaMetrics' own UI remains useful for ad hoc queries but is not where dashboards are kept. The VictoriaLogs plugin is still installed although its datasource is excluded.

## Evidence

`c191f79` (dashboard import role), `5d2952e` (import leaves hand-edited dashboards alone), `e2e5180` (logs back on OpenSearch). [Grafana values](../../apps/victoria-metrics/values.yaml), [import role](../../roles/grafana_dashboards/README.md).
