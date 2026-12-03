# 07 - What changes later

[Back to Stage 2](README.md) | Previous: [Troubleshooting](06-troubleshooting.md)

Stage 2's files are deliberately the smallest thing that defines a real cluster.
Several settings you would want in production are missing, and that is a
decision rather than an oversight: a configuration file full of settings whose
purpose you will not understand for six stages is how config becomes folklore.

This page names every piece of debt the stage takes on, and which stage pays it.
Read it once now so you know what is coming, and again before you put anything
like this near real work.

## The debt, in one table

| What is missing | Consequence today | Paid in |
|---|---|---|
| TLS | Every token and secret crosses the network in plain text | Stage 8 |
| Auto-unseal | Every restart needs three keys supplied by hand | Stage 7 |
| An audit device | Nothing records who read which secret | the audit stage |
| Telemetry | No metrics, so no alerting and no capacity signal | the metrics stage |
| Swap hardening | Key material in memory may reach swap | yours to do, now |
| Log persistence | Logs live only in the container's stdout | the audit stage |
| Backups | A lost volume set is a lost cluster | the failure-drills stage |
| Resource limits | A node can consume the whole host | not covered; see below |

## TLS - Stage 8

Today:

```hcl
listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_disable     = true
}
```

Stage 8 does **not** delete this listener. It adds a second one:

```hcl
listener "tcp" {
  address         = "0.0.0.0:8300"
  cluster_address = "0.0.0.0:8301"
  tls_cert_file   = "/openbao/tls/server.pem"
  tls_key_file    = "/openbao/tls/server-key.pem"
  tls_min_version = "tls12"
}
```

A node can carry several listeners. Keeping the plain one on 8200 while TLS
comes up on 8300 means you can move clients across one at a time instead of
breaking everything at once, and you can compare the two side by side while
learning. In production you would then remove the plain listener - the point of
running both is that it is a migration, not a destination.

What has to exist before that listener will start:

- A certificate authority.
- A server certificate whose subject alternative names cover **every** name a
  client or peer will use - `bao-1`, `bao-2`, `bao-3`, `localhost`, and
  `127.0.0.1` as an IP SAN. A missing SAN is the most common TLS failure here.
- The key present inside all three containers.

Which is also why it is not in this stage. Introducing a CA, SANs and key
distribution alongside Raft, anchors, healthchecks and volume ownership would
teach none of them properly.

The Compose file grows to match:

```yaml
    ports:
      - "${BAO_1_PORT:-8200}:8200"
      - "${BAO_1_TLS_PORT:-8300}:8300"
    volumes:
      - ./config/bao-1.hcl:/openbao/config/bao.hcl:ro
      - ./tls:/openbao/tls:ro
      - bao-1-raft:/openbao/file
```

Note that `./tls` is mounted `:ro` as well. Note also what is **not** in the
repository at that point: the CA private key. Generated keys stay out of version
control, and the `.gitignore` you copied in Step 4 is what enforces it.

The healthcheck keeps using the plain listener on 127.0.0.1 even after TLS is
on. A healthcheck is a local liveness probe, not a client, and pointing it at
the TLS port means dealing with certificate verification inside a `wget` in a
minimal container for no benefit.

## Auto-unseal - Stage 7

Today the cluster uses the Shamir seal, which needs no configuration at all -
that is why there is no `seal` block in these files.

The cost is operational and you will feel it immediately: **a restarted node
comes back sealed.** `restart: unless-stopped` brings the container back, not
the cluster. Every `docker compose restart`, every machine reboot, every Docker
Desktop update means somebody finds three of five keys and unseals three nodes.

Stage 7 adds a `seal` block that delegates unsealing to a key management
service, and - importantly - spends time on what that costs you, not only what
it saves. Auto-unseal moves the trust boundary; it does not remove it.

## Audit - the audit stage

Nothing in these files records access. Today, nobody can answer "who read the
production database password, and when".

An audit device is a block in the node config:

```hcl
audit "file" "compliance" {
  ...
}
```

Configuring audit in the **config file** rather than enabling it over the API
matters, and it is worth knowing why before you reach that stage: from OpenBao
v2.3.2, creating an audit device through the API requires
`unsafe_allow_api_audit_creation = true` in the server config. A bootstrap
script that calls `bao audit enable` and ignores the result can therefore leave
you with a cluster that has no audit device and printed no error. Declaring the
device in the config avoids the question entirely.

That stage also adds a volume so the audit log outlives the container:

```yaml
    volumes:
      - bao-1-logs:/openbao/logs
```

An audit log inside a container's writable layer is deleted with the container,
which makes it worse than no audit log - it looks like evidence and is not.

