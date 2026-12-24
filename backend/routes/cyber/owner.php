<?php

use App\Http\Controllers\Api\Cyber\OwnerCyberController;
use Illuminate\Support\Facades\Route;

/*
|--------------------------------------------------------------------------
| CyberNet owner console — sanctum-gated (RG-6 owner screens)
|--------------------------------------------------------------------------
| POST /api/cyber/networks                 join/register router
| GET  /api/cyber/networks/{id}/earnings   balance + usage breakdown
| POST /api/cyber/networks/{id}/payout     payout request
*/

if (config('cyber.enabled', true)) {
    Route::middleware('auth:sanctum')->group(function (): void {
        Route::post('networks', [OwnerCyberController::class, 'register'])
            ->name('owner.networks.register');
        Route::get('networks/{id}/earnings', [OwnerCyberController::class, 'earnings'])
            ->name('owner.networks.earnings');
        Route::post('networks/{id}/payout', [OwnerCyberController::class, 'payout'])
            ->name('owner.networks.payout');
    });
}
