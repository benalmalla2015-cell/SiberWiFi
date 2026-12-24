"""Session A deploy — cyber_roam data layer (RG-0 + RG-6).

Uploads the networks/usage/earnings/payout migrations + models +
CyberSettlementService to staging-app, then runs migrate --force.
Same paramiko transport as deploy_cyber_backend.py, scoped to the
session-A file set only (roam gate / Filament / routes stay with
their owning sessions).
"""
import os
import sys
import time

import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"

FILES = [
    # migrations — roam grants + the 2026_12_14 session-A batch
    "database/migrations/2026_12_13_120001_create_cyber_roam_grants_table.php",
    "database/migrations/2026_12_14_000001_create_cyber_networks_table.php",
    "database/migrations/2026_12_14_000002_create_cyber_usage_sessions_table.php",
    "database/migrations/2026_12_14_000003_create_cyber_payout_requests_table.php",
    "database/migrations/2026_12_14_000004_create_cyber_owner_earnings_table.php",
    "database/migrations/2026_12_14_000005_add_network_id_to_cyber_subscriptions_table.php",
    "database/migrations/2026_12_14_000006_add_duration_hours_to_cyber_packages_table.php",
    "database/migrations/2026_12_14_000007_seed_cyber_settings.php",
    # models
    "app/Models/CyberNetwork.php",
    "app/Models/CyberUsageSession.php",
    "app/Models/CyberOwnerEarning.php",
    "app/Models/CyberPayoutRequest.php",
    "app/Models/CyberRoamGrant.php",
    "app/Models/CyberPackage.php",
    "app/Models/CyberSubscription.php",
    # services
    "app/Services/CyberSettlementService.php",
]

BACKEND = os.path.join(ROOT, "testapp", "backend")

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
for attempt in range(5):
    try:
        client.connect("145.79.58.88", port=65002, username="u170359695",
                       password="32151573MRSmr$",
                       timeout=30, banner_timeout=120, auth_timeout=120)
        break
    except Exception as e:  # noqa: BLE001
        print(f"attempt {attempt + 1}: {e}", file=sys.stderr)
        time.sleep(10)
else:
    sys.exit(1)

sftp = client.open_sftp()
for rel in FILES:
    local_abs = os.path.join(BACKEND, rel.replace("/", os.sep))
    if not os.path.exists(local_abs):
        print(f"MISSING {rel}", file=sys.stderr)
        continue
    remote = f"{REMOTE_APP}/{rel}"
    sftp.put(local_abs, remote + ".uploaded")
    _, out, err = client.exec_command(
        f"mv {remote}.uploaded {remote} && echo OK {rel}")
    out.channel.recv_exit_status()
    print(out.read().decode().strip(), err.read().decode().strip())
sftp.close()

_, out, err = client.exec_command(
    f"cd {REMOTE_APP} && php artisan migrate --force "
    "&& php artisan migrate:status 2>&1 | grep -i cyber "
    "&& echo DEPLOYED")
out.channel.recv_exit_status()
print(out.read().decode(), err.read().decode(), file=sys.stderr)
client.close()
