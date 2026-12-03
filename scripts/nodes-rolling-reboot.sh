#!/bin/bash
# Drain, reboot, uncordon one node at a time, with health checks before and after each. Stops at the
# first failure. Usage: scripts/nodes-rolling-reboot.sh [node...]
# Default order: workers first, rpi-5-1 (API endpoint) last. See .agents/skills/patch-nodes.
set -u
NODES="${*:-rpi-3bplus-1 rpi-4b-1 rpi-4b-2 rpi-4b-3 rpi-5-4 rpi-5-5 rpi-5-2 rpi-5-3 rpi-5-1}"
DRAIN_LOG=$(mktemp)
k() { kubectl --request-timeout=20s "$@"; }
S="ssh -o BatchMode=yes -o ConnectTimeout=60"
U=$(k -n opensearch get secret opensearch-admin-credentials -o jsonpath='{.data.username}' | base64 -d)
PW=$(k -n opensearch get secret opensearch-admin-credentials -o jsonpath='{.data.password}' | base64 -d)
os_health() { for p in opensearch-data-0 opensearch-data-1; do r=$(printf 'user = "%s:%s"\n' "$U" "$PW" | kubectl -n opensearch exec -i $p -c opensearch -- curl -sk -m 15 -K - 'https://localhost:9200/_cluster/health?filter_path=status' 2>/dev/null) && [ -n "$r" ] && { echo "$r" | sed 's/.*:"\([a-z]*\)".*/\1/'; return; }; done; echo unknown; }
problems() {
  out=""
  n=$(k get nodes --no-headers 2>/dev/null) || { echo "api-unreachable"; return; }
  [ "$(echo "$n" | awk '$2=="Ready"' | wc -l | tr -d ' ')" = "$(echo "$n" | wc -l | tr -d ' ')" ] || out="$out nodes"
  v=$(k -n longhorn get volumes.longhorn.io --no-headers | awk '$3=="attached" && $4!="healthy"' | wc -l | tr -d ' '); [ "$v" = 0 ] || out="$out volumes=$v"
  [ "$(k -n postgres get cluster postgres -o jsonpath='{.status.readyInstances}')" = 2 ] || out="$out postgres"
  b=$(k get pods -A --no-headers | awk '$4!="Completed" { split($3,a,"/"); if ($4!="Running" || a[1]!=a[2]) print $1"/"$2 }' | grep -v '^trivy-system/' | tr '\n' ' '); [ -z "$b" ] || out="$out pods:[$b]"
  o=$(os_health); [ "$o" = green ] || out="$out opensearch=$o"
  echo "$out"
}
wait_healthy() { for i in $(seq 1 150); do p=$(problems); [ -z "$p" ] && return 0; sleep 20; done; echo "UNHEALTHY:$p"; return 1; }

for h in $NODES; do
  echo "== $h $(date +%T)"
  wait_healthy || { echo "STOP before $h"; exit 1; }
  $S $h true || { echo "STOP before $h: ssh failed, nothing drained"; exit 1; }
  old=$(k get node $h -o jsonpath='{.status.nodeInfo.bootID}')
  kubectl drain $h --ignore-daemonsets --delete-emptydir-data --timeout=10m >/tmp/drain.$$ 2>&1 || { echo "STOP: drain failed on $h (left cordoned)"; tail -8 /tmp/drain.$$; exit 1; }
  echo "drained"
  $S $h 'sudo -n systemd-run --on-active=3 systemctl reboot' >/dev/null 2>&1 || { echo "STOP: could not trigger reboot on $h; uncordoning"; kubectl uncordon $h; exit 1; }
  ok=""
  for i in $(seq 1 90); do
    sleep 10
    now=$(k get node $h -o jsonpath='{.status.nodeInfo.bootID} {.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    case "$now" in "$old "*|"") ;; *" True") ok=1; break;; esac
  done
  [ -n "$ok" ] || { echo "STOP: $h did not come back within 15m (left cordoned)"; exit 1; }
  kubectl uncordon $h >/dev/null
  echo "back $(date +%T) kernel=$(k get node $h -o jsonpath='{.status.nodeInfo.kernelVersion}')"
  sleep 30
  wait_healthy || { echo "STOP after $h"; exit 1; }
  echo "healthy $(date +%T)"
done
rm -f /tmp/drain.$$
echo ALL-DONE
