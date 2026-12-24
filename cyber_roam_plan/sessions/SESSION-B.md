# جلسة B — قوالب MikroTik walled-garden + الانضمام (RG-1 تكملة + جزء RG-4 سيرفر)

## المهمة
أنتج قالب `walled-garden.rsc` النهائي + سكربت حقن، لمنصة CyberNet Roaming.
السياق: `testapp/cyber_roam_plan/PLAN.md`. القالب يُلصق/يُحقن على ميكروتك
صاحب شبكة **دون لمس أي إعداد قائم** (هوتسبوته/كروته تبقى تعمل).

## بيئة المختبر المثبتة لايف (لا تخمّن — هذه وقائع)
- hEX RouterOS **6.49.23** — API على 8729 (سيرفس api مفعل custom port)
- `bridge-lab` 192.168.88.0/24 = LAN العملاء (KT broadcaster على ether2)
- WAN = ether1 (ICS 192.168.137.x, static 137.250, route gw 137.1)
- القواعد المثبتة والناجحة اليوم:
  ```
  /ip firewall address-list add list=cyber-garden address=staging.saiberwifi.net
  /ip firewall filter add chain=forward src-address=<client> dst-address-list=!cyber-garden action=drop place-before=0 comment=cyber-gate
  ```
  النسخة العامة للنشر: بوابة لكل عميل — قائمة `cyber-auth` للمصرّح لهم:
  ```
  /ip firewall filter add chain=forward in-interface=<LAN> dst-address-list=cyber-garden action=accept place-before=0 comment=cyber:app
  /ip firewall filter add chain=forward in-interface=<LAN> src-address-list=cyber-auth action=accept place-before=0 comment=cyber:auth
  /ip firewall filter add chain=forward in-interface=<LAN> action=drop place-before=0 comment=cyber:block
  /ip firewall filter add chain=input in-interface=<LAN> protocol=udp dst-port=53 action=accept place-before=0 comment=cyber:dns
  ```
  ملاحظة: DNS يمر عبر الراوتر نفسه (input) — خادم DNS للراوتر مضبوط 8.8.8.8.

## المطلوب
1. `testapp/cyber_roam_plan/mikrotik/walled-garden.tmpl.rsc` — قالب بمعاملات:
   `{{LAN_IFACE}}` (الجسر/القائمة), `{{API_HOST}}` (hostname يُحلل دورياً),
   `{{API_HOST2}}` احتياطي, تعليقات `cyber:*` لكل عنصر لسهولة الحذف الكلي
   (إلغاء الانضمام = حذف كل comment=cyber*)
2. `unjoin.rsc` — يحذف كل عناصر cyber-* بأمان
3. `testapp/cyber_roam_plan/mikrotik/push-template.py` — سكربت paramiko/ROS API
   يدفع القالب إلى راوتر عبر API (8729) بـlibrouteros أو socket خام:
   يقرأ `--host --port --user --pass --lan bridge-lan`
4. `JOIN-FLOW.md` — تسلسل زر «انضم لسايبرنت»: إدخالات التطبيق → API → تحقق نجاح
   (`/ip firewall filter print count-only where comment~"cyber"`)
5. cyber-guard بسيط: `/system scheduler` لمراقبة `/export` و`/user` — اختياري

## معايير القبول
- القالب يعمل على ROS 6.49 (صياغة متوافقة، بدون ميزات v7)
- آمن للتكرار (idempotent): تشغيله مرتين لا يكرر القواعد
- إزالة كاملة عبر unjoin.rsc بدون أثر

## الممنوعات
- لا تعدّل ملفات `cyber-radius/` القديمة (أرشيف EAP)
- لا إعدادات هوتسبوت hotspot server — مسارنا فايروول فقط في v0/v1
