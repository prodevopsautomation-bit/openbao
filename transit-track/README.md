# OpenBao Transit: The Eleven-Part Track

Companion guides for the Transit secrets engine, end to end. Each guide is the
lab from one video, written so you can run it yourself without watching the
video first.

Everything here was captured from a live OpenBao 2.7.1 cluster. Where a command
failed, the failure is reproduced as it happened, because the failures are
usually the point.

## This folder, and the `transit/` folder

There are two Transit folders in this repository and they are not duplicates.

| Folder | What it is |
| ------ | ---------- |
| `transit/` | A single standalone video: a tour of Transit and ten use cases, start to finish in one sitting |
| `transit-track/` | This folder. Eleven parts that go through the engine feature by feature, including the auth methods and five deployment targets |

Start with `transit/` if you want the overview. Start here if you are building
something.

## What is in here

| File | Part | What it covers |
| ---- | ---- | -------------- |
| `01-foundations.md` | 1 | The mount, the boundary, encrypt and decrypt, all seven key types, post-quantum signing and what it costs |
| `02-data-at-scale.md` | 2 | `batch_input`, envelope encryption with `datakey`, convergent and derived keys, `random`, `hash` and `hmac` |
| `03-signing-and-certificates.md` | 3 | Sign and verify with algorithm options, `csr`, `set-certificate`, and a Transit key behind a real certificate chain |
| `04-key-lifecycle.md` | 4 | Rotate, rewrap, `min_decryption_version`, `trim`, soft delete, export, BYOK import, backup and restore |
| `05-approle.md` | 5 | AppRole: the auth method every later part uses, and the secret-zero problem |
| `06-the-vm.md` | 6 | A service on a virtual machine encrypting through Transit, with systemd and no key on disk |
| `07-the-application.md` | 7 | Database columns: what the schema looks like and what breaks when you get it wrong |
| `08-jenkins.md` | 8 | A Jenkins pipeline signing artifacts, and keeping the key out of the build log |
| `09-github-actions.md` | 9 | GitHub Actions authenticating with OIDC and no stored secret |
| `10-kubernetes.md` | 10 | Kubernetes auth with projected service account tokens, including four traps that return a bare 403 |
| `11-automation-and-seal.md` | 11 | End-to-end automation, Transit as an auto-unseal seal for a second cluster, and recovery |

Only the parts listed as published below exist yet.

## Published

| Part | Status |
| ---- | ------ |
| 1 | Written |
| 2 to 11 | Not yet written |

## Prerequisites for the whole track

| Requirement | Notes |
| ----------- | ----- |
| OpenBao 2.7.1 or later | ML-DSA key types do not exist earlier. Parts 10 and 11 need 2.0.0 or later for other reasons |
| An unsealed cluster | One node is enough for parts 1 to 4 |
| A token that can enable secrets engines and auth methods | Parts 5 onward also enable auth methods and write policies |
| Docker or equivalent | Parts 6 through 11 build the deployment targets |
| A Kubernetes cluster | Part 10 only. minikube is sufficient |
| A second OpenBao cluster | Part 11 only. One node, built in the guide |

Each guide repeats the prerequisites that matter for it, so you can start at any
part that interests you, provided you already have a Transit mount.

## A note on what Transit does not do

OpenBao has no tokenization and no Transform engine. Where a guide would
otherwise reach for one, it shows what you do instead. This is stated in the
guides rather than left for you to discover.

## Conventions

- Every command is given in full, with the real output underneath it.
- Secret values are redacted. Key material never appears, because the API never
  returns it.
- Errors are shown with their exact code and message. The distinction between
  `400` and `403` matters more than once in this track.
- Commands run inside the OpenBao container unless stated otherwise.
