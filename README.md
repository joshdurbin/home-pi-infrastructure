# Home Pi Infrastructure

This repository runs k3s on Raspberry Pis. Start here for setup. Use the [operations guide](docs/OPERATIONS.md) for common tasks, the [reference](docs/REFERENCE.md) for workload configuration and troubleshooting, the [ADRs](docs/adr/README.md) for design decisions, and [AGENTS.md](AGENTS.md) for change workflows.

## Hardware

See the [node inventory and hardware details](docs/REFERENCE.md#hardware-setup).

```mermaid
flowchart TB
  subgraph cp["Control plane - k3s server (etcd quorum of 3)"]
    n1["rpi-5-1<br/>Pi 5 - Longhorn"]
    n2["rpi-5-2<br/>Pi 5"]
    n3["rpi-5-3<br/>Pi 5"]
  end
  subgraph wk["Workers - k3s agent"]
    n4["rpi-5-4<br/>Pi 5"]
    n5["rpi-5-5<br/>Pi 5 - Longhorn"]
    b1["rpi-4b-1<br/>Pi 4B"]
    b2["rpi-4b-2<br/>Pi 4B"]
    b3["rpi-4b-3<br/>Pi 4B"]
  end
  subgraph au["Audio node (tainted)"]
    a1["rpi-3bplus-1<br/>Pi 3B+<br/>shairport-sync + USB DAC"]
  end
  cp -- "API / scheduling" --> wk
  cp -- "API / scheduling" --> au
  user(["You (kubectl, Tailscale)"]) -. "ssh + kubectl on a control-plane node" .-> cp
```

How changes reach the cluster:

```mermaid
flowchart LR
  git[("This repo<br/>(GitHub)")]
  vault[["Ansible Vault<br/>group_vars/all/main.yaml"]]
  ans["Ansible<br/>make deploy"]
  nodes["Pi OS + k3s<br/>(system, k3s, users, tailscale)"]
  sec["Cluster Secrets<br/>(k8s_secrets role)"]
  argo["Argo CD<br/>(app-of-apps)"]
  apps["Apps in apps/<br/>(Longhorn, Postgres, Grafana, ...)"]
  vault --> ans
  ans --> nodes
  ans --> sec
  ans -- "bootstraps" --> argo
  git -- "watches master" --> argo
  argo --> apps
  sec -. "referenced by" .-> apps
```

The [Tailscale ownership decision](docs/adr/0010-tailscale-ownership.md) covers tailnet policy, host clients and Kubernetes ingress.

## Setup (one time)

On your machine you need Ansible 2.13+ and SSH access to every node as `ansible`, with sudo.

1. Clone and pull submodules:
   ```bash
   git clone https://github.com/joshdurbin/home-pi-infrastructure.git
   cd home-pi-infrastructure
   git submodule update --init --recursive
   ```

2. Edit `inventory.dist` with your node IPs.

3. Install Ansible collections:
   ```bash
   make install
   ```

4. Configure the tailnet and adopt the existing node-join and operator OAuth clients using the [Terraform guide](terraform/tailscale/README.md). Their credentials are used in step 5.

5. Add secrets to Vault. `group_vars/all/main.yaml` is a plain YAML file in which each secret is its own encrypted
   value (`name: !vault |`), so `ansible-vault edit/view` do not work on it. Encrypt each value and paste the output
   into the file:
   ```bash
   printf '%s' '<the secret>' | ansible-vault encrypt_string --stdin-name k3s_join_token   # prompts for the vault password
   ```
   The variables to define (each one encrypted this way):
   ```yaml
   k3s_join_token: "<any random string>"
   tailscale_node_oauth_client_id: "<node-join client from step 4>"
   tailscale_node_oauth_client_secret: "<node-join client from step 4>"
   tailscale_oauth_client_id: "<operator client from step 4>"
   tailscale_oauth_client_secret: "<operator client from step 4>"
   searxng_secret_key: "<output of: openssl rand -hex 32>"
   searxng_metrics_password: "<output of: openssl rand -hex 32>"
   opensearch_admin_password: "<strong password - min 8 chars, upper, lower, digit, special char>"
   unifi_poller_api_key: "<UniFi API key created for UnPoller on the UDM>"   # apps/unpoller; only if you deploy it
   k3s_secrets_encryption_key: "<output of: openssl rand -base64 32>"   # optional; Secrets-at-rest key for a rebuild (derived from k3s_join_token if unset)
   openwebui_secret_key: "<output of: openssl rand -hex 32>"
   openwebui_db_password: "<output of: openssl rand -hex 32>"
   grafana_db_password: "<output of: openssl rand -hex 32>"
   pgadmin_db_password: "<output of: openssl rand -hex 32>"   # the WhoDB Postgres login (name kept from an earlier tool)
   litellm_salt_key: "<output of: openssl rand -hex 24>"        # Bifrost's encryption key is derived from this; never change once set
   litellm_db_password: "<output of: openssl rand -hex 32>"     # Bifrost's DB password (name kept until renamed in the vault)
   flagsmith_db_password: "<output of: openssl rand -hex 32>"
   flagsmith_django_secret_key: "<output of: openssl rand -hex 32>"
   # LLM provider keys are added in Bifrost's UI, not here (see docs/REFERENCE.md#bifrost)
   ```

6. Deploy everything:
   ```bash
   make deploy
   ```

7. Check it worked:
   ```bash
   make status
   ```
   All nodes should show `Ready`, all Argo CD Applications `Synced`/`Healthy`.

Argo CD reconciles the [workload Applications](apps/).

## Make targets

Run `make help` for deployment, maintenance and verification targets. The [Makefile](Makefile) lists their commands.

## Common operations

### Take a node out for maintenance (drain, reboot, return)

Follow the [node maintenance procedure](docs/REFERENCE.md#node-maintenance), including health checks before draining and after returning each node.

### Get secrets out of the cluster

Secrets are created from the Ansible Vault by `make deploy-secrets`. To read one back, use `kubectl` from a
control-plane node (or your own machine with `KUBECONFIG` set) and decode it:

```bash
# one key of one secret
kubectl -n <namespace> get secret <name> -o jsonpath='{.data.<key>}' | base64 -d; echo

# every key of a secret, decoded
kubectl -n <namespace> get secret <name> -o json | jq -r '.data | map_values(@base64d)'

# list the secrets in a namespace / see a secret's key names without values
kubectl -n <namespace> get secrets
kubectl -n <namespace> get secret <name> -o json | jq -r '.data | keys[]'
```

CloudNativePG also creates `postgres/postgres-app` with connection keys including `uri` and `pgpass`. For Ansible-seeded Secret names, namespaces and keys, see the [cluster mappings](group_vars/all/cluster_secrets.yaml). For Vault updates and password rotation, see [Secrets & Variables](docs/REFERENCE.md#secrets--variables).

## Accessing things

Open Homepage at `https://home.<tailnet>.ts.net` or use the [service URL list](docs/REFERENCE.md#access-urls). For LAN DNS, point clients at any node on port 53. For API access, follow the [workstation kubeconfig instructions](docs/REFERENCE.md#kubectl-access-from-your-machine).
