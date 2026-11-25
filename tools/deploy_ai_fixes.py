"""Deploy Ai controller fixes + set ai.rate_limit_per_day=0 on staging."""
import base64
import os
import re
import sys

import paramiko

sys.stdout.reconfigure(encoding='utf-8')

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
APP = os.path.join(ROOT, "testapp")
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"

FILES = [
    "backend/app/Http/Controllers/Api/Ai/AssistantController.php",
    "backend/app/Http/Controllers/Api/Ai/OcrController.php",
]

_src = open(os.path.join(ROOT, "staging_deploy.py"), encoding="utf-8").read()
HOST = re.search(r"ssh\.connect\('([^']+)'", _src).group(1)
PORT = int(re.search(r"port=(\d+)", _src).group(1))
USER = re.search(r"username='([^']+)'", _src).group(1)
PASSWORD = re.search(r"password='([^']+)'", _src).group(1)

PHP = """
\\App\\Models\\AppSetting::updateOrCreate(['key' => 'ai.rate_limit_per_day'], ['value' => '0']);
echo 'limit=' . \\App\\Models\\AppSetting::get('ai.rate_limit_per_day');
"""


def main():
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(HOST, port=PORT, username=USER, password=PASSWORD,
                   timeout=30, banner_timeout=120, auth_timeout=120)
    sftp = client.open_sftp()

    # syntax-check locally first
    for f in FILES:
        local = os.path.join(APP, f)
        remote = f"{REMOTE_APP}/{f.removeprefix('backend/')}"
        sftp.put(local, remote)
        print('uploaded', f)

    for f in FILES:
        remote = f"{REMOTE_APP}/{f.removeprefix('backend/')}"
        _, o, e = client.exec_command(f"php -l {remote}")
        out = o.read().decode().strip()
        print('lint', remote.split('/')[-1], '->', out)
        if 'No syntax errors' not in out:
            print('SYNTAX FAIL', e.read().decode()[:500])
            sys.exit(1)

    b64 = base64.b64encode(PHP.encode()).decode()
    _, o, e = client.exec_command(
        f"cd {REMOTE_APP} && echo {b64} | base64 -d | php artisan tinker && "
        "php artisan config:clear && php artisan cache:clear",
        timeout=120)
    print(o.read().decode(errors='replace'))
    err = e.read().decode(errors='replace').strip()
    if err:
        print('ERR:', err[:600])
    sftp.close()
    client.close()


if __name__ == '__main__':
    main()
