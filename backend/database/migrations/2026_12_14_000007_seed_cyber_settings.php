<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    /**
     * RG-5: CyberNet roaming platform knobs — editable from the new
     * إعدادات سايبرنت Filament page.
     *
     * cyber.commission_pct       — platform cut of consumption value.
     * cyber.agent_commission_pct — grocery-agent cut of each top-up.
     * cyber.api_hosts            — walled-garden whitelist (hosts the
     *                              MikroTik lets through pre-login).
     */
    public function up(): void
    {
        $settings = [
            [
                'key' => 'cyber.commission_pct',
                'value' => '10',
                'type' => 'decimal',
                'description' => 'عمولة المنصة من قيمة الاستهلاك (%)',
                'is_public' => false,
            ],
            [
                'key' => 'cyber.agent_commission_pct',
                'value' => '10',
                'type' => 'decimal',
                'description' => 'عمولة البقالة من كل عملية شحن (%)',
                'is_public' => false,
            ],
            [
                'key' => 'cyber.api_hosts',
                'value' => json_encode(['api.saiberwifi.net']),
                'type' => 'json',
                'description' => 'القائمة البيضاء للحديقة المسورة — مضيفون مسموحون قبل تسجيل الدخول',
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
        DB::table('app_settings')->whereIn('key', [
            'cyber.commission_pct',
            'cyber.agent_commission_pct',
            'cyber.api_hosts',
        ])->delete();
    }
};
