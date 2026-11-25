"""Check ai.* settings on staging (flags + key presence, never values)."""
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

PHP = r"""<?php
require __DIR__ . '/vendor/autoload.php';
$app = require __DIR__ . '/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

foreach (App\Models\AppSetting::where('key','like','ai.%')->pluck('value','key') as $k => $v) {
    if (str_contains($k, 'key')) {
        echo "$k => " . (strlen((string)$v) ? 'SET(len=' . strlen((string)$v) . ')' : 'EMPTY') . "\n";
    } else {
        echo "$k => " . substr((string)$v, 0, 400) . "\n";
    }
}
echo "ENV ocr owner: " . (config('ai.ocr.key_owner') ? 'SET' : 'EMPTY') . "\n";
echo "ENV ocr customer: " . (config('ai.ocr.key_customer') ? 'SET' : 'EMPTY') . "\n";
echo "ENV groq owner: " . (config('ai.groq.keys_owner') ? 'SET' : 'EMPTY') . "\n";
echo "ocr base_url: " . config('ai.ocr.base_url') . "\n";
"""


def main():
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(HOST, port=PORT, username=USER, password=PASSWORD,
                   timeout=30, banner_timeout=120, auth_timeout=120)
    open('_ai_cfg.php', 'w', encoding='utf-8').write(PHP)
    sftp = client.open_sftp()
    sftp.put('_ai_cfg.php', f'{REMOTE_APP}/_ai_cfg.php')
    sftp.close()
    os.remove('_ai_cfg.php')
    _, out, err = client.exec_command(
        f"cd {REMOTE_APP} && php _ai_cfg.php; rm -f _ai_cfg.php")
    out.channel.settimeout(90)
    print(out.read().decode(errors='replace'))
    e = err.read().decode(errors='replace')
    if e:
        print('ERR:', e[:800])
    client.close()


if __name__ == '__main__':
    main()
