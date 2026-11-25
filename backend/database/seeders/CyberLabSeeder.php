<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;

/**
 * Lab/pilot seed for the CyberNet module — mirrors the local
 * cyber_local.sqlite fixture so staging demos exercise the same
 * subscriber/device/packages set. Idempotent (updateOrInsert keyed
 * on sim_no / package name / identity row).
 */
class CyberLabSeeder extends Seeder
{
    public function run(): void
    {
        $now = now();

        DB::table('cyber_subscribers')->updateOrInsert(
            ['sim_no' => '741582498'],
            [
                'full_name' => 'محمد أحمد علي الحميري',
                'directorate_id' => 16,
                'sub_directorate_id' => 114,
                'status' => 'pending',
                'updated_at' => $now,
                'created_at' => $now,
                'deleted_at' => null,
            ]
        );
        $subId = DB::table('cyber_subscribers')->where('sim_no', '741582498')->value('id');

        DB::table('cyber_wallets')->updateOrInsert(
            ['subscriber_id' => $subId],
            ['balance' => 3500, 'currency' => 'YER', 'updated_at' => $now, 'created_at' => $now]
        );

        DB::table('cyber_identities')->updateOrInsert(
            ['subscriber_id' => $subId],
            [
                'device_id' => 'and-becb7e7902029a2f',
                'certificate_serial' => null,
                'status' => 'active',
                'updated_at' => $now,
                'created_at' => $now,
            ]
        );

        $packages = [
            ['name' => 'daily',   'name_ar' => 'باقة اليوم',     'duration_days' => 1,  'data_limit_gb' => 0.002, 'price' => 200,  'sort_order' => 1],
            ['name' => 'weekly',  'name_ar' => 'باقة الأسبوع',   'duration_days' => 7,  'data_limit_gb' => 7,     'price' => 800,  'sort_order' => 2],
            ['name' => 'monthly', 'name_ar' => 'باقة الشهر',     'duration_days' => 30, 'data_limit_gb' => 30,    'price' => 1500, 'sort_order' => 3],
        ];
        foreach ($packages as $p) {
            DB::table('cyber_packages')->updateOrInsert(
                ['name' => $p['name']],
                $p + ['rate_limit' => null, 'is_active' => 1, 'updated_at' => $now, 'created_at' => $now]
            );
        }
        $monthlyId = DB::table('cyber_packages')->where('name', 'monthly')->value('id');

        DB::table('cyber_subscriptions')->updateOrInsert(
            ['idempotency_key' => 'lab-seed-monthly'],
            [
                'subscriber_id' => $subId,
                'package_id' => $monthlyId,
                'starts_at' => $now,
                'ends_at' => $now->copy()->addDays(30),
                'data_limit_bytes' => 32212254720,
                'consumed_bytes' => 0,
                'status' => 'active',
                'radius_reply' => json_encode([
                    'Mikrotik-Rate-Limit' => '10M/10M',
                    'Session-Timeout' => 2592000,
                    'Mikrotik-Total-Limit' => 32212254720,
                ]),
                'ended_at' => null,
                'auto_renew' => 0,
                'created_at' => $now,
                'updated_at' => $now,
            ]
        );
    }
}
