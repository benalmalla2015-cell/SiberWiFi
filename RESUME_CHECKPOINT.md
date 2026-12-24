# CyberNet — نقطة الاستئناف (آخر تحديث: 2026-12-20)

## البيئة
- Staging: 145.79.58.88:65002 / u170359695 → /home/u170359695/domains/saiberwifi.net/staging-app
- جهاز الاختبار: adb device 7xeixgt44lvccilj (المعرّفات تتغير مع USB)
- لوحة المشرف: https://staging.saiberwifi.net/admin → «سايبرنت» → الباقات/الشبكات/السحب/الإعدادات

## منفَّذ ومُتحقق لايف
- وحدات بيانات م.ب/ج.ب + نسبة % في كل الواجهات (formatBytes في models.dart)
- تفعيل الباقة يخصم ويفعّل مباشرة (تدوير مفتاح عدم التكرار)
- التحكم بالسرعة 2G-5G: POST /api/cyber/session/speed → queue على المايكروتيك عبر pending?format=rsc
- إشعار 10% المتبقي (FCM عبر مشروع siber-net) + POST /api/cyber/roam/usage لتغذية consumed_bytes
- الترقيم الجديد 98XXXXXXX — الأرقام المميزة محجوزة (isPremium في CyberSimService)
- استعادة الحساب: POST /api/cyber/account/restore (اسم+رقم+واتساب) + شاشة restore_screen.dart — مُختبَر لايف من المستخدم
- فحص التحديث عبر package_info_plus (لا نافذة زائفة)
- **وضع عدم الاتصال**: كاش SharedPreferences (cached_status/cached_packages) في SubscriberStore::saveSnapshot — مُختبَر لايف من المستخدم + بانر «بدون اتصال»
- زر «تفعيل الاتصال التلقائي» مخفي (الكود محذوف من home_screen)
- فحص الاسم: رفض مقاطع حرف واحد/أحرف مكررة (_nameLooksReal في register_screen)
- أيقونة التطبيق الجديدة (أزرق كحلي + WiFi أبيض) — assets/icon/icon_master_1024.png → android mipmap-*
- لوحة Filament على staging (CyberPackage/Network/Payout/Settings/Stats)

## AI / التحقق من الوثيقة
- CYBER_ID_VERIFY_STRICT=false على staging → verify() يتخطى الحكم (التسجيل لا يُحجب)
- سلسلة المزوّدين جاهزة في CyberIdVerifier: openrouter→groq→mistral→sambanova→gemini
- مفاتيح .env: AI_OPENROUTER_KEYS_CUSTOMER (3), AI_GROQ_KEYS_CUSTOMER, AI_MISTRAL_KEYS_CUSTOMER, AI_SAMBANOVA_KEYS_CUSTOMER, AI_GEMINI_KEYS_CUSTOMER
- ⚠️ حالة الحسابات عند آخر اختبار: OR مفتاح قديم 401 + الجديدان 503/429 — Groq لا يوجد VLM على المفتاح — Mistral 402 (يحتاج تفعيل Experiment tier) — SambaNova 402 (يحتاج payment method) — **Gemini هو المرشح الأقوى** (gemini-2.5-flash متاح)
- لإعادة التفعيل: CYBER_ID_VERIFY_STRICT=true على .env

## محجوب/معلّق
- scheduler على الراوتر: يحتاج ضغطة زر RESET فيزيائية على hEX (device-mode). بعدها يُدفع cyber-usage.rsc (جاهز في cyber_roam_plan/mikrotik/) + cyber-pull
- تصليب APK (HMAC dart-define flags + TLS pin) — موجود، يحتاج وسيط HMAC بالخادم + أعلام البناء
