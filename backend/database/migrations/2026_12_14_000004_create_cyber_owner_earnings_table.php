<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * CyberNet roaming — owner earnings ledger (RG-0/RG-6). One row
     * per attributed usage session: `amount` is the owner's net share
     * after the platform commission snapshot; `payout_request_id`
     * links settled rows to the payout that paid them out.
     */
    public function up(): void
    {
        if (Schema::hasTable('cyber_owner_earnings')) {
            return;
        }

        Schema::create('cyber_owner_earnings', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('network_id')->index();
            $table->unsignedBigInteger('usage_session_id')->nullable()->index();
            $table->unsignedBigInteger('payout_request_id')->nullable()->index();
            $table->unsignedBigInteger('bytes')->default(0);
            $table->decimal('amount', 14, 2);
            $table->char('currency', 3)->default('YER');
            $table->enum('status', ['pending', 'payable', 'paid'])->default('pending');
            $table->timestamps();

            $table->index(['network_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('cyber_owner_earnings');
    }
};
