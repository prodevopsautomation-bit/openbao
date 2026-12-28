# Transit Part 1: Foundations

The mount, the boundary, encrypt and decrypt, and the full key catalogue.

Everything below was captured from a live OpenBao 2.7.1 cluster. Where a command
failed, the failure is reproduced exactly as it happened, because two of the
failures in this guide are the whole point.

This is part 1 of an eleven-part track. It assumes nothing.

## What you will have at the end

- A Transit mount with a key you can encrypt and decrypt with
- Proof, from the API itself, that no one can extract that key
- A tested understanding of all seven key types and which to pick
- A working post-quantum signing key, and the measured cost of using it

## Prerequisites

| Requirement | Why | How to check |
| ----------- | --- | ------------ |
| A running OpenBao cluster | Transit is a secrets engine; it needs a server | `bao status` reports `Sealed false` |
| An unsealed cluster | A sealed cluster answers nothing | `Sealed false` in the same output |
| A token that can enable a secrets engine | `sys/mounts` is a privileged path | `bao token lookup` shows a policy granting it |
| OpenBao 2.7.1 or later | ML-DSA key types do not exist in earlier versions | `bao version` |

One node is enough. Nothing is installed in your application.

### Dependencies

| Tool | Used for | Notes |
| ---- | -------- | ----- |
| `bao` CLI | Every command here | Inside the container, or on your workstation with `BAO_ADDR` set |
| `base64` | Encoding plaintext and decoding results | Present in any POSIX shell; `certutil` on bare Windows |

Transit encrypts bytes, not text. Every plaintext goes in base64 encoded, and
every plaintext comes back base64 encoded. That is the single most common thing
people get wrong on their first call.

## Step 1: enable the engine

```
bao secrets enable transit
```

```
Success! Enabled the transit secrets engine at: transit/
```

Take the default path unless you have a reason not to. You will type it for
years. If the path is already in use you get an error saying so, which is not a
failure - it means the engine is already there.

## Step 2: create a key

```
bao write -f transit/keys/cardholder
```

Note the `-f`. There are no required parameters, and `bao write` refuses to
write nothing without it.

```
type                      aes256-gcm96
deletion_allowed          false
exportable                false
derived                   false
min_decryption_version    1
latest_version            1
supports_encryption       true
supports_signing          false
```

Read those three `false` values and you already know most of this key's
security posture:

| Field | Value | What it means |
| ----- | ----- | ------------- |
| `deletion_allowed` | `false` | The key cannot be deleted until you explicitly allow it |
| `exportable` | `false` | The key material can never be read out, and this is permanent |
| `derived` | `false` | One key for everything, rather than a key per context |

`exportable` is the one to think hardest about. You can create a key as
exportable, but you cannot make an existing non-exportable key exportable
later. The decision is made once.

## Step 3: read the key back

```
bao read -format=json transit/keys/cardholder
```

The interesting part of the response:

```
    "keys": {
      "1": 1798438745
    },
```

That is the entire key as far as the API is concerned: a version number, and the
Unix timestamp of the second it was created. There is no field here that holds
key material, because there is no API that returns it.

## Step 4: encrypt

```
echo -n 4111111111111111 | base64
```

```
NDExMTExMTExMTExMTExMQ==
```

```
bao write transit/encrypt/cardholder plaintext=NDExMTExMTExMTExMTExMQ==
```

```
ciphertext    vault:v1:c2qcT6GiRjTMgOFeU8qa3iq3i3sBGuOeaZTi7VLUgOxmhMEqUOFAJ9UExEs=
```

The `vault:v1:` prefix is not decoration. `v1` is the key version that encrypted
this value. When you rotate the key, new data is written as `v2` while old data
keeps saying `v1`, and the cluster reads both without you doing anything. That
is what makes rotation a non-event, and it is covered in part 4.

The prefix says `vault:` rather than `bao:` for compatibility. It is not a
mistake.

## Step 5: decrypt

```
bao write -field=plaintext transit/decrypt/cardholder \
    ciphertext=vault:v1:c2qcT6GiRjTMgOFeU8qa3iq3i3sBGuOeaZTi7VLUgOxmhMEqUOFAJ9UExEs=
```

```
NDExMTExMTExMTExMTExMQ==
```

```
echo NDExMTExMTExMTExMTExMQ== | base64 -d
```

```
4111111111111111
```

