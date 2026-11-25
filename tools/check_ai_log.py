"""Tail laravel.log for ai.* entries on staging."""
import os
import re
import sys

import paramiko

sys.stdout.reconfigure(encoding='utf-8')

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"

_src = open(os.path.join(ROOT, "staging_deploy.py"), encoding="utf-8").read()
HOST = re.search(r"ssh\.connect\('([^']+)'", _src).group(1)
PORT = int(re.search(r"port=(\d+)", _src).group(1))
USER = re.search(r"username='([^']+)'", _src).group(1)
PASSWORD = re.search(r"password='([^']+)'", _src).group(1)

c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(HOST, port=PORT, username=USER, password=PASSWORD,
          timeout=30, banner_timeout=120, auth_timeout=120)
_, out, err = c.exec_command(
    f"cd {REMOTE_APP} && grep -n 'ai\\.' storage/logs/laravel.log | tail -40")
out.channel.settimeout(60)
print(out.read().decode(errors='replace'))
e = err.read().decode(errors='replace')
if e:
    print('ERR:', e[:500])
c.close()
