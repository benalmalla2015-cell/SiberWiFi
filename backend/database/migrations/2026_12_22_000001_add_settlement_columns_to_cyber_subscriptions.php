<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Final money split booked once when a package window ends —
 * settled_owner (owner net after commission), settled_agent (grocery
 * commission share), settled_admin (platform commission + the unused
 * remainder of the package price), settled_at (idempotency stamp).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('cyber_subscriptions', function (Blueprint $table) {
            $table->decimal('settled_owner', 10, 2)->nullable()->after('low_quota_notified_at');
            $table->decimal('settled_agent', 10, 2)->nullable()->after('settled_owner');
            $table->decimal('settled_admin', 10, 2)->nullable()->after('settled_agent');
            $table->timestamp('settled_at')->nullable()->after('settled_admin');
        });
    }

    public function down(): void
    {
        Schema::table('cyber_subscriptions', function (Blueprint $table) {
            $table->dropColumn(['settled_owner', 'settled_agent', 'settled_admin', 'settled_at']);
        });
    }
};
