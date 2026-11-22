"""Check mikrotik subscription state (plans/settings/subs) on staging."""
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
$kernel = $app->make(Illuminate\Contracts\Console\Kernel::class);
$kernel->bootstrap();

echo "PLANS:\n";
print_r(App\Models\MikrotikPlan::select('id','name','price','duration_days','is_active','features')->get()->toArray());
echo "SETTINGS:\n";
print_r(App\Models\AppSetting::where('key','like','mikrotik.%')->pluck('value','key')->toArray());
$u = App\Models\User::where('phone','700000002')->first();
echo "SUBS:\n";
if ($u) {
    print_r(App\Models\MikrotikSubscription::where('user_id',$u->id)
        ->select('id','status','plan_id','starts_at','ends_at')->get()->toArray());
}
"""


def main():
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(HOST, port=PORT, username=USER, password=PASSWORD,
                   timeout=30, banner_timeout=120, auth_timeout=120)

    open('_mtk_check.php', 'w', encoding='utf-8').write(PHP)
    sftp = client.open_sftp()
    sftp.put('_mtk_check.php', f'{REMOTE_APP}/_mtk_check.php')
    sftp.close()
    os.remove('_mtk_check.php')

    cmd = f"cd {REMOTE_APP} && php _mtk_check.php; rm -f _mtk_check.php"
    _, out, err = client.exec_command(cmd)
    out.channel.settimeout(90)
    print(out.read().decode(errors='replace'))
    e = err.read().decode(errors='replace')
    if e:
        print('ERR:', e[:1200])
    client.close()


if __name__ == '__main__':
    main()
