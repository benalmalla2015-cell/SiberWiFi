<?php

namespace App\Services\Ai;

use App\Models\AppSetting;
use Illuminate\Support\Facades\Crypt;

/**
 * Resolves third-party AI keys per app channel.
 *
 * Sources, in order:
 *   1. app_settings row (admin-managed; value may be Crypt-encrypted or raw)
 *   2. config/env fallback (comma-separated key lists)
 *
 * Channels map to the two mobile apps: the network-owner app uses the
 * owner's own key pool so quota exhaustion on one app can never starve
 * the other (owner requirement: two independent accounts per provider).
 */
class AiKeyProvider
{
    public function __construct(private readonly string $channel) {}

    public static function forUser($user): self
    {
        return new self($user?->type === 'network_owner' ? 'owner' : 'customer');
    }

    /** @return list<string> */
    public function groqKeys(): array
    {
        return $this->list('ai.groq_keys', config("ai.groq.keys_{$this->channel}", ''));
    }

    /** @return list<string> */
    public function openrouterKeys(): array
    {
        return $this->list('ai.openrouter_keys', config("ai.openrouter.keys_{$this->channel}", ''));
    }

    /** @return list<string> */
    public function mistralKeys(): array
    {
        return $this->list('ai.mistral_keys', config("ai.mistral.keys_{$this->channel}", ''));
    }

    /** @return list<string> */
    public function sambanovaKeys(): array
    {
        return $this->list('ai.sambanova_keys', config("ai.sambanova.keys_{$this->channel}", ''));
    }

    /** @return list<string> */
    public function geminiKeys(): array
    {
        return $this->list('ai.gemini_keys', config("ai.gemini.keys_{$this->channel}", ''));
    }

    public function ocrKey(): ?string
    {
        $raw = AppSetting::get("ai.ocr_key_{$this->channel}")
            ?: config("ai.ocr.key_{$this->channel}");

        return $this->decode($raw);
    }

    public function hasAnyChatKey(): bool
    {
        return $this->groqKeys() !== [] || $this->openrouterKeys() !== [];
    }

    public function ttsKey(): ?string
    {
        $raw = AppSetting::get("ai.tts_key_{$this->channel}")
            ?: config("ai.tts.key_{$this->channel}");

        $key = $this->decode($raw);

        return is_string($key) && $key !== '' ? $key : null;
    }

    /** ElevenLabs fallback key — shared pool for both app channels. */
    public function elKey(): ?string
    {
        $raw = AppSetting::get('ai.tts_el_key')
            ?: config('ai.tts.el_key');

        $key = $this->decode($raw);

        return is_string($key) && $key !== '' ? $key : null;
    }

    /** @return list<string> */
    private function list(string $settingKey, string $envFallback): array
    {
        $raw = AppSetting::get($settingKey);
        $decoded = $this->decode($raw);

        if (is_string($decoded)) {
            $decoded = json_decode($decoded, true) ?: $decoded;
        }

        if (is_array($decoded)) {
            return array_values(array_filter(array_map('trim', $decoded)));
        }

        return array_values(array_filter(array_map('trim', explode(',', (string) $envFallback))));
    }

    /** Decrypt when the stored value is a Crypt payload; pass raw through. */
    private function decode(mixed $value): mixed
    {
        if (!is_string($value) || $value === '') {
            return $value;
        }

        try {
            return Crypt::decryptString($value);
        } catch (\Throwable) {
            return $value;
        }
    }
}
