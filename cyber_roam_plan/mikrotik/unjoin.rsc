# ============================================================================
# CyberNet Roaming - UNJOIN: remove every cyber-* element (full rollback)
# Paste into New Terminal or run via /import. Idempotent. Restores the router
# exactly as it was - nothing outside the cyber namespace is touched.
# ============================================================================

# 1. watchdog first (stops logging noise while the rest is removed)
/system scheduler remove [find name~"^cyber-"]
/system script remove [find name~"^cyber-"]

# 2. firewall elements we own (covers any version of the template)
/ip firewall filter remove [find comment~"cyber"]
/ip firewall nat remove [find comment~"cyber"]
/ip firewall mangle remove [find comment~"cyber"]
/ip firewall raw remove [find comment~"cyber"]
/ip firewall layer7-protocol remove [find name~"cyber"]

# 3. address lists: our garden + all runtime client grants
/ip firewall address-list remove [find comment~"cyber"]
/ip firewall address-list remove [find list~"cyber"]

# 4. watchdog state variables
:global cyberU;:global cyberF;:unset cyberU;:unset cyberF

:log info "cybernet: unjoined - all cyber-* elements removed"
