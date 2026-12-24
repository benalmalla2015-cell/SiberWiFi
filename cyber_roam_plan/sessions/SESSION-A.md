# جلسة A — نموذج الشبكات + الاقتصاد (RG-0 + RG-6) — باك إند Laravel

## المهمة
ابنِ نموذج تعدد الشبكات والمحاسبة بالاستهلاك لمنصة CyberNet Roaming (walled-garden). السياق الكامل: `testapp/cyber_roam_plan/PLAN.md`.

## بيئة العمل
- المشروع: `C:\Users\HP\Desktop\saiberwifi\testapp\backend` — Laravel 12 + Sanctum + Filament
- النشر على staging: SSH `145.79.58.88:65002` user `u170359695` pass `32151573MRSmr$`
  مسار التطبيق `/home/u170359695/domains/saiberwifi.net/staging-app`
  (استخدم paramiko — انظر `testapp/tools/deploy_cyber_backend.py` كمرجع)
- جداول cyber الموجودة على staging: cyber_subscribers, cyber_wallets, cyber_topups,
  cyber_packages, cyber_subscriptions, cyber_active_sessions + أخرى

## المطلوب بناؤه
1. Migration + Model `cyber_networks`:
   id, owner_user_id, name, nas_identifier (unique), radius_secret_hash,
   api_host, api_port, api_user, api_password_enc, status(pending/active/suspended),
   commission_pct (default 10), created/updated
2. Migration + Model `cyber_usage_sessions`:
   subscriber_id, network_id, nas_id, client_ip, client_mac, bytes_in, bytes_out,
   started_at, ended_at, last_interim_at
3. Migration + Model `cyber_owner_earnings` (ledger):
   network_id, usage_session_id, bytes, amount, currency, status(pending/payable/paid),
   payout_request_id nullable
4. Migration `cyber_payout_requests`: network_id, amount, status(pending/approved/paid/rejected),
   admin_note
5. `network_id` nullable على cyber_subscriptions (تسجيل أي شبكة استُهلكت فيها)
6. Service `CyberSettlementService`: يحسب استحقاق المالك من bytes الجلسة
   (سعر الباقة ÷ سعتها × بايت مستخدم) − عمولة المنصة `AppSetting cyber.commission_pct`
   ويقسّم عمولة البقالة عبر `topup.agent_id`
7. حماية: لا تلمس سلوك جداول cyber الحالية — إضافات فقط

## معايير القبول
- `php artisan migrate` ينجح على staging
- نماذج Eloquent بعلاقات صحيحة + تغطية حقلية كاملة
- CyberSettlementService::attributeSession() يوزّع مبلغ جلسة على network owner
- لا تعديل على أي endpoint موجود

## الممنوعات
- لا تغيّر routes/api_cyber.php ولا controllers الموجودة (محادثات أخرى تعمل عليها)
- لا تلمس frontend