## Telemetry - the metrics stage

A `telemetry` block exposes counters and gauges for a metrics system. Without it
you have no request rates, no seal-status history, no token-creation counts and
nothing to alert on.

This is also where `cluster_name` earns its keep. Metrics from two clusters both
called `openbao` cannot be told apart, which is why Stage 2 sets
`cluster_name = "openbao-dev"` - named after the environment rather than the
product.

## Swap hardening - do this yourself, now

This is the only item in the list that Stage 2 hands you rather than deferring,
because there is no later stage for it.

OpenBao removed mlock in 2.0.0, so the process no longer tries to pin its memory
and the `disable_mlock` setting is obsolete. The exposure it addressed is
unchanged: pages holding key material can be written to swap, where they persist
after the process exits and after a reboot.

It is now an operating-system concern:

| Platform | What to do |
|---|---|
| Docker, cgroup v2 | `mem_limit` and `memswap_limit` set **equal** |
| Docker, cgroup v1 | `mem_swappiness: 0` works here, and only here |
| Linux, systemd | `MemorySwapMax=0` on the unit |
| Linux, no systemd | cgroup v2 `memory.swap.max` set to `0` |
| Windows | `fsutil behavior query encryptpagingfile`; if `0`, set to `1` and reboot |
| macOS | Nothing - swap is always encrypted |
| BSD | Confirm the swap device is encrypted |

Turning swap off machine-wide is explicitly not recommended. Constrain the
process, or encrypt the device.

**Do not use `--memory-swappiness=0` on a modern host.** It is a cgroup v1
setting, cgroup v2 removed it, and Docker discards it with a warning. The
Compose key `mem_swappiness` is worse: it passes schema validation, then is
silently dropped. Equal `mem_limit` and `memswap_limit` is what actually leaves
the container with `memory.swap.max = 0`, and it is verifiable:

```bash
docker run --rm busybox cat /sys/fs/cgroup/memory.swap.max
```

The full tested comparison is in
[02-compose-line-by-line.md](02-compose-line-by-line.md#docker-is-a-special-case-and-the-usual-advice-is-wrong).

This lab sets neither. The lab holds nothing worth protecting, and a memory
limit on a learning cluster causes more confusion than it prevents. On a host
with real secrets, set both - then check the value rather than assuming it.

## Resource limits - not covered by this series

Worth naming because it is a real gap rather than a deferred one. Nothing in
these files stops a node consuming all available memory. On a laptop running
three nodes that is tolerable. On a shared host it is not:

```yaml
    deploy:
      resources:
        limits:
          memory: 1g
```

Decide this against your own host. The series does not revisit it.

## Settings that will never appear

So you do not go looking for them:

| | Why not |
|---|---|
| `disable_mlock` | Obsolete since OpenBao 2.0.0. `true` is ignored, `false` refuses to start |
| `cap_add: IPC_LOCK` | Grants a capability nothing in OpenBao asks for. `VmLck: 0 kB` either way |
| `version:` in the Compose file | Removed from the Compose specification. Compose warns if present |
| A `primary` or `leader` setting | There is no such thing. Whichever node is initialised first becomes the cluster |

## The shape of the file at the end of the series

For orientation - the same cluster, fully built out:

```hcl
ui = true
cluster_name = "openbao-dev"
log_level    = "info"
log_format   = "json"

storage "raft" { ... }            // unchanged from Stage 2

listener "tcp" { ... }            // plain, 8200 - unchanged
listener "tcp" { ... }            // TLS, 8300 - added in Stage 8

api_addr     = "http://bao-1:8200"
cluster_addr = "http://bao-1:8201"

telemetry { ... }                 // added in the metrics stage
audit "file" "compliance" { ... } // added in the audit stage
```

The storage block and the advertised addresses do not change at all. Everything
Stage 2 teaches about Raft, `node_id`, `retry_join` and `/openbao/file` stays
true for the rest of the series - which is the reason this stage spends twenty
minutes on four files instead of starting a cluster you cannot read.

## Before you use anything like this for real

A short, honest checklist:

- [ ] TLS on, and the plain listener removed
- [ ] Certificate SANs cover every name clients and peers use
- [ ] An audit device declared in the config, writing to a persistent volume
- [ ] Telemetry exported somewhere you actually look at
- [ ] Swap disabled for the process, or encrypted
- [ ] Unseal keys distributed to different people, not one file on one laptop
- [ ] The root token revoked after bootstrap, not left in a script
- [ ] Snapshots taken on a schedule, and a restore tested at least once
- [ ] Resource limits set
- [ ] The image tag pinned, never `latest`

Stage 2 gets you the last item. The rest is the series.
