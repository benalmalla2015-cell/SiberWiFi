<?php

use App\Http\Controllers\Api\Cyber\RoamSessionController;
use Illuminate\Support\Facades\Route;

/*
|--------------------------------------------------------------------------
| CyberNet Roam — session gate (CYB-RG2 fragment)
|--------------------------------------------------------------------------
| Loaded by routes/api_cyber.php under /api/cyber (name prefix cyber.).
|
| POST /api/cyber/session/connect    — grant device internet (has package)
| POST /api/cyber/session/heartbeat  — refresh grant TTL while app alive
| POST /api/cyber/session/disconnect — revoke immediately
|
| Device-bound like every CYB fragment: sim_no + device_id resolve via
| cyber_identities. Called from inside the owner's walled garden —
| must stay reachable, so keep it public (no sanctum) and fast.
*/

if (config('cyber.enabled', true)) {
    Route::post('session/connect',    [RoamSessionController::class, 'connect'])->name('roam.connect');
    Route::post('session/heartbeat',  [RoamSessionController::class, 'heartbeat'])->name('roam.heartbeat');
    Route::post('session/disconnect', [RoamSessionController::class, 'disconnect'])->name('roam.disconnect');
    Route::post('session/speed',      [RoamSessionController::class, 'speed'])->name('roam.speed');
    Route::get('roam/pending',        [RoamSessionController::class, 'pending'])->name('roam.pending');
    Route::post('roam/ack',           [RoamSessionController::class, 'ack'])->name('roam.ack');
    Route::post('roam/usage',         [RoamSessionController::class, 'usage'])->name('roam.usage');
}
