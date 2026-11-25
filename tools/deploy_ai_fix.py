"""Deploy the persona_index tinyint fix to staging."""
import os, sys, time
import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"
FILES = [
    ("testapp/backend/app/Http/Controllers/Api/Ai/AssistantController.php",
     "app/Http/Controllers/Api/Ai/AssistantController.php"),
    ("testapp/backend/app/Http/Controllers/Api/Ai/OcrController.php",
     "app/Http/Controllers/Api/Ai/OcrController.php"),
]

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
for attempt in range(5):
    try:
        client.connect('145.79.58.88', port=65002, username='u170359695',
                       password='32151573MRSmr$',
                       timeout=30, banner_timeout=120, auth_timeout=120)
        break
    except Exception as e:
        print(f"attempt {attempt + 1}: {e}", file=sys.stderr); time.sleep(10)
else:
    sys.exit(1)

sftp = client.open_sftp()
for local_rel, remote_rel in FILES:
    sftp.put(os.path.join(ROOT, local_rel), f"{REMOTE_APP}/{remote_rel}.uploaded")
    _, out, err = client.exec_command(
        f"mv {REMOTE_APP}/{remote_rel}.uploaded {REMOTE_APP}/{remote_rel} && echo OK {remote_rel}"
    )
    out.channel.recv_exit_status()
    print(out.read().decode().strip())
sftp.close()
client.close()
print("FIX DEPLOYED")
