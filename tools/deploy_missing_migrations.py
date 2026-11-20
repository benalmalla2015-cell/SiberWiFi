"""Upload migration files missing on staging, then run php artisan migrate."""
import os
import re
import sys
import time

import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
LOCAL_MIG = os.path.join(ROOT, r"testapp\backend\database\migrations")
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

_, out, _ = client.exec_command(f"ls {REMOTE_APP}/database/migrations/")
out.channel.recv_exit_status()
remote = set(out.read().decode().split())
local = set(os.listdir(LOCAL_MIG))
missing = sorted(local - remote)
print(f"{len(missing)} missing on staging:")
for f in missing:
    print("  ", f)

if missing:
    sftp = client.open_sftp()
    for f in missing:
        sftp.put(os.path.join(LOCAL_MIG, f),
                 f"{REMOTE_APP}/database/migrations/{f}.uploaded")
        _, o, e = client.exec_command(
            f"mv {REMOTE_APP}/database/migrations/{f}.uploaded "
            f"{REMOTE_APP}/database/migrations/{f} && echo OK {f}")
        o.channel.recv_exit_status()
        line = o.read().decode().strip() or e.read().decode().strip()
        print("  uploaded:", line)
    sftp.close()

    _, out, err = client.exec_command(
        f"cd {REMOTE_APP} && php artisan migrate --force "
        f"&& php artisan config:clear && php artisan cache:clear && echo DEPLOYED",
        timeout=300)
    out.channel.recv_exit_status()
    print(out.read().decode())
    print(err.read().decode(), file=sys.stderr)
client.close()
