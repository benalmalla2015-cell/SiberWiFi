<?php

namespace App\Services;

use App\Models\AppSetting;
use App\Services\Ai\AiKeyProvider;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * CyberNet ID verification (CYB-03 hardening).
 *
 * Before a 74XXXXXXX number is issued, the uploaded ID/passport photo
 * goes through the Arabic-aware vision chain (OpenRouter) which answers
 * three questions in one JSON payload:
 *   1. is this a real photo of an identity document — not a render,
 *      a screen shot, or an AI-generated card;
 *   2. what is the full name printed on it;
 *   3. does that name match the `full_name` the user typed.
 *
 * Availability-first: when no vision key/model answers at all the check
 * is skipped and logged (registration must never hard-fail on an AI
 * outage). A *successful* verdict that says fake/mismatch always blocks.
 */
class CyberIdVerifier
{
    /**
     * @return array{ok: bool, errors: array<string, list<string>>}
     */
    public function verify(UploadedFile $front, ?UploadedFile $back, string $typedName): array
    {
        // Lenient mode — photos are stored but not judged; flip
        // CYBER_ID_VERIFY_STRICT=true to re-arm the full provider chain.
        if (! (bool) config('cyber.id_verify_strict', false)) {
            return ['ok' => true, 'errors' => []];
        }

        $provider = new AiKeyProvider('customer');
        $keys = $provider->openrouterKeys();
        $hasAny = $keys !== []
            || $provider->groqKeys() !== []
            || $provider->mistralKeys() !== []
            || $provider->sambanovaKeys() !== []
            || $provider->geminiKeys() !== [];
        if (! $hasAny) {
            Log::warning('cyber.id_verify skipped — no vision keys configured');
            return ['ok' => true, 'errors' => []];
        }

        $frontVerdict = $this->verdict($front, $keys, requireName: true, typedName: $typedName);
        if ($frontVerdict === null) {
            Log::warning('cyber.id_verify skipped — every vision attempt failed');
            if ((bool) config('cyber.id_verify_strict', false)) {
                return ['ok' => false, 'errors' => [
                    'id_front_image' => ['تعذّر التحقق من الوثيقة حالياً — أعد المحاولة بعد قليل'],
                ]];
            }
            return ['ok' => true, 'errors' => []];
        }

        if ($error = $this->verdictError($frontVerdict, 'id_front_image', $typedName)) {
            return ['ok' => false, 'errors' => $error];
        }

        if ($back !== null) {
            $backVerdict = $this->verdict($back, $keys, requireName: false);
            if ($backVerdict !== null
                && ($error = $this->verdictError($backVerdict, 'id_back_image', null))) {
                return ['ok' => false, 'errors' => $error];
            }
        }

        return ['ok' => true, 'errors' => []];
    }

    /**
     * @return array<string, list<string>>|null
     */
    private function verdictError(array $verdict, string $field, ?string $typedName): ?array
    {
        if (($verdict['is_document'] ?? false) !== true) {
            return [$field => ['الصورة ليست وثيقة هوية — ارفع صورة واضحة للبطاقة الشخصية أو جواز السفر']];
        }
        if (($verdict['ai_generated'] ?? false) === true
            || ($verdict['is_real_photo'] ?? false) !== true) {
            return [$field => ['الصورة تبدو مولّدة أو غير حقيقية — التقط صورة حقيقية لوثيقتك الفعلية']];
        }

        if ($typedName !== null) {
            // The model judged pixel-vs-typed equivalence itself (handles
            // Arabic↔Latin, word order, spelling variants). Fall back to
            // the strict text comparison only when it gave no verdict.
            $modelSays = $verdict['name_matches'] ?? null;
            $found = $verdict['full_name'] ?? null;
            if ($modelSays === false) {
                Log::info('cyber.id_verify name mismatch (model)', [
                    'typed' => $typedName, 'found' => $found,
                ]);
                return ['full_name' => ['الاسم المدخل لا يطابق الاسم في الوثيقة — اكتب اسمك كما في بطاقتك أو جوازك تماماً']];
            }
            if ($modelSays !== true) {
                if (! is_string($found) || trim($found) === '') {
                    return [$field => ['تعذر قراءة الاسم من الوثيقة — التقط صورة أوضح وأكثر إضاءة']];
                }
                if (! $this->namesMatch($typedName, $found)) {
                    Log::info('cyber.id_verify name mismatch', [
                        'typed' => $typedName, 'found' => $found,
                    ]);
                    return ['full_name' => ['الاسم المدخل لا يطابق الاسم في الوثيقة — اكتب اسمك كما في بطاقتك أو جوازك تماماً']];
                }
            }
        }

        return null;
    }

