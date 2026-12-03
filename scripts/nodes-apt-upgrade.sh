#!/bin/bash
# apt dist-upgrade on one node at a time, no reboots. Run detached on the node (systemd-run) so a
# tailscaled restart cannot kill it. Usage: scripts/nodes-apt-upgrade.sh [node...]
# Default order: workers first, control plane last. See .agents/skills/patch-nodes.
set -u
NODES="${*:-rpi-3bplus-1 rpi-4b-1 rpi-4b-2 rpi-4b-3 rpi-5-4 rpi-5-5 rpi-5-2 rpi-5-3 rpi-5-1}"
S="ssh -o BatchMode=yes -o ConnectTimeout=60 -o ServerAliveInterval=10"
for h in $NODES; do
  echo "== $h $(date +%T)"
  $S "$h" 'sudo -n rm -f /var/log/manual-apt-upgrade.log && sudo -n systemd-run --unit=manual-apt-upgrade --collect --setenv=DEBIAN_FRONTEND=noninteractive /bin/sh -c "{ apt-get update && apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold dist-upgrade; } > /var/log/manual-apt-upgrade.log 2>&1; echo exit=\$? >> /var/log/manual-apt-upgrade.log"' || { echo "STOP: could not start on $h"; exit 1; }
  r=""
  for _ in $(seq 1 120); do
    sleep 15
    r=$($S "$h" 'tail -1 /var/log/manual-apt-upgrade.log' 2>/dev/null)
    case "$r" in exit=*) break ;; esac
  done
  [ "$r" = "exit=0" ] || { echo "STOP: failed or timed out on $h; see /var/log/manual-apt-upgrade.log"; exit 1; }
  sleep 45
  ready=$(kubectl get node "$h" --no-headers | awk '{print $2}')
  vols=$(kubectl -n longhorn get volumes.longhorn.io --no-headers | awk '$3=="attached" && $4!="healthy"' | wc -l | tr -d ' ')
  pg=$(kubectl -n postgres get cluster postgres -o jsonpath='{.status.readyInstances}')
  echo "node=$ready unhealthy_volumes=$vols postgres_ready=$pg"
  [ "$ready" = Ready ] && [ "$vols" = 0 ] && [ "$pg" = 2 ] || { echo "STOP: health check failed after $h"; exit 1; }
done
echo ALL-DONE
