<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * CyberNet roaming — joined networks (RG-0). One row per hotspot
     * network that pushed the walled-garden/RADIUS join script.
     *
     * radius_secret_hash + api_password_enc hold Crypt-encrypted
     * payloads (never plaintext, never rendered in admin HTML — the
     * Filament resource shows them masked and only replaces them when
     * a new value is typed).
     *
     * Guarded by hasTable so it stays a no-op if session A already
     * created the table on staging.
     */
    public function up(): void
    {
        if (Schema::hasTable('cyber_networks')) {
            return;
        }

        Schema::create('cyber_networks', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('owner_user_id')->index();
            $table->string('name');
            $table->string('nas_identifier')->unique();
            $table->text('radius_secret_hash')->nullable();
            $table->string('api_host')->nullable();
            $table->unsignedSmallInteger('api_port')->default(8728);
            $table->string('api_user')->nullable();
            $table->text('api_password_enc')->nullable();
            $table->string('router_identity')->nullable();
            $table->enum('status', ['pending', 'active', 'suspended'])->default('pending');
            $table->decimal('commission_pct', 5, 2)->default(10);
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('cyber_networks');
    }
};
