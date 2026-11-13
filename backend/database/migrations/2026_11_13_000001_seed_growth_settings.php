<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    /**
     * Growth-loop + free/paid split knobs — all admin-editable from the
     * existing AppSetting Filament resource, no new UI needed.
     *
     * mikrotik.free_features gains voucher_cards: connecting a router,
     * monitoring and creating/listing cards for sale stay free forever
     * so owners adopt the digital-sales loop instead of PDF/printing
     * (card_templates stays paid).
     *
     * mikrotik.sales_milestones: sold-card thresholds that permanently
     * unlock features even on the free tier — the owner who sells via
     * the customer app keeps earning, never feels forced.
     *
     * mikrotik.free_upload_limit: per-category cap for expired/free
     * accounts while enforcement is on; running subs upload freely.
     *
     * acc.free_features gains the core daily-ops keys (sales, debts,
     * collections, expenses, inventory, categories, balances,
     * cash_boxes, settings) — basics stay free forever; POS points,
     * agents, reports, audit, backup & distribution stay premium.
     */
    public function up(): void
    {
        $settings = [
            [
                'key' => 'mikrotik.trial_days',
                'value' => '15',
                'type' => 'integer',
                'description' => 'مدة التجربة المجانية لتطبيق إدارة المايكروتك (بالأيام)',
                'is_public' => false,
            ],
            [
                'key' => 'mikrotik.free_features',
                'value' => json_encode([
                    'mikrotik.connection',
                    'mikrotik.monitoring',
                    'mikrotik.hotspot_users',
                    'mikrotik.voucher_cards',
                ]),
                'type' => 'json',
                'description' => 'الميزات المجانية لتطبيق المايكروتك بعد انتهاء التجربة',
                'is_public' => false,
            ],
            [
                'key' => 'mikrotik.free_upload_limit',
                'value' => '1000',
                'type' => 'integer',
                'description' => 'الحد الأقصى لرفع الكروت لكل فئة للحسابات المجانية (0 = بلا حد)',
                'is_public' => false,
            ],
            [
                'key' => 'mikrotik.sales_milestones',
                'value' => json_encode([
                    '10' => ['mikrotik.hotspot_pages'],
                    '50' => ['mikrotik.card_templates'],
                    '200' => ['mikrotik.profiles', 'mikrotik.queues'],
                ]),
                'type' => 'json',
                'description' => 'عتبات مبيعات الكروت التي تفتح ميزات مجانية دائمة (عدد مباع => ميزات)',
                'is_public' => false,
            ],
            [
                'key' => 'acc.free_features',
                'value' => json_encode([
                    'acc.module',
                    'acc.dashboard',
                    'acc.billing',
                    'acc.sales',
                    'acc.collections',
                    'acc.debts',
                    'acc.expenses',
                    'acc.balances',
                    'acc.categories',
                    'acc.inventory',
                    'acc.cash_boxes',
                    'acc.settings',
                ]),
                'type' => 'json',
                'description' => 'الميزات المجانية لقسم المحاسبة بعد انتهاء التجربة',
                'is_public' => false,
            ],
        ];

        foreach ($settings as $s) {
            DB::table('app_settings')->updateOrInsert(
                ['key' => $s['key']],
                $s + ['created_at' => now(), 'updated_at' => now()]
            );
        }
    }

    public function down(): void
    {
        DB::table('app_settings')->updateOrInsert(
            ['key' => 'mikrotik.free_features'],
            [
                'value' => json_encode([
                    'mikrotik.connection',
                    'mikrotik.monitoring',
                    'mikrotik.hotspot_users',
                ]),
                'type' => 'json',
                'description' => 'الميزات المجانية لتطبيق المايكروتك بعد انتهاء التجربة',
                'is_public' => false,
                'updated_at' => now(),
            ]
        );
        DB::table('app_settings')->updateOrInsert(
            ['key' => 'acc.free_features'],
            [
                'value' => json_encode(['acc.module', 'acc.dashboard', 'acc.billing']),
                'type' => 'json',
                'description' => 'الميزات المجانية لقسم المحاسبة بعد انتهاء التجربة',
                'is_public' => false,
                'updated_at' => now(),
            ]
        );
        DB::table('app_settings')->updateOrInsert(
            ['key' => 'mikrotik.trial_days'],
            [
                'value' => '14',
                'type' => 'integer',
                'description' => 'مدة التجربة المجانية لتطبيق إدارة المايكروتك (بالأيام)',
                'is_public' => false,
                'updated_at' => now(),
            ]
        );
        DB::table('app_settings')->whereIn('key', [
            'mikrotik.free_upload_limit',
            'mikrotik.sales_milestones',
        ])->delete();
    }
};
