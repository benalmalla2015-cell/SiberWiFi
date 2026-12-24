<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/*
| Pending roam grants — queued device authorizations a network agent
| (router scheduler / edge relay) pulls and applies to the MikroTik
| `cyber-auth` address-list. Pull model: works behind any NAT.
*/
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('cyber_roam_grants', function (Blueprint $t) {
            $t->id();
            $t->string('nas_id', 64)->default('lab');
            $t->string('sim_no', 9)->index();
            $t->string('device_id', 64);
            $t->string('client_ip', 45)->index();
            $t->timestamp('expires_at')->index();
            $t->timestamp('applied_at')->nullable();
            $t->timestamp('revoked_at')->nullable();
            $t->timestamps();
            $t->index(['nas_id', 'revoked_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('cyber_roam_grants');
    }
};
