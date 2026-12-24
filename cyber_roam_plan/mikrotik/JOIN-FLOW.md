# JOIN-FLOW — تسلسل زر «انضم لسايبرنت»

المسار المعتمد في `PLAN.md` الطبقة A: زر واحد في تطبيق المالك يدفع القالب عبر
RouterOS API **دون لمس أي إعداد قائم** (هوتسبوته/كروته تبقى تعمل — نحن طبقة
فايروول إضافية فقط، لا `ip hotspot`).

## 1. المدخلات (شاشة التطبيق)

| حقل | مثال المختبر | ملاحظة |
|---|---|---|
| IP/اسم الراوتر | `192.168.137.250` | عنوان WAN أو LAN حسب الوصول |
| منفذ API | `8729` | سيرفس `api` بمنفذ مخصص — يُكتشف عبر `/ip service print` |
| مستخدم/كلمة سر | `admin` / **** | حساب بصلاحية write على الراوتر |
| واجهة LAN العملاء | `bridge-lab` | الجسر/الواجهة التي عليها الزبائن؛ `list:NAME` لقائمة واجهات |
| نطاق الـAPI | `staging.saiberwifi.net` | `{{API_HOST}}` — يُحلل دورياً في address-list |
| نطاق احتياطي | اختياري | `{{API_HOST2}}` — يُحذف سطره إن كان فارغاً |

## 2. خطوات الحقن (ما يفعله الزر تقنياً)

```
1. اتصال API (socket خام — push-template.py، أو librouteros)
2. sweep موضعي: يحذف عناصر cyber-join سابقة فقط
   (يُبقي list=cyber-auth — منح الزبائن الجارية لا تُمس)
3. إرسال سطور القالب المُرسَمة سطراً-سطراً:
   - address-list cyber-garden: {{API_HOST}} + {{API_HOST2}}
   - forward: cyber:block → cyber:auth → cyber:app   (place-before=0 بترتيب معكوس)
   - input:   cyber:dhcp + cyber:dns-tcp + cyber:dns
   - scheduler cyber-guard (مراقبة فقط، اختياري --no-guard)
4. التحقق (أسفل) → عند النجاح: تسجيل الشبكة في cyber_networks
   (nas_identifier + router_identity من /system identity print)
```

تشغيل يدوي مكافئ:

```
python push-template.py --host 192.168.137.250 --port 8729 \
    --user admin --pass **** --lan bridge-lab \
    --api-host staging.saiberwifi.net
```

## 3. التحقق من النجاح (معيار القبول)

```
/ip firewall filter print count-only where comment~"cyber"     → 6
/ip firewall address-list print where list="cyber-garden"      → 1..2
/system scheduler print where name~"cyber"                     → cyber-guard
```

السكربت يطبع نفس الأرقام تلقائياً ويعيد `JOIN OK` / خروج 0.

## 4. منح الوصول للزبون (عند شراء/تفعيل باقة) — API لاحق

```
# منح:  timeout = مدة الباقة → عودة تلقائية للحديقة المسورة عند الانتهاء
/ip firewall address-list add list=cyber-auth address=<IP-الزبون> \
    comment="cyber:client:<SIM>" timeout=1d

# سحب فوري:
/ip firewall address-list remove [find list="cyber-auth" address=<IP-الزبون>]
```

القاعدة: المنح/السحب يتم **فقط** عبر `list=cyber-auth` + تعليق `cyber:client:*` —
لا قواعد filter جديدة عند التشغيل.

## 5. إلغاء الانضمام (rollback كامل)

```
python push-template.py --host ... --user ... --pass ... --unjoin
# أو لصق unjoin.rsc في New Terminal /  /import unjoin.rsc
```

يحذف: scheduler+script باسم `cyber-*`، كل filter/nat/mangle/raw بتعليق
`cyber*`، كل entries في `cyber-garden` و`cyber-auth`، ومتغيرات الحارس —
بدون أي أثر.

## 6. ملاحظات تشغيلية

- **DNS**: الزبائن يحلّون عبر الراوتر نفسه (input مقبول)؛ يتطلب
  `/ip dns set allow-remote-requests=yes` إن كان معطلاً — علم `--ensure-dns`
  (تغيير عام، يُفعَّل بموافقة المالك فقط). DNS خارجي محظور أصلاً بـ
  `cyber:block` → لا التفاف على الحديقة.
- **FQDN في address-list**: RouterOS يعيد حل الاسم حسب TTL الـDNS — تغيير IP
  الاستضافة لا يكسر الحديقة.
- **idempotent**: إعادة الضغط على «انضم» تعيد تنظيف عناصرنا ثم تضيف من جديد؛
  لا تكرار قواعد ولا فقدان منح `cyber-auth` الجارية.
- **api-ssl**: إن كان السيرفس `api-ssl` بدل `api` مرّر `--ssl`.
- **SSH بديل**: `--via ssh` (يتطلب paramiko) عند تعذر منفذ الـAPI.
