# جلسة F — لوحة Filament: باقات المنصة + الشبكات + العمولات + السحب (RG-5)

## المهمة
أضف في `testapp/backend` (Laravel 12 + Filament) إدارة منصة CyberNet Roaming:
باقات موحدة، شبكات منضمة، عمولات، طلبات سحب المالكين.
السياق: `testapp/cyber_roam_plan/PLAN.md`.

## الواقع المثبت
- Filament مثبت ويعمل — موارد موجودة: AccPlanResource, MikrotikPlanResource…
  (ابنِ بنفس النمط: `app/Filament/Resources/*`)
- جداول جديدة من جلسة A (لا تنتظرها — اكتب migrations هنا إن غابت):
  cyber_networks, cyber_usage_sessions, cyber_owner_earnings, cyber_payout_requests
- `AppSetting` موجود للإعدادات (نمط acc.*) — استخدم مفاتيح `cyber.*`

## المطلوب
1. `CyberNetworkResource`: قائمة الشبكات (اسم/مالك/NAS-ID/حالة/استهلاك) +
   اعتماد/تعليق + عرض أرباح + secrets مشفرة (عرض masked)
2. `CyberPackageResource`: CRUD باقات المنصة (الاسم، سعة MB/GB، المدة
   بالساعات/الأيام، سعر الجنوب، `is_active`) — القيم الافتراضية:
   200/400MB/1يوم، 1000/3GB/7أيام، 3000/20GB/30يوم
3. `CyberPayoutRequestResource`: قائمة طلبات السحب + approve/pay/reject actions
   مع ملاحظة إدارية
4. صفحة إعدادات `CyberSettings`: cyber.commission_pct (default 10),
   cyber.agent_commission_pct (10), cyber.api_hosts (قائمة بيضاء للحديقة)
5. Widget إحصائي: إجمالي الشبكات + GB مستهلكة اليوم + عمولات الشهر

## معايير القبول
- `php artisan migrate` ينجح على staging
- الموارد تظهر في لوحة Filament وتعمل CRUD كاملة
- لا كسر لأي migration/مورد قائم

## الممنوعات
- لا تعديل routes/api_cyber.php أو controllers الموجودة
- لا إعادة تسمية لجداول cyber القائمة