    /**
     * Normalised equality first; then a strict word-set match so OCR
     * noise (dropped/extra honorifics) never orders a valid holder out.
     */
    private function namesMatch(string $typed, string $found): bool
    {
        $t = $this->normalizeName($typed);
        $f = $this->normalizeName($found);
        if ($t === $f) {
            return true;
        }

        $tParts = array_values(array_filter(explode(' ', $t)));
        $fParts = array_values(array_filter(explode(' ', $f)));

        return count($tParts) >= 4
            && count($fParts) >= 4
            && count(array_diff($tParts, $fParts)) === 0
            && count(array_diff($fParts, $tParts)) === 0;
    }

    /**
     * Strip tashkeel/tatweel and unify the unstable glyphs (alef forms,
     * taa marbuta, alef maksura, hamza carriers) so OCR spelling quirks
     * don't decide the comparison.
     */
    private function normalizeName(string $name): string
    {
        $name = preg_replace('/[\x{064B}-\x{065F}\x{0670}\x{06D6}-\x{06ED}\x{0640}]/u', '', $name) ?? $name;
        $name = strtr($name, [
            'أ' => 'ا', 'إ' => 'ا', 'آ' => 'ا', 'ٱ' => 'ا',
            'ة' => 'ه', 'ى' => 'ي', 'ؤ' => 'و', 'ئ' => 'ي',
        ]);

        return trim((string) preg_replace('/\s+/u', ' ', $name));
    }

    /**
     * Single vision call — returns the parsed verdict or null when every
     * model × key combination fails.
     *
     * @param  list<string>  $keys
     */
    private function verdict(UploadedFile $image, array $keys, bool $requireName, ?string $typedName = null): ?array
    {
        $binary = (string) file_get_contents($image->getRealPath());
        $mime = $image->getMimeType() ?: 'image/jpeg';
        $url = 'data:' . $mime . ';base64,' . base64_encode($binary);

        if ($requireName) {
            $nameRule = '"full_name": the holder\'s full legal name exactly as printed on the document — '
                . 'copy it verbatim in the SAME script it appears (Arabic stays Arabic, Latin stays Latin). '
                . '"name_matches": true when the applicant-typed name refers to the SAME person as the name '
                . 'printed on this document — tolerant of script differences (Arabic vs Latin transliteration), '
                . 'word order, honorifics, and minor OCR-style spelling noise; false when it is a different '
                . 'person or a clearly different name. '
                . 'The applicant typed: "' . addslashes($typedName ?? '') . '".';
        } else {
            $nameRule = '"full_name": null,"name_matches": null.';
        }
        $prompt = 'You verify a photo of a Yemeni national ID card or passport page for a telecom KYC registration. '
            . 'Reply with ONLY a compact JSON object, no markdown, no explanation: '
            . '{"is_document":bool,"is_real_photo":bool,"ai_generated":bool,' . $nameRule . ',"confidence":0-1}. '
            . 'is_document=true only when the frame actually shows a government identity document. '
            . 'is_real_photo=false for screenshots, photos of a screen, digital renders, printed paper copies, '
            . 'or template/blank specimen documents. '
            . 'ai_generated=true when the image shows generative-AI artefacts: warped or invented text, '
            . 'non-existent seals/flags, plastic-looking skin, inconsistent MRZ checksums, gibberish micro-text. '
            . 'Be strict — when in doubt about authenticity, set ai_generated or is_real_photo accordingly.';

        // Multi-provider chain — every provider is an independent free
        // quota: OpenRouter VLMs, Groq llama-4, Gemini flash, Mistral
        // pixtral, SambaNova llama-4. First successful JSON wins.
        $provider = new AiKeyProvider('customer');
        $openAi = [
            'openrouter' => [
                'base' => config('ai.openrouter.base_url'),
                'keys' => $keys,
                'models' => $this->visionModels(),
            ],
            'groq' => [
                'base' => config('ai.groq.base_url'),
                'keys' => $provider->groqKeys(),
                'models' => (array) config('ai.vision_models_groq', []),
            ],
            'mistral' => [
                'base' => config('ai.mistral.base_url'),
                'keys' => $provider->mistralKeys(),
                'models' => (array) config('ai.vision_models_mistral', []),
            ],
            'sambanova' => [
                'base' => config('ai.sambanova.base_url'),
                'keys' => $provider->sambanovaKeys(),
                'models' => (array) config('ai.vision_models_sambanova', []),
            ],
        ];
        foreach ($openAi as $name => $p) {
            foreach ($p['models'] as $model) {
                foreach ($p['keys'] as $key) {
                    $json = $this->attemptOpenAi($name, (string) $p['base'], $key, $model, $prompt, $url);
                    if ($json !== null) {
                        return $json;
                    }
                }
            }
        }

        foreach ((array) config('ai.vision_models_gemini', []) as $model) {
            foreach ($provider->geminiKeys() as $key) {
                $json = $this->attemptGemini($key, $model, $prompt, $url);
                if ($json !== null) {
                    return $json;
                }
            }
        }

        return null;
    }

