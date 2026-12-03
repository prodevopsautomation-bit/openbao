# 01 - Folder layout

[Back to Stage 2](README.md) | Next: [The Compose file, line by line](02-compose-line-by-line.md)

Four files define the cluster. Two more configure your copy of it.

```
your-working-directory/
  docker-compose.yml      the cluster: three services, one network, three volumes
  .env                    your values: image tag, host ports
  .gitignore              keeps secrets out of version control
  config/
    bao-1.hcl             node 1: storage, listener, advertised addresses
    bao-2.hcl             node 2: the same, with its own identity
    bao-3.hcl             node 3: the same, with its own identity
  scripts/
    validate.ps1          checks the above, without starting anything
    validate.sh
```

See [diagrams/02-file-layout.md](diagrams/02-file-layout.md) for how these map
onto paths inside each container.

## Why the configs are separate files

A single shared config would be shorter. It would also be wrong, because three
settings must differ per node:

| Setting | bao-1 | bao-2 | bao-3 |
|---|---|---|---|
| `node_id` | `bao-1` | `bao-2` | `bao-3` |
| `retry_join` targets | bao-2, bao-3 | bao-1, bao-3 | bao-1, bao-2 |
| `api_addr` / `cluster_addr` | `bao-1` | `bao-2` | `bao-3` |

Everything else is identical across the three. You could generate the files
from a template, and in a real deployment you would - with Ansible, or a
Kubernetes StatefulSet whose ordinal supplies the identity. Three hand-written
files are clearer for learning, and three is where most clusters stay.

## Why the configs are mounted read-only

In `docker-compose.yml`:

```yaml
- ./config/bao-1.hcl:/openbao/config/bao.hcl:ro
```

The `:ro` is the point. The server reads its configuration at startup and on
SIGHUP; it never needs to write it. Mounting read-only means a compromised
server process cannot rewrite its own configuration - it cannot, for example,
switch the audit device off or point storage somewhere else.

Note the rename: `config/bao-1.hcl` on your machine becomes
`/openbao/config/bao.hcl` inside the container. Every node sees the same path,
which is why one image with one entrypoint serves all three. The entrypoint
runs `bao server -config=/openbao/config`, and when `-config` names a
directory, every `.hcl` file in it is read and merged. We mount exactly one, so
there is no merge order to reason about.

## Where you should work

Copy `files/` into a directory of your own. Do not work inside a clone of this
repository.

The reason is Stage 3: within two minutes of starting it you will have a file
containing five unseal keys and a root token. If that file is sitting inside a
git checkout, one careless `git add -A` publishes the keys to the whole cluster.
Keeping the lab outside any repository removes the possibility.

Suggested locations:

```
Windows:        C:\openbao-lab
macOS / Linux:  ~/openbao-lab
```

Avoid paths with spaces. Docker handles them, but the quoting in bind-mount
paths becomes tedious to get right in shell commands.

## A note on the two file extensions

Compose accepts both `docker-compose.yml` and `docker-compose.yaml`. If both
exist in the same directory, `.yml` wins and Compose tells you so:

```
warning  Found multiple config files with supported names:
         /path/docker-compose.yml, /path/docker-compose.yaml
warning  Using /path/docker-compose.yml
```

Those two lines go past quickly in the noise of a `docker compose up`, and if
you have been editing the `.yaml` one you will spend a confusing half hour
wondering why your changes do nothing. Keep one file.

This lab uses `.yml`.
