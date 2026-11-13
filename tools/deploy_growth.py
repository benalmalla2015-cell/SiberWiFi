"""Deploy growth-loop backend files + run the settings migration on staging."""
import os
import re
import sys
import time

import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"

FILES = [
    ("testapp/backend/app/Http/Controllers/Api/NetworkOwner/NetworkOwnerMikrotikSubscriptionController.php",
     "app/Http/Controllers/Api/NetworkOwner/NetworkOwnerMikrotikSubscriptionController.php"),
    ("testapp/backend/app/Http/Controllers/Api/NetworkOwner/NetworkOwnerCardController.php",
     "app/Http/Controllers/Api/NetworkOwner/NetworkOwnerCardController.php"),
    ("testapp/backend/database/migrations/2026_11_13_000001_seed_growth_settings.php",
     "database/migrations/2026_11_13_000001_seed_growth_settings.php"),
]

_src = open(os.path.join(ROOT, "staging_deploy.py"), encoding="utf-8").read()
HOST = re.search(r"ssh\.connect\('([^']+)'", _src).group(1)
PORT = int(re.search(r"port=(\d+)", _src).group(1))
USER = re.search(r"username='([^']+)'", _src).group(1)
PASSWORD = re.search(r"password='([^']+)'", _src).group(1)

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
for attempt in range(5):
    try:
        client.connect(HOST, port=PORT, username=USER, password=PASSWORD,
                       timeout=30, banner_timeout=120, auth_timeout=120)
        break
    except Exception as e:  # noqa: BLE001
        print(f"attempt {attempt + 1}: {e}", file=sys.stderr)
        time.sleep(10)
else:
    sys.exit(1)

sftp = client.open_sftp()
for local_rel, remote_rel in FILES:
    sftp.put(os.path.join(ROOT, local_rel), f"{REMOTE_APP}/{remote_rel}.uploaded")
    _, out, err = client.exec_command(
        f"mv {REMOTE_APP}/{remote_rel}.uploaded {REMOTE_APP}/{remote_rel} && echo OK {remote_rel}"
    )
    out.channel.recv_exit_status()
    print(out.read().decode().strip(), err.read().decode().strip())
sftp.close()

_, out, err = client.exec_command(
    f"cd {REMOTE_APP} && php artisan migrate --force "
    f"&& php artisan config:clear && php artisan cache:clear && echo DEPLOYED"
)
out.channel.recv_exit_status()
print(out.read().decode(), err.read().decode(), file=sys.stderr)
client.close()