    /** OpenAI-compatible chat.completions attempt (OpenRouter/Groq/Mistral/SambaNova). */
    private function attemptOpenAi(string $provider, string $baseUrl, string $key, string $model, string $prompt, string $url): ?array
    {
        try {
            $res = Http::timeout(35)
                ->withToken($key)
                ->withHeaders([
                    'HTTP-Referer' => config('app.url'),
                    'X-Title'      => 'SaiberWiFi',
                ])
                ->post(rtrim($baseUrl, '/') . '/chat/completions', [
                    'model' => $model,
                    'messages' => [[
                        'role' => 'user',
                        'content' => [
                            ['type' => 'text', 'text' => $prompt],
                            ['type' => 'image_url', 'image_url' => ['url' => $url]],
                        ],
                    ]],
                    // Reasoning models (nemotron) spend most of the
                    // budget on the hidden chain-of-thought — keep
                    // headroom or content comes back empty.
                    'max_tokens'  => 1500,
                    'temperature' => 0,
                ]);

            $text = trim((string) data_get($res->json(), 'choices.0.message.content', ''));
            $json = $this->decodeVerdict($text);
            if ($res->ok() && $json !== null) {
                return $json;
            }
            Log::info('cyber.id_verify attempt failed', [
                'provider' => $provider, 'model' => $model,
                'http' => $res->status(),
                'body' => mb_substr($text ?: (string) $res->body(), 0, 300),
            ]);
        } catch (\Throwable $e) {
            Log::info('cyber.id_verify attempt failed', [
                'provider' => $provider, 'model' => $model, 'err' => $e->getMessage(),
            ]);
        }

        return null;
    }

    /** Gemini generateContent — different payload shape (inline_data). */
    private function attemptGemini(string $key, string $model, string $prompt, string $dataUrl): ?array
    {
        try {
            // Split the data URI back into mime + payload for inline_data.
            if (! preg_match('/^data:(.+);base64,(.+)$/s', $dataUrl, $m)) {
                return null;
            }
            $res = Http::timeout(35)
                ->post(
                    rtrim((string) config('ai.gemini.base_url'), '/')
                    . '/models/' . $model . ':generateContent?key=' . $key,
                    [
                        'contents' => [[
                            'parts' => [
                                ['text' => $prompt],
                                ['inline_data' => ['mime_type' => $m[1], 'data' => $m[2]]],
                            ],
                        ]],
                        'generationConfig' => ['temperature' => 0, 'maxOutputTokens' => 1500],
                    ]
                );

            $text = trim((string) data_get($res->json(), 'candidates.0.content.parts.0.text', ''));
            $json = $this->decodeVerdict($text);
            if ($res->ok() && $json !== null) {
                return $json;
            }
            Log::info('cyber.id_verify attempt failed', [
                'provider' => 'gemini', 'model' => $model,
                'http' => $res->status(),
                'body' => mb_substr($text ?: (string) $res->body(), 0, 300),
            ]);
        } catch (\Throwable $e) {
            Log::info('cyber.id_verify attempt failed', [
                'provider' => 'gemini', 'model' => $model, 'err' => $e->getMessage(),
            ]);
        }

        return null;
    }

    private function decodeVerdict(string $text): ?array
    {
        if (preg_match('/\{.*\}/s', $text, $m)) {
            $json = json_decode($m[0], true);
            if (is_array($json) && array_key_exists('is_document', $json)) {
                return $json;
            }
        }

        return null;
    }

    /** @return list<string> */
    private function visionModels(): array
    {
        $raw = AppSetting::get('ai.vision_models');
        $list = is_array($raw) ? $raw : (json_decode((string) $raw, true) ?: null);
        return $list ?: config('ai.vision_models', []);
    }
}
