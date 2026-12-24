<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * CyberNet roaming — owner payout requests (RG-0/RG-6). Manual
     * cash/transfer settlement like the existing billing flow:
     * pending → approved → paid, or rejected with an admin note.
     */
    public function up(): void
    {
        if (Schema::hasTable('cyber_payout_requests')) {
            return;
        }

        Schema::create('cyber_payout_requests', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('network_id')->index();
            $table->decimal('amount', 14, 2);
            $table->enum('status', ['pending', 'approved', 'paid', 'rejected'])
                ->default('pending');
            $table->text('admin_note')->nullable();
            $table->unsignedBigInteger('processed_by')->nullable();
            $table->timestamp('processed_at')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('cyber_payout_requests');
    }
};
