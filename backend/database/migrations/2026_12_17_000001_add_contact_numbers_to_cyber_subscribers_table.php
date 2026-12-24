<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Contact numbers for the digital-SIM holder: whatsapp_no is unique
     * across subscribers (future recovery/verification channel — a new
     * device re-binds after a code sent here), phone_no is the voice/SMS
     * contact kept for the same purpose.
     */
    public function up(): void
    {
        Schema::table('cyber_subscribers', function (Blueprint $table) {
            $table->string('whatsapp_no', 20)->nullable()->unique()->after('full_name');
            $table->string('phone_no', 20)->nullable()->after('whatsapp_no');
        });
    }

    public function down(): void
    {
        Schema::table('cyber_subscribers', function (Blueprint $table) {
            $table->dropUnique(['whatsapp_no']);
            $table->dropColumn(['whatsapp_no', 'phone_no']);
        });
    }
};
