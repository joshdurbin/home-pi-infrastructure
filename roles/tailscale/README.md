# Tailscale Role

Installs the Tailscale client on each node's OS for SSH and VPN access. The in-cluster operator that exposes UIs is
separate: see [Exposing UIs](../../docs/REFERENCE.md#exposing-uis-via-tailscale-operator).

## What It Does

- Adds Tailscale GPG key and repository
- Installs tailscale package
- Enables and starts tailscaled service
- Joins the tailnet automatically, non-interactively, if not already connected (see below) — no manual
  `tailscale up` needed

## One-time setup (before first deploy)

The `tag:pi-node` OAuth client and the tailnet policy are managed by [Terraform](../../terraform/tailscale/README.md)
([ADR 0010](../../docs/adr/0010-tailscale-ownership.md)). Put the client's ID and secret in the Vault as
`tailscale_node_oauth_client_id` and `tailscale_node_oauth_client_secret`
([setup](../../README.md#setup-one-time)).

## How the automatic join works

On every run, this role checks `tailscale status --json` first. If the node isn't already connected
(`BackendState` isn't `"Running"`), it:
1. Exchanges the OAuth client credentials for a short-lived API access token
   (`POST /api/v2/oauth/token`).
2. Mints a **one-time, non-ephemeral** auth key tagged `tag:pi-node`, pre-authorized, expiring in 5 minutes
   (`POST /api/v2/tailnet/-/keys`) — long enough for this same playbook run to consume it, short enough
   that a leaked/unused key is worthless shortly after.
3. Runs `tailscale up --authkey=... --hostname={{ inventory_hostname }}` locally.

Already-connected nodes skip all of this — no new key gets minted on every routine `make deploy`.

## Usage

```bash
# Full deployment (includes Tailscale)
make deploy

# Or just this role, via its tag
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --tags tailscale
```

## Accessing Nodes

Once authenticated:

```bash
# Via Tailscale IP (from any device on your Tailscale network)
ssh ansible@100.x.x.x

# Or by hostname
ssh ansible@rpi-4b-1
```

## Targets

- **Included**: Pi3, Pi4 and Pi5 instances (`hosts: pi4,pi5,pi3` in `site.yml`) - every node currently in this
  cluster's inventory.

## Tags

- `tailscale` - Run Tailscale deployment

## Dependencies

- Internet connectivity and a Tailscale account

## Advanced Features

Approve the route or exit node in the admin console afterwards.

**Subnet Router** - Route home network through a Tailscale node:
```bash
sudo tailscale up --advertise-routes=192.168.1.0/24
```

**Exit Node** - Route internet traffic through a Tailscale node:
```bash
sudo tailscale up --advertise-exit-node
```

## Troubleshooting

```bash
# Check service status
sudo systemctl status tailscaled

# View logs
sudo journalctl -u tailscaled -f

# See network status
sudo tailscale status

# Logout (remove from network)
sudo tailscale logout
```

## Notes

- Idempotent; the join step is skipped once a node is connected.
