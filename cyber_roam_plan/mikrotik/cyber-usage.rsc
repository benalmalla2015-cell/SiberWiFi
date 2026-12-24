# ============================================================
# cyber-usage — usage feed for CyberNet roam clients
# ============================================================
# Every granted client gets a `cyber-<ip>` simple queue from the
# cyber-pull .rsc; its byte counters are cumulative. This script:
#   1) reads each queue's tx/rx totals
#   2) resets the counters (so next read = delta)
#   3) POSTs the deltas to /api/cyber/roam/usage, where they land on
#      the SIM's active subscription as consumed_bytes — powering the
#      app progress bar, the 10% low-quota push, and exhaustion.
#
# Deploy (after enabling device-mode scheduler via RESET press):
#   /system scheduler add name=cyber-usage interval=60s \
#     on-event="/import file=cyber-usage.rsc" comment="cyber:usage"
# or paste the body below into a /system script + scheduler.
# ------------------------------------------------------------
:local token "ROAM_AGENT_TOKEN_HERE"
:local url "https://staging.saiberwifi.net/api/cyber/roam/usage"
:local body ""
:foreach q in=[/queue simple find name~"^cyber-"] do={
  :local qname [/queue simple get $q name]
  :local ip [:pick $qname 6 [:len $qname]]
  :local counters [/queue simple get $q bytes]
  :local slash [:find $counters "/"]
  :local rx [:pick $counters 0 $slash]
  :local tx [:pick $counters ($slash + 1) [:len $counters]]
  :local tot ($rx + $tx)
  :if ($tot > 0) do={
    :set body ($body . "{\"client_ip\":\"" . $ip . "\",\"bytes\":" . $tot . "},")
  }
  /queue simple reset-counters $q
}
:if ([:len $body] > 0) do={
  :set body ("{\"entries\":[" . [:pick $body 0 ([:len $body] - 1)] . "]}")
  :do {
    /tool fetch url=$url http-method=post \
      http-header-field=("X-Roam-Token: " . $token . ",Content-Type: application/json") \
      http-data=$body keep-result=no
  } on-error={ :log warning "cyber-usage: report failed" }
}
