# unpoller - UniFi telemetry from the UDM into VictoriaMetrics

[UnPoller](https://github.com/unpoller/unpoller) (one pod, namespace `unpoller`) logs in to the UniFi Network application
on the UDM (`https://192.168.1.1`), reads sites, gateway, switches, access points and clients with GET requests only, and
serves them on `:9130/metrics` (prefix `unpoller_`). vmagent scrapes it into VictoriaMetrics.

- **Configuration**: `UP_<SECTION>_<KEY>` environment variables in `values.yaml`. Prometheus output on; InfluxDB (on by
  default upstream) and Loki off; self-signed certificate accepted; DPI off. Keep `UP_UNIFI_DEFAULT_TIMEOUT` set, or an
  unreachable controller hangs startup.
- **Network**: egress to DNS and `192.168.1.1:443` only; only `monitoring` may reach `:9130`.

## Credential

1. UniFi Network > Settings > Control Plane > Integrations: create an API key. Without API keys, use a local read-only
   account and change the `cluster_secrets.yaml` entry to `UP_UNIFI_DEFAULT_USER` / `UP_UNIFI_DEFAULT_PASS`.
2. `printf '%s' '<key>' | ansible-vault encrypt_string --stdin-name unifi_poller_api_key`, paste into
   `group_vars/all/main.yaml`.
3. `make deploy-secrets`.

## Check

`kubectl -n unpoller logs deploy/unpoller` should show no auth errors (401/403 means a wrong or under-privileged key).
Query `unpoller_device_info` in Grafana. Dashboards (grafana.com 11311-11315) come from `make deploy-dashboards`.

## Tuning

- Per-client deep packet inspection: set `UP_UNIFI_DEFAULT_SAVE_DPI: "true"` in `values.yaml` (about 150 extra series per client) and
  add grafana.com 11310 to `roles/grafana_dashboards/defaults/main.yml`.
- If the UDM's address changes: `UP_UNIFI_DEFAULT_URL` in `values.yaml` and the `ipBlock` in `manifests/networkpolicy.yaml`.
- PDUs: grafana.com 23027 if you have UniFi PDUs.