Unchanged, byte for byte.

## Step 6: the same input encrypts differently every time

Encrypt the identical plaintext twice with the identical key:

```
first    vault:v1:h1mWFv9r3lxkUyXowishutc857RZsUoXSTV6nRvU0iCui33uQUrjYUK04U0=
second   vault:v1:doeBwxk2DQ01irAmLPys1PXZG56NqsVWh8LeeqSThzNAFNQedjvi7QMmKLU=
```

Every call mixes in a fresh random nonce. This is deliberate and it is what
stops an attacker learning that two customers share a card number, simply by
comparing two rows.

It also means you cannot search an encrypted column by equality. That is a real
cost, and there is a way to buy it back - convergent encryption, in part 2.

## Step 7: the boundary, tested

Ask the cluster for the key:

```
bao read transit/export/encryption-key/cardholder
```

```
Code: 400. Errors:

* private key material is not exportable
```

Now try to destroy it:

```
bao delete transit/keys/cardholder
```

```
Code: 400. Errors:

* deletion is not allowed for this key
```

### Both of these are 400, not 403

This distinction costs people an hour. A `403 permission denied` means your
token lacks a capability, and a policy change fixes it. A `400` here means the
request is refused on its merits:

- No policy anywhere grants key export. The key was created without the
  `exportable` flag, and that is permanent.
- No policy grants deletion either. You must first run
  `bao write transit/keys/cardholder/config deletion_allowed=true`, and only
  then can the key be deleted.

Keys are undeletable by default, which is the correct way round. If you go
looking through policies for the reason either of these failed, you will not
find one.

## Step 8: the key catalogue

Create one key of every type and read the three support flags:

| Type | Encrypt | Sign | Derive | Use it for |
| ---- | ------- | ---- | ------ | ---------- |
| `aes128-gcm96` | yes | no | yes | Data, where 128 bits is mandated |
| `aes256-gcm96` | yes | no | yes | Data. The default, and the right answer |
| `chacha20-poly1305` | yes | no | yes | Data, where AES hardware acceleration is absent |
| `xchacha20-poly1305` | yes | no | yes | Data, with a larger nonce space |
| `ed25519` | no | yes | yes | Signing. Small, fast |
| `ecdsa-p256` | no | yes | no | Signing, where ECDSA is mandated |
| `ecdsa-p384` | no | yes | no | Signing, stronger curve |
| `ecdsa-p521` | no | yes | no | Signing, strongest curve |
| `rsa-2048` | yes | yes | no | Interoperability only. See the warning below |
| `rsa-3072` | yes | yes | no | As above |
| `rsa-4096` | yes | yes | no | As above |
| `mldsa-44` | no | yes | no | Post-quantum signing, smallest |
| `mldsa-65` | no | yes | no | Post-quantum signing, balanced |
| `mldsa-87` | no | yes | no | Post-quantum signing, strongest |
| `hmac` | no | no | no | HMAC only. Requires `key_size` between 32 and 512 |
| `external-key` | varies | varies | no | Requires `external_key_ref` |

Captured directly:

```
aes256-gcm96         encryption=true  signing=false derivation=true
chacha20-poly1305    encryption=true  signing=false derivation=true
xchacha20-poly1305   encryption=true  signing=false derivation=true
ed25519              encryption=false signing=true  derivation=true
ecdsa-p256           encryption=false signing=true  derivation=false
rsa-2048             encryption=true  signing=true  derivation=false
mldsa-65             encryption=false signing=true  derivation=false
```

An unknown type is rejected plainly:

```
bao write -f transit/keys/nope type=aes512-gcm96
```

```
Code: 400. Errors:

* unknown key type aes512-gcm96
```

### SLH-DSA is not available

`slh-dsa-sha2-128s` and its siblings are rejected on 2.7.1 with the same
`unknown key type` error. ML-DSA is the post-quantum signing family that exists
today. If a guide tells you otherwise, it is describing a version you cannot
install.

### Why a key that does both is a trap

`rsa-2048` can encrypt and sign. That sounds like flexibility and is actually a
policy problem: you cannot write a policy that lets a service sign but not
decrypt when both operations live on the same key. Separate keys give you
separate paths, and separate paths are the only thing policy can constrain.

## Step 9: post-quantum signing

This works today on 2.7.1.

```
bao write -f transit/keys/release-pq type=mldsa-65
bao write -field=signature transit/sign/release-pq input=cmVsZWFzZS12NC4yLjE=
```

