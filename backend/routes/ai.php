<?php

use App\Http\Controllers\Api\Ai\AssistantController;
use App\Http\Controllers\Api\Ai\OcrController;
use Illuminate\Support\Facades\Route;

/*
|--------------------------------------------------------------------------
| AI features routes — /api/ai/*  (isolated file, additive only)
|--------------------------------------------------------------------------
| Every endpoint requires a Sanctum token + the 'active' account gate.
| Feature flags (ai.*.enabled in app_settings) are checked inside the
| controllers so a flag flip disables a feature without any deploy.
*/

Route::prefix('ai')->name('ai.')->middleware(['auth:sanctum', 'active', 'throttle:ai'])->group(function () {
    Route::get('/health',   [AssistantController::class, 'health'])->name('health');
    Route::get('/persona',  [AssistantController::class, 'persona'])->name('persona');
    Route::post('/chat',    [AssistantController::class, 'chat'])->name('chat');
    Route::post('/voice',   [AssistantController::class, 'voice'])->name('voice');
    Route::post('/ocr',     [OcrController::class, 'receipt'])->name('ocr');
});
