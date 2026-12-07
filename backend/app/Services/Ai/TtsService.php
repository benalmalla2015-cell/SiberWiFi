<?php

namespace App\Services\Ai;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;

/**
 * Spoken replies via Google Gemini TTS.
 *
 * Gemini returns raw PCM (audio/L16, 24 kHz, mono) — we wrap it in a WAV
 * container and cache it on the public disk keyed by (voice + text) so
 * identical answers never burn quota twice. Failures degrade silently:
 * the caller just returns audio_url=null and the app falls back to its
 * on-device TTS.
 */
class TtsService
{
    private const DIR = 'ai_tts';

    public function __construct(private readonly AiKeyProvider $keys) {}

    /** ElevenLabs fallbacks per gender (user-approved voices). */
    private const EL_VOICES = [
        'f' => 'hpp4J3VqNfWAUOO0d1Us', // Bella
        'm' => 'cjVigY5qzO86Huf0OWal', // Eric
    ];

    /**
     * Returns a public /storage/ai_tts/xxx.{wav,mp3} URL, or null.
     * Provider chain (user-agreed): Gemini → ElevenLabs → app falls
     * back to on-device TTS when this returns null.
     */
    public function speak(string $text, string $voice): ?string
    {
        $text = mb_substr(trim($text), 0, (int) config('ai.tts.max_chars', 800));
        if ($text === '') {
            return null;
        }

        $hash = md5($voice . '|' . $text);
        $disk = Storage::disk('public');

        foreach (['wav', 'mp3'] as $ext) {
            if ($disk->exists(self::DIR . "/{$hash}.{$ext}")) {
                return $disk->url(self::DIR . "/{$hash}.{$ext}");
            }
        }

        // When Gemini is hanging/quota-dead each attempt burns the full HTTP
        // timeout inline (the chat response blocks on it) — remember the
        // outage briefly and fall straight through to ElevenLabs instead.
        $key = !Cache::get('ai.tts.gemini_down') ? $this->keys->ttsKey() : null;
        if ($key !== null && ($pcm = $this->synthesize($text, $voice, $key)) !== null) {
            $disk->put(self::DIR . "/{$hash}.wav", $this->wavWrap($pcm));
            return $disk->url(self::DIR . "/{$hash}.wav");
        }

        // Gemini quota/key exhausted — try ElevenLabs before giving up.
        $elKey = $this->keys->elKey();
        if ($elKey !== null && ($mp3 = $this->synthesizeElevenLabs($text, $voice, $elKey)) !== null) {
            $disk->put(self::DIR . "/{$hash}.mp3", $mp3);
            return $disk->url(self::DIR . "/{$hash}.mp3");
        }

        return null;
    }

    private function synthesize(string $text, string $voice, string $key): ?string
    {
        try {
            $res = Http::timeout((int) config('ai.tts.timeout', 12))
                ->withHeaders(['X-goog-api-key' => $key])
                ->post(config('ai.tts.base_url') . '/' . config('ai.tts.model') . ':generateContent', [
                    'contents' => [['parts' => [['text' => $text]]]],
                    'generationConfig' => [
                        'responseModalities' => ['AUDIO'],
                        'speechConfig' => [
                            'voiceConfig' => ['prebuiltVoiceConfig' => ['voiceName' => $voice]],
                        ],
                    ],
                ]);

            if (!$res->ok()) {
                Log::info('ai.tts rejected', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 300)]);
                Cache::put('ai.tts.gemini_down', true, now()->addMinutes(15));
                return null;
            }

            $b64 = data_get($res->json(), 'candidates.0.content.parts.0.inlineData.data');

            return $b64 ? base64_decode($b64) : null;
        } catch (\Throwable $e) {
            Log::info('ai.tts error', ['err' => $e->getMessage()]);
            Cache::put('ai.tts.gemini_down', true, now()->addMinutes(15));
            return null;
        }
    }

    private function synthesizeElevenLabs(string $text, string $voice, string $key): ?string
    {
        $gender = in_array($voice, ['Leda', 'Sulafat'], true) ? 'f' : 'm';
        $voiceId = self::EL_VOICES[$gender];

        try {
            $res = Http::timeout((int) config('ai.tts.timeout', 12))
                ->withHeaders(['xi-api-key' => $key])
                ->post("https://api.elevenlabs.io/v1/text-to-speech/{$voiceId}?output_format=mp3_44100_128", [
                    'text' => $text,
                    'model_id' => 'eleven_multilingual_v2',
                ]);

            if (!$res->ok()) {
                Log::info('ai.tts elevenlabs rejected', ['status' => $res->status()]);
                return null;
            }

            $body = $res->body();
            return $body === '' ? null : $body;
        } catch (\Throwable $e) {
            Log::info('ai.tts elevenlabs error', ['err' => $e->getMessage()]);
            return null;
        }
    }

    /** Wrap raw PCM L16 (24 kHz mono) in a minimal WAV container. */
    private function wavWrap(string $pcm): string
    {
        $rate = 24000;
        $len = strlen($pcm);

        return 'RIFF' . pack('V', 36 + $len) . 'WAVE'
            . 'fmt ' . pack('V', 16) . pack('vvVVvv', 1, 1, $rate, $rate * 2, 2, 16)
            . 'data' . pack('V', $len) . $pcm;
    }
}
