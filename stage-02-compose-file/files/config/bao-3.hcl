// bao-3 - Raft voter. Joins whichever peer is initialised first.
//
// Identical to bao-1.hcl except for node_id, the retry_join targets and the
// advertised addresses. Read bao-1.hcl for the reasoning behind each setting;
// the comments are not repeated here.

ui = true

// No disable_mlock line: obsolete since OpenBao 2.0.0. See bao-1.hcl.

cluster_name = "openbao-dev"
log_level    = "info"
log_format   = "json"

storage "raft" {
  // /openbao/file is pre-owned by the non-root runtime user. See bao-1.hcl.
  path    = "/openbao/file"
  node_id = "bao-3"

  // The other two nodes, never itself.
  retry_join {
    leader_api_addr = "http://bao-1:8200"
  }
  retry_join {
    leader_api_addr = "http://bao-2:8200"
  }

  autopilot_reconcile_interval = "10s"
  autopilot_update_interval    = "2s"
}

listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"

  // DEV ONLY. Stage 8 turns this on.
  tls_disable = true
}

api_addr     = "http://bao-3:8200"
cluster_addr = "http://bao-3:8201"
