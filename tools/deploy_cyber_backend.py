"""Deploy CyberNet module (Track CYB) to staging: controllers, services,
routes, config, migrations, lab seeder + staged EAP-TLS cert bundle.

Same transport as deploy_ai_backend.py (paramiko SFTP -> staging-app).
Uploads land as .uploaded then get mv'd into place atomically, then we
migrate + seed + clear caches + print the cyber route list.
"""
import glob
import os
import sys
import time

import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"
BACKEND = os.path.join(ROOT, "testapp", "backend")

FILES = [
    ("testapp/backend/config/cyber.php", "config/cyber.php"),
    ("testapp/backend/bootstrap/providers.php", "bootstrap/providers.php"),
    ("testapp/backend/bootstrap/app.php", "bootstrap/app.php"),
    ("testapp/backend/routes/api_cyber.php", "routes/api_cyber.php"),
    ("testapp/backend/app/Providers/CyberServiceProvider.php",
     "app/Providers/CyberServiceProvider.php"),
    ("testapp/backend/app/Http/Middleware/CyberHmacMiddleware.php",
     "app/Http/Middleware/CyberHmacMiddleware.php"),
    ("testapp/backend/database/seeders/CyberCoveragePointSeeder.php",
     "database/seeders/CyberCoveragePointSeeder.php"),
    ("testapp/backend/database/seeders/CyberLabSeeder.php",
     "database/seeders/CyberLabSeeder.php"),
    # Staged EAP-TLS bundle for the lab subscriber (identity/certificate).
    ("testapp/backend/storage/app/cyber/certs/741582498.p12",
     "storage/app/cyber/certs/741582498.p12"),
    ("testapp/backend/storage/app/cyber/certs/ca.crt",
     "storage/app/cyber/certs/ca.crt"),
]

# Route fragments, controllers (recursive), services, models, migrations.
for p in glob.glob(os.path.join(BACKEND, "routes", "cyber", "*")):
    rel = os.path.relpath(p, ROOT).replace("\\", "/")
    FILES.append((rel, f"routes/cyber/{os.path.basename(p)}"))
for p in glob.glob(os.path.join(BACKEND, "app", "Http", "Controllers",
                                 "Api", "Cyber", "**", "*.php"),
                   recursive=True):
    rel = os.path.relpath(p, os.path.join(BACKEND, "app", "Http",
                                          "Controllers", "Api", "Cyber"))
    FILES.append((os.path.relpath(p, ROOT).replace("\\", "/"),
                  f"app/Http/Controllers/Api/Cyber/{rel.replace(os.sep, '/')}"))
for p in glob.glob(os.path.join(BACKEND, "app", "Services", "Cyber*.php")):
    FILES.append((os.path.relpath(p, ROOT).replace("\\", "/"),
                  f"app/Services/{os.path.basename(p)}"))
for p in glob.glob(os.path.join(BACKEND, "app", "Models", "Cyber*.php")):
    FILES.append((os.path.relpath(p, ROOT).replace("\\", "/"),
                  f"app/Models/{os.path.basename(p)}"))
for p in glob.glob(os.path.join(BACKEND, "database", "migrations",
                                "*cyber*.php")):
    FILES.append((os.path.relpath(p, ROOT).replace("\\", "/"),
                  f"database/migrations/{os.path.basename(p)}"))

DIRS = ["routes/cyber", "app/Http/Controllers/Api/Cyber",
        "app/Http/Controllers/Api/Cyber/Requests",
        "storage/app/cyber/certs"]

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
for d in DIRS:
    client.exec_command(f"mkdir -p {REMOTE_APP}/{d}")[1].channel.recv_exit_status()

for local_rel, remote_rel in FILES:
    local_abs = os.path.join(ROOT, local_rel)
    if not os.path.exists(local_abs):
        print(f"MISSING {local_rel}", file=sys.stderr)
        continue
    sftp.put(local_abs, f"{REMOTE_APP}/{remote_rel}.uploaded")
    _, out, err = client.exec_command(
        f"mv {REMOTE_APP}/{remote_rel}.uploaded {REMOTE_APP}/{remote_rel} "
        f"&& echo OK {remote_rel}")
    out.channel.recv_exit_status()
    e = err.read().decode().strip()
    print(out.read().decode().strip(), e)
sftp.close()

_, out, err = client.exec_command(
    f"cd {REMOTE_APP} && php artisan migrate --force "
    "&& php artisan db:seed --class=CyberLabSeeder --force "
    "&& php artisan config:clear && php artisan cache:clear "
    "&& php artisan route:clear "
    "&& php artisan route:list --path=api/cyber && echo DEPLOYED")
out.channel.recv_exit_status()
print(out.read().decode(), err.read().decode(), file=sys.stderr)
client.close()
