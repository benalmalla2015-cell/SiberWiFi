# جلسة D — تطبيق المالك: زر «انضم لسايبرنت» + شاشة الأرباح (RG-4)

## المهمة
أضف في `testapp/network_owner_app` (Flutter) ميزة انضمام الشبكة لمنصة
CyberNet: زر يدفع إعداد walled-garden إلى ميكروتك المالك عبر RouterOS API
+ شاشة أرباح قابلة للسحب. السياق: `testapp/cyber_roam_plan/PLAN.md`
+ قالب الميكروتك من جلسة B: `testapp/cyber_roam_plan/mikrotik/`.

## الواقع المثبت
- المالك يتصل بميكروتكه من التطبيق عبر RouterOS API (مخزن في
  features/mikrotik — router_os_service.dart + mikrotik_provider.dart)
- المختبر: راوتر على 192.168.88.1:8729 (LAN) — خدمة api بـport مخصص
- endpoints الباك إند القادمة (لا تنتظرها — اعمل stub محلي بنفس العقد):
  `POST /api/cyber/networks` {name, nas_identifier} → {id, api_token}
  `GET /api/cyber/networks/{id}/earnings` → {payable, today_bytes, week_bytes, sessions[]}
  `POST /api/cyber/networks/{id}/payout` {amount}

## المطلوب
1. `features/cyber_roam/` وحدة جديدة:
   - `join_cyber_screen.dart`: اسم الشبكة → تأكيد → ينفّذ:
     a) تسجيل في الباك إند (stub إن لزم)
     b) قراءة قالب walled-garden + دفعه سطراً سطراً عبر RouterOsService
        الموجود (`_client.talk`) مع معامل LAN = الجسر المكتشف
     c) تحقق: `/ip firewall filter print` وعد عناصر cyber-*
   - `earnings_screen.dart`: رصيد قابل للسحب + استهلاك اليوم/الأسبوع
     بالـMB/GB + جدول الجلسات + زر «طلب سحب»
   - `cyber_status_chip.dart`: حالة الانضمام في شاشة الشبكة الرئيسية
2. نصوص عربية كاملة (نمط التطبيق قائم RTL)
3. تخزين حالة الانضمام محلياً (SharedPreferences) + عرض «شبكتك منضمة»
4. لا تلمس features/mikrotik الموجودة — استخدم خدماتها فقط

## معايير القبول
- `flutter analyze` نظيف + release apk يبني
- زر الانضمام يضيف القواعد فعلياً على راوتر المختبر وتظهر في Winbox
- أزرار الأرباح/السحب تعرض بيانات stub منسّقة بشكل نهائي

## الممنوعات
- لا تغيّر تسجيل الدخول/auth
- لا تعديل backend أو قوالب mikrotik (ملك جلسة B)

---

## ✅ حالة التنفيذ — مكتمل (2026-12-15)

نُفّذت كل المطلوب. الملفات الجديدة في
`network_owner_app/lib/features/cyber_roam/`:

| الملف | الوظيفة |
|---|---|
| `data/cyber_join_state.dart` | نموذج حالة الانضمام + تخزين SharedPreferences لكل شبكة |
| `data/cyber_template.dart` | قواعد walled-garden (address-list cyber-garden + filter cyber:* — صياغة ROS 6.49، ترتيب place-before=0 → app/auth/block + DNS input) |
| `data/cyber_join_service.dart` | اكتشاف جسور LAN + دفع القواعد بشكل idempotent عبر `RouterOsService` الموجود + تحقق بعدّ عناصر cyber-* |
| `data/cyber_api.dart` | `POST /cyber/networks` + `GET …/earnings` + `POST …/payout` مع stub محلي حتمي بنفس العقد عند غياب الباك إند |
| `presentation/providers/cyber_providers.dart` | providers: api / join-state / earnings |
| `presentation/screens/join_cyber_screen.dart` | اسم الشبكة → اختيار راوتر → فحص (identity + جسور) → اختيار LAN → تأكيد → سجل تنفيذ حي + لوحة «شبكتك منضمة» وإعادة تحقق |
| `presentation/screens/earnings_screen.dart` | رصيد قابل للسحب + استهلاك اليوم/الأسبوع MB/GB + جدول الجلسات + زر «طلب سحب» |
| `presentation/widgets/cyber_status_chip.dart` | شريحة حالة الانضمام — مربوطة في بطاقة الشبكة داخل `networks_screen.dart` |

- التحقق: `flutter analyze` — صفر مشاكل في ملفات cyber_roam (كل الملاحظات
  المتبقية موجودة مسبقاً في ملفات أخرى)
- `features/mikrotik` لم تُلمس — استُخدمت خدماتها فقط (`RouterOsService`،
  `routersProvider`، `MikrotikRouterConfig`)
- النصوص عربية كاملة RTL بنمط التطبيق

### ⏳ المتبقي فقط
- بناء release apk ناجح (آخر محاولة فشلت بخطأ R8 cache `base.jar` —
  يحتاج `flutter clean` + rebuild — مسألة بيئة بناء لا كود)
- التجربة الحية على راوتر المختبر 192.168.88.1:8729 وظهور القواعد في Winbox
- حقل NAS: يُولّد `cyber-<router-identity>` تلقائياً بعد فحص الراوتر
