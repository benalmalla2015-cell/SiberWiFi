"""Read-only remote checks on staging (migration status, table existence)."""
import os
import re
import sys
import time

import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"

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

CMD = (
    f"cd {REMOTE_APP} && "
    "echo '--- journal/backup routes in deployed api_accounting.php ---' && "
    "grep -n 'journal\\|backup' routes/api_accounting.php | head -15 ; "
    "echo '--- route:list check ---' && "
    "php artisan route:list --path=accounting 2>&1 | grep -i 'journal\\|backup\\|sync' | head -15 ; "
    "echo '--- route cache files ---' && ls -la bootstrap/cache/routes* 2>&1"
)
_, out, err = client.exec_command(CMD, timeout=120)
out.channel.recv_exit_status()
print(out.read().decode())
print(err.read().decode(), file=sys.stderr)
client.close()
