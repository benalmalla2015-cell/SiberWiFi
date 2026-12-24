<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * RG-0: record which joined network a subscription was consumed
     * on (null = platform-wide / legacy rows). Purely additive.
     */
    public function up(): void
    {
        if (! Schema::hasTable('cyber_subscriptions')
            || Schema::hasColumn('cyber_subscriptions', 'network_id')) {
            return;
        }

        Schema::table('cyber_subscriptions', function (Blueprint $table) {
            $table->unsignedBigInteger('network_id')->nullable()->index()->after('package_id');
        });
    }

    public function down(): void
    {
        if (Schema::hasColumn('cyber_subscriptions', 'network_id')) {
            Schema::table('cyber_subscriptions', function (Blueprint $table) {
                $table->dropColumn('network_id');
            });
        }
    }
};
