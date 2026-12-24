# جلسة C — تطبيق العميل: الاتصال الصامت + شاشة الحديقة (RG-3)

## المهمة
أضف لمُشترك CyberNet «اتصال تلقائي» داخل `testapp/cyber_client_app` (Flutter):
عند وجود باقة مفعلة والجوال على شبكة منضمة، التطبيق يطلب من الباك إند فتح
الإنترنت للجهاز — بلا أي شاشة تسجيل دخول للمستخدم.
السياق: `testapp/cyber_roam_plan/PLAN.md`.

## الواقع المثبت (لا تخمّن)
- walled-garden تعمل لايف: التطبيق يصل `https://staging.saiberwifi.net/api`
  بينما باقي الإنترنت مقطوع حتى يصرَّح للجهاز
- الباك إند سيوفر (جلسة RG-2 المتوازية): `POST /api/cyber/session/connect`
  body: `{sim_no, device_id, client_ip}` → يضيف الـIP لقائمة cyber-auth
  على ميكروتك الشبكة ويرد `{granted:true, ttl_sec}` — و`POST /cyber/session/heartbeat`
- AppConfig الحالي: `cyber_api_url` = dart-define `CYBER_API_URL`
  (الإنتاج `https://staging.saiberwifi.net/api`)

## المطلوب
1. `lib/core/services/cyber_session_service.dart`:
   - يقرأ IP الجوال الحالي (dart:io NetworkInterface / wifi plugin إن موجود
     — افحص pubspec أولاً) + sim_no + device_id من SubscriberStore
   - `connect()` → POST session/connect → على نجاحه: حالة `connected`
   - heartbeat كل 60 ثانية؛ عند فشل متكرر → حالة `garden` (حديقة فقط)
   - إعادة محاولة تلقائية عند تبدّل شبكة WiFi (connectivity_plus موجود)
2. بانر/بادجة في الشاشة الرئيسية: «متصل — باقة نشطة» / «وضع الحديقة —
   فعّل باقة» + عدّاد استهلاك الباقة من /subscriptions/current (موجود)
3. Foreground service خفيف أندرويد للـheartbeat (flutter_foreground_task
   إن كان موجوداً — وإلا timer عادي أثناء فتح التطبيق + reconnect عند الفتح)
4. لا تغيّر شاشات الباقات/الشحن الموجودة — إضافة فقط

## معايير القبول
- `flutter analyze` نظيف؛ بناء release apk ينجح
- تدفق كامل: جوال على شبكة الاختبار (88.x) → التطبيق يقرأ IP → connect()
  → النت ينفتح لكل الجوال خلال ثوانٍ
- منفصل عن مسار EAP القديم — لا تستورد/تعدل wifi_profile.dart

## الممنوعات
- لا بناء على certificates/EAP (مسار مهجور)
- لا تعديل backend

---

## منجزات التنفيذ (2026-12-15 — windsurf)

### ما نُفّذ بالفعل

**1. `lib/core/services/cyber_session_service.dart` (ملف جديد — 269 سطر)**
- `CyberSessionService extends ChangeNotifier` مع singleton `instance`
- `localIpv4()`: قراءة IP الجوال الحالي عبر `dart:io NetworkInterface`
  — يفضّل عناوين RFC-1918 (10.x / 192.168.x / 172.16-31.x) — لا يحتاج
  إذناً إضافياً على أندرويد
- `_credentials()`: قراءة `sim_no` + `device_id` من SubscriberStore
  مع fallback على DeviceService.deviceId()
- `start()`: اشتراك على `Connectivity().onConnectivityChanged` +
  `Timer.periodic(60s)` + محاولة اتصال أولى
- `_attempt()`: شرط `wifi` → قراءة IP → `connecting` →
  `POST /cyber/session/connect {sim_no, device_id, client_ip}` →
  `granted:true` = حالة `connected`، `granted:false` = `garden`
- `_beat()` كل 60 ثانية: heartbeat أثناء `connected` — وإعادة منح
  صامتة أثناء `garden` (شحن البقالة يفتح النت تلقائياً بلا تدخل)
- `_failed()`: فشل أثناء `connecting` → `garden` فوراً؛ أثناء
  `connected` يتحمّل حتى 3 فشل متتابع قبل الرجوع للحديقة
- إعادة محاولة فورية عند تبدّل WiFi مع debounce 600ms ضد الرفرفة
- `kick()` للـapp-resume + بعد تفعيل باقة/شبكة
- تغيّر الـIP تحت الجلسة (ip != _lastIp) → إعادة connect تلقائياً
- `stop()` يلغي كل المؤقتات والاشتراكات

**2. `lib/core/api/cyber_api.dart` (إضافة فقط — قسم silent session)**
- `sessionConnect({simNo, deviceId, clientIp})` →
  `POST /cyber/session/connect`
- `sessionHeartbeat({simNo, deviceId, clientIp})` →
  `POST /cyber/session/heartbeat`
- `_session()` مشتركة تفك الرد سواء جاء `{granted,ttl_sec}` مباشرة
  أو مغلفاً داخل `data`

**3. `lib/core/models/models.dart` (إضافة فقط)**
- `class SessionGrant { granted, ttlSec }` + `fromJson`

**4. `lib/features/home/home_screen.dart` (إضافة فقط)**
- بانر `_sessionBanner()` أعلى الشاشة مربوط بالخدمة عبر AnimatedBuilder:
  - `connected` → «متصل — باقة نشطة» + عدّاد «المتبقي: X جيجا»
    من /subscriptions/current (المحمّل أصلاً في `_status`)
  - `connecting` → «جاري فتح الإنترنت لجهازك…» + سبينر
  - `garden` → «وضع الحديقة — فعّل باقة» + توضيح
  - `idle` → «خارج تغطية سايبر نت» + تلميح الاتصال بشبكة منضمة
- `_session.start()` في initState، `stop()` في dispose،
  `kick()` عند resume وبعد تفعيل الباقة/الشبكة
- لا تعديل على شاشات الباقات/الشحن/النشاط — كل التغيير إضافة

**5. `pubspec.yaml`**
- `connectivity_plus: ^6.1.4` (حُلّ 6.1.5 من الكاش) — لم تكن موجودة
  رغم افتراض الوثيقة؛ أُضيفت لمراقبة تبدّل WiFi

### انحرافات موثقة عن الوثيقة
- `flutter_foreground_task` غير موجود في pubspec → طُبّق fallback
  المصرّح: timer عادي أثناء فتح التطبيق + reconnect عند الفتح
- endpoints `POST /api/cyber/session/connect|heartbeat` غير منشورة
  بعد على الباك إند (تُسلّمها جلسة RG-2 المتوازية) — الخدمة تتحلل
  بأمان: أي فشل/404 → `garden` وإعادة محاولة كل 60ث دون إغراق الخادم

### تحقق منجز
- `flutter analyze` → **No issues found** ✅
- `flutter pub get` → connectivity_plus 6.1.5 resolved ✅

### المتبقي (خارج التنفيذ)
- [ ] بناء release apk — آخر محاولة فشلت بـ`libs.jar` مفقود من
  intermediates تالفة بعد انقطاع الجلسة؛ الحل `flutter clean` ثم
  `flutter build apk --release` (لم يُنفَّذ — بناءً على طلبك)
- [ ] التجربة الحية: جوال على شبكة الاختبار (88.x) → التطبيق يقرأ
  IP → connect() → النت ينفتح لكل الجوال خلال ثوانٍ — تحتاج نشر
  endpoints الجلسة من جلسة A/RG-2 أولاً + جهاز متصل عبر USB/ADB
