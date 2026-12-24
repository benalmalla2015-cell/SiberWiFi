<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * CyberNet roaming — per-device usage sessions (RG-0). RADIUS
     * accounting (start/interim/stop) lands here; `nas_id` mirrors the
     * NAS-Identifier the router sent so rows remain attributable even
     * if the network record is renamed.
     */
    public function up(): void
    {
        if (Schema::hasTable('cyber_usage_sessions')) {
            return;
        }

        Schema::create('cyber_usage_sessions', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('subscriber_id')->index();
            $table->unsignedBigInteger('network_id')->nullable()->index();
            $table->string('nas_id')->nullable()->index();
            $table->string('client_ip', 45)->nullable();
            $table->string('client_mac', 32)->nullable();
            $table->unsignedBigInteger('bytes_in')->default(0);
            $table->unsignedBigInteger('bytes_out')->default(0);
            $table->timestamp('started_at')->nullable();
            $table->timestamp('ended_at')->nullable();
            $table->timestamp('last_interim_at')->nullable();
            $table->timestamps();

            $table->index(['network_id', 'started_at']);
            $table->index(['subscriber_id', 'started_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('cyber_usage_sessions');
    }
};
