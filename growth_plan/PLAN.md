# خطة النمو — Saiber WiFi (مرجع تنفيذي)

> **الحالة**: معتمدة ومُنفَّذة جزئياً. وثيقة مرجعية — الإعدادات كلها
> حيّة من لوحة Filament (`app_settings`) ولا تحتاج تحديث تطبيق لتعديلها.

## المبدأ

صاحب الشبكة هو جيشنا التسويقي: يبيع كروته عبر تطبيق العميل ليكسب ميزات
مجانية — نشجّعه ولا نجبره. لا عمولات في هذه المرحلة.

## ما هو مجاني للأبد (لا يُلمس)

| المنتج | مجاني دائماً |
|---|---|
| **MikroTik** | `connection` · `monitoring` · `hotspot_users` · `voucher_cards` — الربط + إنشاء الكروت + **رفعها للبيع رقمياً** |
| **المحاسبة** | `module` · `dashboard` · `billing` + العمليات اليومية: `sales` · `collections` · `debts` · `expenses` · `balances` · `categories` · `inventory` · `cash_boxes` · `settings` |

## ما هو مدفوع

- **MikroTik**: `card_templates` (طباعة/PDF) · `hotspot_pages` · `pppoe` · `user_manager` · `profiles` · `queues` · `firewall` · `nat` · `network_tools` · `diagnostics` · `system_admin` · `backup` · `telegram` · `remote_access`
- **المحاسبة**: `pos_points` · `pos_orders` · `agents` · `reports` · `pos_analysis` · `journal` · `audit_log` · `sync_center` · `backup` · `distributor` · `pos_app` · `purchases` · `returns` · `damaged` · `discount_tiers` · `network_devices`

## حلقة النمو (Growth Loop)

```
المالك يربط راوتره → ينشئ كروت (مجاني) → يرفعها للبيع (مجاني)
   → العميل يشتري من تطبيقه → عدّاد المبيعات يرتفع
   → عتبات تفتح ميزات مدفوعة مجاناً وبشكل دائم
   → المالك يسوّق للتطبيق عند البقالات بنفسه
```

### الإعدادات الحية

| المفتاح | القيمة | الوظيفة |
|---|---|---|
| `mikrotik.trial_days` | `15` | تجربة كاملة كل الميزات |
| `acc.trial_days` | `30` | تجربة المحاسبة |
| `mikrotik.free_upload_limit` | `1000` | سقف رفع الكروت/فئة للمجاني (مفعَّل تحت enforce فقط) |
| `mikrotik.sales_milestones` | `{10: [hotspot_pages], 50: [card_templates], 200: [profiles, queues]}` | عتبات الفتح الدائم |
| `mikrotik.enforce` | `0` | **يبقى 0 حتى لحظة الإطلاق** ثم يُقلب 1 من اللوحة |
| `acc.enforce` | `0` | نفس الشيء |

### آلية التنفيذ (مُنفَّذة)

- `GET /network-owner/mikrotik/entitlements` يرجع `growth`: عدد الكروت المباعة + العتبات مع `reached` — والميزات المكتسبة تُدمج دائمة في `features` حتى للحساب المجاني
- `POST /network-owner/cards/upload` يفرض `free_upload_limit` لكل فئة على الحسابات المجانية المنتهية (مع رسالة تحفيزية لا قمعية)
- شاشة اشتراك التطبيق تعرض بطاقة «اكسب ميزات مجانية بالبيع» — تقدّم + شريط + الميزات المكسبوة
- العميل: `MikrotikMilestone` في `subscription_service.dart` + `_GrowthCard` في `subscription_screen.dart`

## الترحيل غير القسري للـ 250 مستخدماً الحاليين

1. أعلن فترة سماح: «ميزاتك الحالية تكمل مجاناً حتى تاريخ X»
2. فعّل `enforce` **بعد** التحديث وليس معه — امنح الجميع تجربة 15 يوم أولاً
3. نصيحة البيع بصيغة المكسب لا الحرمان: «ارفع كروتك — كل بيع يفتح لك ميزة»
4. عدّادات العتبات محسوبة من `cards.status='sold'` الفعلية — مبيعاتهم القديمة تُحتسب فوراً (قد يجد بعضهم ميزات مفتوحة من أول يوم = مفاجأة سارة)

## إجراء الإطلاق (Pre-flight)

- [ ] `php artisan migrate` على الإنتاج (يطبق `2026_11_13_000001_seed_growth_settings`)
- [ ] راجع الباقات النشطة `mikrotik_plans` + `acc_plans` من Filament
- [ ] اقلب `mikrotik.enforce` ثم `acc.enforce` بعد التحقق — كل قلبة فورية بلا بناء
- [ ] `maintenance_modes` جاهزة كزر طوارئ لكل تطبيق
- [ ] عدّل `sales_milestones`/`free_upload_limit` حسب واقع أول أسبوعين

## ممنوعات متعمدة

- لا عمولات موزعة في هذه المرحلة
- لا قفل فجائي — التحفيز دائماً بصيغة «اكسب» لا «ادفع أو تخسر»
- لا دمج لكود GPL/AGPL من المشاريع المرجعية
