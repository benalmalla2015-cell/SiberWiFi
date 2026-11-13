<?php

namespace App\Providers;

use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\ServiceProvider;

/**
 * AI features module — assistant (text/voice) + receipt OCR.
 *
 * Loads the isolated routes/ai.php under /api — additive only,
 * no shared route file is ever touched (ai_features_plan/PLAN.md §0).
 */
class AiServiceProvider extends ServiceProvider
{
    public function register(): void
    {
        $this->mergeConfigFrom(config_path('ai.php'), 'ai');
    }

    public function boot(): void
    {
        RateLimiter::for('ai', function ($request) {
            return Limit::perMinute(20)->by($request->user()?->id ?: $request->ip());
        });

        Route::middleware('api')
            ->prefix('api')
            ->group(base_path('routes/ai.php'));
    }
}
