# ============================================================================
# CyberNet Roaming - walled-garden template v0  (RouterOS 6.49+, lab hEX 6.49.23)
# ----------------------------------------------------------------------------
# Join = apply this file on the owner router WITHOUT touching existing config.
# Every element we create carries comment="cyber:*" (or name~"cyber-"), so
# unjoin.rsc removes us completely and leaves no trace.
#
# Parameters - rendered by push-template.py, or edited by hand before pasting:
#   {{LAN_IFACE}} - client LAN interface, e.g. bridge-lab
#                   (for an interface LIST write in-interface-list=NAME instead
#                    of in-interface=, or pass --lan list:NAME to the pusher)
#   {{API_HOST}}  - primary API hostname; RouterOS re-resolves FQDN entries
#                   in address-list automatically (per DNS TTL)
#   {{API_HOST2}} - backup API hostname (delete the line / pass empty if none)
#
# Rule order: every rule uses place-before=0 (insert at TOP), so the file
# writes them bottom-up. Final forward order:
#   cyber:app -> cyber:auth -> cyber:block
#
# Section 0 removes elements of a previous join -> idempotent re-run.
# Runtime grants (list=cyber-auth, added later by our API) are NOT touched.
# ============================================================================

# ---- 0. cleanup of a previous join (terminal-paste syntax; the Python pusher
#         performs the same sweep natively and skips these lines) ------------
/system scheduler remove [find name~"^cyber-"]
/system script remove [find name~"^cyber-"]
/ip firewall filter remove [find comment~"cyber"]
/ip firewall address-list remove [find list="cyber-garden"]

# ---- 1. walled garden: allowed destinations --------------------------------
/ip firewall address-list add list=cyber-garden address={{API_HOST}} comment="cyber:api"
/ip firewall address-list add list=cyber-garden address={{API_HOST2}} comment="cyber:api2"

# ---- 2. forward gate (written bottom-up: DROP first, then the ACCEPTs) -----
/ip firewall filter add chain=forward in-interface={{LAN_IFACE}} action=drop place-before=0 comment="cyber:block"
/ip firewall filter add chain=forward in-interface={{LAN_IFACE}} src-address-list=cyber-auth action=accept place-before=0 comment="cyber:auth"
/ip firewall filter add chain=forward in-interface={{LAN_IFACE}} dst-address-list=cyber-garden action=accept place-before=0 comment="cyber:app"

# ---- 3. router-side services clients still need (input chain, additive) ----
# DNS resolves via the router itself (its upstream is 8.8.8.8). External DNS
# stays blocked by cyber:block -> no DNS bypass of the garden.
# DHCP accept keeps address assignment working even behind a strict input.
# Requires /ip dns set allow-remote-requests=yes when clients use the router
# as resolver (pusher flag --ensure-dns, or set it manually).
/ip firewall filter add chain=input in-interface={{LAN_IFACE}} protocol=udp dst-port=67,68 action=accept place-before=0 comment="cyber:dhcp"
/ip firewall filter add chain=input in-interface={{LAN_IFACE}} protocol=tcp dst-port=53 action=accept place-before=0 comment="cyber:dns-tcp"
/ip firewall filter add chain=input in-interface={{LAN_IFACE}} protocol=udp dst-port=53 action=accept place-before=0 comment="cyber:dns"

# ---- 4. cyber-guard: watchdog scheduler (optional; --no-guard to skip) -----
# Audit-only: logs user-db changes, new *.rsc export files on disk, and
# removal of the gate rules. It never re-adds rules and never blocks anyone.
/system scheduler add name=cyber-guard interval=5m comment="cyber:guard" on-event=":global cyberU;:global cyberF;:if ([:typeof \$cyberU]!=\"num\") do={:set cyberU [:len [/user find]]};:if ([:typeof \$cyberF]!=\"num\") do={:set cyberF [:len [/file find name~\".rsc\"]]};:local nu [:len [/user find]];:if (\$nu!=\$cyberU) do={:log warning (\"cyber-guard: users \".\$cyberU.\"->\".\$nu);:set cyberU \$nu};:local nf [:len [/file find name~\".rsc\"]];:if (\$nf!=\$cyberF) do={:log warning (\"cyber-guard: rsc-files \".\$cyberF.\"->\".\$nf);:set cyberF \$nf};:local nr [:len [/ip firewall filter find comment~\"cyber:\"]];:if (\$nr<3) do={:log error \"cyber-guard: gate rules missing\"}"
