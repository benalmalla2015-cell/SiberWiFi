<?php

namespace App\Services\Ai;

use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Prompt-injection screening via Groq's free llama-prompt-guard model.
 * Fail-open by design: a guard outage must never block a legitimate
 * user — it only *flags* suspicious input.
 */
class PromptGuard
{
    public function __construct(private readonly AiKeyProvider $keys) {}

    public function isSafe(string $message): bool
    {
        $key = $this->keys->groqKeys()[0] ?? null;
        if (!$key) {
            return true;
        }

        try {
            $res = Http::timeout(8)
                ->withToken($key)
                ->post(config('ai.groq.base_url') . '/chat/completions', [
                    'model'       => config('ai.guard_model'),
                    'messages'    => [['role' => 'user', 'content' => $message]],
                    'max_tokens'  => 4,
                    'temperature' => 0,
                ]);

            if (!$res->ok()) {
                return true;
            }

            $label = strtolower((string) data_get($res->json(), 'choices.0.message.content', ''));
            return !str_contains($label, 'malicious');
        } catch (\Throwable $e) {
            Log::info('ai.guard failed-open', ['err' => $e->getMessage()]);
            return true;
        }
    }
}
