"""Deploy AI backend files + env keys + run migrations on staging."""
import os
import re
import sys
import time

import paramiko

ROOT = r"C:\Users\HP\Desktop\saiberwifi"
REMOTE_APP = "/home/u170359695/domains/saiberwifi.net/staging-app"

FILES = [
    ("testapp/backend/config/ai.php", "config/ai.php"),
    ("testapp/backend/app/Providers/AiServiceProvider.php", "app/Providers/AiServiceProvider.php"),
    ("testapp/backend/routes/ai.php", "routes/ai.php"),
    ("testapp/backend/app/Services/Ai/AiKeyProvider.php", "app/Services/Ai/AiKeyProvider.php"),
    ("testapp/backend/app/Services/Ai/AiChatService.php", "app/Services/Ai/AiChatService.php"),
    ("testapp/backend/app/Services/Ai/PromptGuard.php", "app/Services/Ai/PromptGuard.php"),
    ("testapp/backend/app/Services/Ai/ReceiptParser.php", "app/Services/Ai/ReceiptParser.php"),
    ("testapp/backend/app/Http/Controllers/Api/Ai/AssistantController.php",
     "app/Http/Controllers/Api/Ai/AssistantController.php"),
    ("testapp/backend/app/Http/Controllers/Api/Ai/OcrController.php",
     "app/Http/Controllers/Api/Ai/OcrController.php"),
    ("testapp/backend/app/Models/AiMessage.php", "app/Models/AiMessage.php"),
    ("testapp/backend/app/Models/AiRateUsage.php", "app/Models/AiRateUsage.php"),
    ("testapp/backend/app/Filament/Pages/AiSettings.php", "app/Filament/Pages/AiSettings.php"),
    ("testapp/backend/resources/views/filament/pages/ai-settings.blade.php",
     "resources/views/filament/pages/ai-settings.blade.php"),
    ("testapp/backend/database/migrations/2026_11_13_100001_create_ai_rate_usage_table.php",
     "database/migrations/2026_11_13_100001_create_ai_rate_usage_table.php"),
    ("testapp/backend/database/migrations/2026_11_13_100002_create_ai_messages_table.php",
     "database/migrations/2026_11_13_100002_create_ai_messages_table.php"),
    ("testapp/backend/database/migrations/2026_11_13_100003_seed_ai_settings.php",
     "database/migrations/2026_11_13_100003_seed_ai_settings.php"),
    ("testapp/backend/bootstrap/providers.php", "bootstrap/providers.php"),
]

ENV_LINES = (
    "AI_GROQ_KEYS_CUSTOMER=" + os.environ.get("GROQ_C", ""),
    "AI_GROQ_KEYS_OWNER=" + os.environ.get("GROQ_O", ""),
    "AI_OPENROUTER_KEYS_CUSTOMER=" + os.environ.get("OR_C", ""),
    "AI_OPENROUTER_KEYS_OWNER=" + os.environ.get("OR_O", ""),
    "AI_OCR_KEY_CUSTOMER=" + os.environ.get("OCR_C", ""),
    "AI_OCR_KEY_OWNER=" + os.environ.get("OCR_O", ""),
)

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
for attempt in range(5):
    try:
        client.connect('145.79.58.88', port=65002, username='u170359695',
                       password='32151573MRSmr$',
                       timeout=30, banner_timeout=120, auth_timeout=120)
        break
    except Exception as e:  # noqa: BLE001
        print(f"attempt {attempt + 1}: {e}", file=sys.stderr)
        time.sleep(10)
else:
    sys.exit(1)

sftp = client.open_sftp()

# Ensure target dirs exist
for d in ["app/Services/Ai", "app/Http/Controllers/Api/Ai",
          "resources/views/filament/pages"]:
    client.exec_command(f"mkdir -p {REMOTE_APP}/{d}")[1].channel.recv_exit_status()

for local_rel, remote_rel in FILES:
    sftp.put(os.path.join(ROOT, local_rel), f"{REMOTE_APP}/{remote_rel}.uploaded")
    _, out, err = client.exec_command(
        f"mv {REMOTE_APP}/{remote_rel}.uploaded {REMOTE_APP}/{remote_rel} && echo OK {remote_rel}"
    )
    out.channel.recv_exit_status()
    print(out.read().decode().strip(), err.read().decode().strip())
sftp.close()

# Append env keys (idempotent — strip old AI_ lines first)
env_cmd = (
    f"cd {REMOTE_APP} && "
    "sed -i '/^AI_GROQ_KEYS_\\|^AI_OPENROUTER_KEYS_\\|^AI_OCR_KEY_/d' .env && "
    + "".join(f'echo "{line}" >> .env && ' for line in ENV_LINES)
    + "echo ENV_DONE"
)
_, out, err = client.exec_command(env_cmd)
out.channel.recv_exit_status()
print(out.read().decode(), err.read().decode(), file=sys.stderr)

_, out, err = client.exec_command(
    f"cd {REMOTE_APP} && php artisan migrate --force "
    f"&& php artisan config:clear && php artisan cache:clear "
    f"&& php artisan route:list --path=api/ai && echo DEPLOYED"
)
out.channel.recv_exit_status()
print(out.read().decode(), err.read().decode(), file=sys.stderr)
client.close()
