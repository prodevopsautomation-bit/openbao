// bao-1 - Raft voter, and the node you will run `operator init` on in Stage 3.
//
// Mounted into the container at /openbao/config/bao.hcl. The image's entrypoint
// runs `bao server -config=/openbao/config`, so every .hcl file in that
// directory is read. We mount exactly one.
//
// The three node configs are almost identical. Only three things differ:
// node_id, the two retry_join targets, and the api_addr/cluster_addr pair.

// Serve the web UI on the API port. Convenient in a lab. Decide deliberately
// before you leave it on anywhere else.
ui = true

// There is deliberately NO "disable_mlock" line here.
//
// OpenBao removed mlock in 2.0.0 and made the option obsolete (GH-363).
// Verified on 2.7.1:
//   absent            -> starts normally, no warning
//   = true            -> starts normally, accepted and ignored
//   = false           -> REFUSES TO START, exit 1
//
// The value that sounds safer is the one that breaks the node, which is how
// this setting trips up anyone porting a Vault config across. Leave it out.
//
// Guard against secrets reaching swap outside the process instead: equal
// mem_limit and memswap_limit on the container (cgroup v2), MemorySwapMax=0 on
// a systemd unit, or an encrypted swap device.
//
// NOT --memory-swappiness=0: that is cgroup v1 only and is discarded on v2.
// See 02-compose-line-by-line.md.

// Appears in telemetry and in `bao status`. Name it after the environment, not
// the product: you will have more than one cluster eventually.
cluster_name = "openbao-dev"

log_level  = "info"
log_format = "json"

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------
storage "raft" {
  // /openbao/file, NOT /openbao/data.
  //
  // The image ships /openbao/file already created and owned by the non-root
  // user the server runs as (uid 100, gid 1000). An empty named volume mounted
  // over an existing directory inherits that directory's ownership, so the
  // server can write its bolt file.
  //
  // Point this at a path the image does not create and Docker will create it
  // owned by root. The server cannot write there, and the node dies on start
  // with a permission error that does not obviously say "ownership".
  path = "/openbao/file"

  // Must be unique across the cluster, and must match BAO_RAFT_NODE_ID in the
  // compose file. This is the name you will see in `raft list-peers`.
  node_id = "bao-1"

  // Each node lists the OTHER TWO, never itself.
  //
  // On start, a node that is not yet part of a cluster tries each of these in
  // turn and asks to join. Whichever node is initialised first becomes the
  // cluster; the other two keep retrying until it answers, then join it. That
  // is why the order you start the containers in does not matter, and why
  // there is no "primary" in this file.
  //
  // These are API addresses (8200), not cluster addresses (8201). The join
  // request is an ordinary API call.
  retry_join {
    leader_api_addr = "http://bao-2:8200"
  }
  retry_join {
    leader_api_addr = "http://bao-3:8200"
  }

  // Autopilot keeps the voter set tidy on its own: a node that stays dead is
  // eventually removed, and a new node that catches up is promoted to voter.
  // These intervals are deliberately short for a lab so the behaviour is
  // visible within a video. Leave them at their defaults in production.
  autopilot_reconcile_interval = "10s"
  autopilot_update_interval    = "2s"
}

// ---------------------------------------------------------------------------
// Listener
// ---------------------------------------------------------------------------
listener "tcp" {
  // 0.0.0.0 so the port is reachable from outside the container. The container
  // is the security boundary here, not the bind address.
  address = "0.0.0.0:8200"

  // 8201 carries node-to-node cluster traffic: request forwarding from a
  // standby to the active node, and Raft replication. Clients never use it,
  // and the compose file does not publish it.
  cluster_address = "0.0.0.0:8201"

  // DEV ONLY, and this is the single most important line in this file to
  // remember. Every token, every secret and every request body between you and
  // this cluster is in the clear until Stage 8 turns TLS on.
  tls_disable = true
}

// ---------------------------------------------------------------------------
// How other nodes and clients reach THIS node
// ---------------------------------------------------------------------------
// These are advertised addresses: the node tells its peers "reach me here".
// They must resolve from inside the Compose network, which is why they are the
// service name and not localhost. Put 127.0.0.1 here and the other two nodes
// will each try to reach this node on their own loopback, and the cluster will
// never form.
api_addr     = "http://bao-1:8200"
cluster_addr = "http://bao-1:8201"
