<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/*
 * Subscriber-chosen speed cap (2g/3g/4g/5g chips in the client app)
 * stored on the enrolled device identity — the roam-pull turns it into
 * a per-IP queue on the owner's MikroTik. `low_quota_notified_at`
 * one-shots the «10% remaining» marketing push per subscription.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('cyber_identities', function (Blueprint $t) {
            $t->string('speed_tier', 8)->nullable()->after('fcm_token');
        });
        Schema::table('cyber_subscriptions', function (Blueprint $t) {
            $t->timestamp('low_quota_notified_at')->nullable()->after('ended_at');
        });
    }

    public function down(): void
    {
        Schema::table('cyber_identities', function (Blueprint $t) {
            $t->dropColumn('speed_tier');
        });
        Schema::table('cyber_subscriptions', function (Blueprint $t) {
            $t->dropColumn('low_quota_notified_at');
        });
    }
};
