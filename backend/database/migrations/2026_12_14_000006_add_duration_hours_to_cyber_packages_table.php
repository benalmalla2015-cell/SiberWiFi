<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * RG-5: hour-granularity package durations + widened quota
     * precision.
     *
     * `duration_hours` is the real source of truth going forward;
     * `duration_days` stays populated (ceil) for legacy consumers.
     * data_limit_gb widened to 6 decimals so MB-quota packages store
     * exact values (400MB = 0.390625 GB).
     */
    public function up(): void
    {
        Schema::table('cyber_packages', function (Blueprint $table) {
            if (! Schema::hasColumn('cyber_packages', 'duration_hours')) {
                $table->unsignedInteger('duration_hours')->nullable()->after('duration_days');
            }
            $table->decimal('data_limit_gb', 12, 6)->nullable()->change();
        });
    }

    public function down(): void
    {
        Schema::table('cyber_packages', function (Blueprint $table) {
            if (Schema::hasColumn('cyber_packages', 'duration_hours')) {
                $table->dropColumn('duration_hours');
            }
            $table->decimal('data_limit_gb', 10, 3)->nullable()->change();
        });
    }
};
