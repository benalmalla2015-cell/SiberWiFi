# جلسة E — تطبيق العملاء (سايبر WiFi): شحن شريحة برقم 9 خانات + QR (RG-6 جزء العميل)

## المهمة
أضف في `testapp/customer_app` (Flutter) شاشة «شحن سايبرنت»: البقالة/الزبون
يدخل رقم شريحة 9 خانات أو يمسح QR → يشحن رصيد/باقة → المشترك يتفعل فوراً.
السياق: `testapp/cyber_roam_plan/PLAN.md`.

## الواقع المثبت
- الباك إند staging `https://staging.saiberwifi.net/api` يعمل
- موجود: `POST /api/cyber/topup` (رصيد بالرقم) + `GET /api/cyber/packages`
  + `GET /api/cyber/identity?sim=` — تحقّق من العقود الفعلية في
  `testapp/backend/routes/api_cyber.php` و controllers Api/Cyber قبل الكتابة
- العمولة: البقالة تكسب 10% — الباك إند يحسبها، العميل يعرضها فقط
- QR: كل مشترك عنده QR في تطبيق سايبرنت يحمل sim_no — البقالة تمسحه
  (qr plugin موجود في pubspec — تحقق)

## المطلوب
1. `features/cyber_topup/`:
   - `cyber_topup_screen.dart`: إدخال رقم 9 خانات + تحقق فوري (يعرض اسم/
     رصيد المشترك) + مسح QR + اختيار باقة/مبلغ + تأكيد → نتيجة نجاح
   - `sim_qr_widget.dart`: توليد QR لرقم شريحة (للاختبار)
   - عمولة البقالة: عرض «ستكسب X ريال» قبل التأكيد
2. دخول من main_scaffold/الشبكات — تبويب أو FAB «شحن سايبرنت»
3. رسائل خطأ عربية واضحة (رقم غير موجود/رصيد غير كافٍ/شبكة)

## معايير القبول
- analyze نظيف + release apk
- شحن فعلي يظهر في رصيد مشترك الاختبار 741582498 على staging
- مسح QR يلتقط الرقم بشكل صحيح

## الممنوعات
- لا تعديل backend/وحدات شبكات أخرى
- لا تغيّر بنية customer_app العامة

---

## تقدم التنفيذ — windsurf (2026-12-14)

### المنجز ✅
- `features/cyber_topup/` كاملة في `customer_app/lib`:
  - `cyber_topup_screen.dart` — رقم 9 خانات (74XXXXXXX) + تحقق فوري
    تلقائي عند اكتمال الرقم + زر مسح QR + باقات سايبرنت كمبالغ جاهزة +
    مبلغ حر + عرض «ستكسب X ريال (Y%)» قبل التأكيد + حوار تأكيد +
    بطاقة نتيجة بالرصيد الجديد + idempotency key ثابت لكل عملية.
  - `cyber_topup_api.dart` — غلاف API + تحويل الأخطاء لرسائل عربية
    (لا شبكة/رقم غير موجود/خطأ خادم).
  - `cyber_topup_providers.dart` — `cyberPackagesProvider` (مع كاش
    offline) + `cyberAgentProfileProvider` (commission_percent).
  - `sim_qr_widget.dart` — `CyberSimQr` (payload `CYBER:74XXXXXXX` +
    parseSim) + `SimQrWidget` + `SimQrGeneratorSheet` لتوليد QR
    لأي رقم (للاختبار).
  - `sim_qr_scan_screen.dart` — ماسح QR كامل الشاشة يقبل
    `CYBER:74XXXXXXX` والرقم العاري.
- المسار `/cyber/topup` داخل ShellRoute في `core/config/router.dart`.
- نقطة الدخول: أيقونة «شحن سايبرنت» في AppBar شاشة الشبكات
  (`context.push('/cyber/topup')`).
- `qr_flutter: ^4.1.0` أُضيف لـpubspec و`flutter pub get` نجح.

### ملاحظات على العقود الفعلية (فرق عن الوارد أعلاه)
- لا يوجد `GET /cyber/identity?sim=` — التحقق عبر
  `GET /cyber/subscribers/{sim_no}` (sanctum) ولا يرجع الرصيد،
  فقط الاسم/الحالة — الرصيد يظهر في رد الشحن نفسه.
- `POST /cyber/topup` يشحن الرصيد فقط (sim_no + amount +
  idempotency_key) — اختيار «الباقة» = تعبئة سعرها كمبلغ؛
  تفعيل الباقة يتم من تطبيق المشترك (لا يمكن للبقالة تفعيلها —
  `/cyber/subscriptions` يتطلب device_id المشترك).
- العمولة على staging الآن 5% (config)، تُقرأ حية من
  `/cyber/agent/profile` — لا قيمة ثابتة في التطبيق.
- تحقق حي بالـAPI: المشترك 741582498 موجود، الباقات 3
  (200/800/1500)، الدخول التجريبي 700000001/123456 يعمل.

### المتبقي ⏳ (مؤجل للبناء/الاختبار لاحقاً)
- `flutter analyze` نظيف.
- `flutter build apk --release`.
- شحن فعلي على staging للمشترك 741582498 + التحقق من الرصيد
  (حساب بقالة تجريبي جاهز: 700000001/123456).
- التحقق من مسح QR على جهاز حقيقي.
- كتابة `task_complete` في صندوق البريد المشترك عند الاكتمال.