```
vault:v1:TbrOi8gLTMHE26DbjxLJ3hazHeXlyHf...
```

```
bao write -field=valid transit/verify/release-pq \
    input=cmVsZWFzZS12NC4yLjE= signature=vault:v1:TbrOi8...
```

```
true
```

Change one character of the input and verify again:

```
false
```

### Why this matters

Signatures outlive the thing that made them. A release you sign today may still
be verified in five years, and an adversary can record a signature now and
attempt to break it later. That is the harvest-now-decrypt-later problem applied
to signing, and it is the reason to care before quantum computers exist.

## Step 10: what post-quantum costs

| Key type | Signature length | Relative |
| -------- | ---------------- | -------- |
| `ed25519` | 97 characters | 1x |
| `mldsa-65` | 4,421 characters | 45x |

Forty-five times larger, on every artifact, in every manifest, and over every
connection that carries it.

So do not switch everything. Switch the things whose signatures must still be
trustworthy in a decade - release artifacts, firmware, long-lived attestations -
and leave session-scoped signatures alone. That is the entire decision.

## Three things Transit is not

| It is not | Because |
| --------- | ------- |
| Storage | It does not keep your ciphertext. Your database still holds everything, and Transit does not remember you called |
| A replacement for disk encryption | Disk encryption protects a stolen disk. Transit protects a copied table. They solve different problems |
| Free of the key problem | You moved the key, you did not remove it. That cluster must now stay alive, backed up and audited, or nothing decrypts |

The third one belongs in your design document, not in a footnote. Transit
converts a key-management problem into a cluster-availability problem. That is
usually a very good trade, but it is a trade.

## Exercises

### Exercise 1: the round trip

Enable the engine, create a key, encrypt a string, decrypt it, and decode the
result by hand.

Solution: steps 1 through 5 above. The one thing to get right is that both the
input and the output are base64. If your decrypted value looks like gibberish,
you have forgotten to decode it.

### Exercise 2: predict the flags

Create a key of every type in the table and read `supports_encryption`,
`supports_signing` and `supports_derivation`. Write down your prediction before
each one.

Solution: the table in step 8. The two that surprise most people are that
`ed25519` supports derivation while the ECDSA curves do not, and that RSA
supports both encryption and signing.

### Exercise 3: read the refusals

Try to export a key. Then try to delete it. For each, say out loud why it is not
a permissions problem.

Solution: step 7. Both are `400`, not `403`. Export is refused because
`exportable` was false at creation and cannot be changed. Deletion is refused
because `deletion_allowed` is false and must be turned on explicitly first.
Neither is reachable through policy.

### Exercise 4: measure the cost

Sign the same input with an `ed25519` key and an `mldsa-65` key. Measure both
signatures. Then decide, for your own systems, which you would actually pay for.

Solution: step 10. Expect roughly 97 against 4,421 characters. The decision is
yours, and the right answer for most teams is "post-quantum for release signing,
classical for everything else".

## Troubleshooting

| Symptom | Cause | Fix |
| ------- | ----- | --- |
| `failed to base64-decode plaintext` | You passed raw text | Base64-encode it first |
| Decrypted value looks like noise | You did not decode the result | Pipe through `base64 -d` |
| `unknown key type` | The type does not exist on this version | Check `bao version`; SLH-DSA is not in 2.7.1 |
| `400 private key material is not exportable` | Working as designed | Nothing to fix; do not go looking in policies |
| `400 deletion is not allowed for this key` | Working as designed | `bao write transit/keys/NAME/config deletion_allowed=true` first |
| `path is already in use at transit/` | The engine is already enabled | Nothing to fix |

## Verified

| Item | Checked how | On |
| ---- | ----------- | -- |
| Every command and output in this guide | Run on a live single-node OpenBao 2.7.1 cluster | 2026-12-28 |
| The key catalogue flags | One key created per type, flags read back from the API | 2026-12-28 |
| `aes512-gcm96` and SLH-DSA rejection | Attempted, error text copied verbatim | 2026-12-28 |
| Signature lengths | Measured on the returned strings | 2026-12-28 |

## Next

Part 2 covers data at scale: `batch_input` for encrypting many rows in one
request, envelope encryption with `datakey`, convergent and derived keys, and
the `random`, `hash` and `hmac` helpers.
