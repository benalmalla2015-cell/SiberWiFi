"""Reproduce /ai/chat + /ai/ocr failures on staging with a temp token."""
import base64
import os
import re
import sys

import paramiko
import requests

sys.stdout.reconfigure(encoding='utf-8')

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"
API = "https://staging.saiberwifi.net/api"

_src = open(os.path.join(ROOT, "staging_deploy.py"), encoding="utf-8").read()
HOST = re.search(r"ssh\.connect\('([^']+)'", _src).group(1)
PORT = int(re.search(r"port=(\d+)", _src).group(1))
USER = re.search(r"username='([^']+)'", _src).group(1)
PASSWORD = re.search(r"password='([^']+)'", _src).group(1)

PHP_TOKEN = """
$u = \\App\\Models\\User::where('phone','700000002')->first();
echo $u->createToken('ai-repro')->plainTextToken;
"""


def ssh_php(client, php):
    b64 = base64.b64encode(php.encode()).decode()
    _, o, e = client.exec_command(
        f"cd {REMOTE_APP} && echo {b64} | base64 -d | php artisan tinker",
        timeout=120)
    return o.read().decode(errors='replace'), e.read().decode(errors='replace')


def main():
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(HOST, port=PORT, username=USER, password=PASSWORD,
                   timeout=30, banner_timeout=120, auth_timeout=120)

    out, err = ssh_php(client, PHP_TOKEN)
    m = re.search(r'\d+\|[A-Za-z0-9]+', out)
    if not m:
        print('TOKEN FAILED:', out[:500], err[:500])
        sys.exit(1)
    token = m.group(0)
    print('token ok')

    h = {'Authorization': f'Bearer {token}', 'Accept': 'application/json'}

    # 1) chat exactly as the app sends it (context = object)
    r = requests.post(f'{API}/ai/chat', headers=h, data={
        'message': 'كم رصيدي؟',
        'context[app]': 'network_owner',
    }, timeout=40)
    print('CHAT obj-context:', r.status_code, r.text[:300])

    # 2) chat with string context
    r = requests.post(f'{API}/ai/chat', headers=h, data={
        'message': 'كم رصيدي؟',
        'context': 'قناة: تطبيق صاحب الشبكة',
    }, timeout=60)
    print('CHAT str-context:', r.status_code, r.text[:300])

    # 3) ocr with a tiny generated PNG (real receipt-like won't parse but
    #    we want the CODE + message, not extraction quality)
    import io
    try:
        from PIL import Image, ImageDraw
        img = Image.new('RGB', (600, 300), 'white')
        d = ImageDraw.Draw(img)
        d.text((20, 120), 'Receipt 1500 YER Ref 998877 Sender Test', fill='black')
        buf = io.BytesIO()
        img.save(buf, 'PNG')
        files = {'image': ('receipt.png', buf.getvalue(), 'image/png')}
    except ImportError:
        files = None

    if files:
        r = requests.post(f'{API}/ai/ocr', headers=h, files=files, timeout=60)
        print('OCR:', r.status_code, r.text[:400])

    # cleanup — revoke the token
    _, _ = ssh_php(client, """
$u = \\App\\Models\\User::where('phone','700000002')->first();
$u->tokens()->where('name','ai-repro')->delete();
echo 'revoked';
""")
    client.close()


if __name__ == '__main__':
    main()
