"""Enable ai flags on staging + live-test the assistant over HTTPS."""
import sys
import time
import paramiko
import urllib.request
import json

REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"
BASE = "https://staging.saiberwifi.net/api"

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

_, out, err = client.exec_command(
    f"cd {REMOTE_APP} && php artisan tinker --execute=\""
    "App\\Models\\AppSetting::updateOrCreate(['key'=>'ai.assistant.enabled'],['value'=>'1']);"
    "App\\Models\\AppSetting::updateOrCreate(['key'=>'ai.ocr.enabled'],['value'=>'1']);"
    "echo 'flags enabled';\" 2>&1"
)
out.channel.recv_exit_status()
print(out.read().decode(), err.read().decode(), file=sys.stderr)
client.close()

def post(path, payload, token=None):
    req = urllib.request.Request(
        BASE + path,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json", "Accept": "application/json"}
                | ({"Authorization": f"Bearer {token}"} if token else {}),
        method="POST")
    return json.load(urllib.request.urlopen(req, timeout=60))

def get(path, token):
    req = urllib.request.Request(BASE + path,
        headers={"Accept": "application/json", "Authorization": f"Bearer {token}"})
    return json.load(urllib.request.urlopen(req, timeout=60))

login = post("/auth/login", {"phone": "700000001", "password": "123456"})
token = login.get("token") or login.get("data", {}).get("token")
print("LOGIN:", "token" if token else login)

print("HEALTH:", json.dumps(get("/ai/health", token), ensure_ascii=False))
print("PERSONA:", json.dumps(get("/ai/persona", token), ensure_ascii=False))

chat = post("/ai/chat", {"message": "السلام عليكم، كيف أشوف رصيدي؟"}, token)
print("CHAT:", json.dumps(chat, ensure_ascii=False)[:900])
