<?php

namespace App\Services\Ai;

use App\Models\AiMessage;
use App\Models\AiRateUsage;
use App\Models\AppSetting;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Cyber Assistant core — persona-driven Arabic chat over a quality-first
 * model chain with automatic provider/key fallback.
 *
 * Order of attempts (admin-editable via ai.models JSON):
 *   Groq gpt-oss-120b → llama-3.3-70b → allam-2-7b → llama-3.1-8b
 *   → OpenRouter fallbacks. Each Groq key in the pool is tried before
 *   moving down the chain, and each app channel has its own key pool.
 */
class AiChatService
{
    public const DEFAULT_MODELS = [
        ['id' => 'openai/gpt-oss-120b',       'provider' => 'groq'],
        ['id' => 'llama-3.3-70b-versatile',   'provider' => 'groq'],
        ['id' => 'allam-2-7b',                'provider' => 'groq'],
        ['id' => 'llama-3.1-8b-instant',      'provider' => 'groq'],
        ['id' => 'openai/gpt-oss-120b',       'provider' => 'openrouter'],
        ['id' => 'meta-llama/llama-3.3-70b-instruct', 'provider' => 'openrouter'],
    ];

    public function __construct(
        private readonly AiKeyProvider $keys,
        private readonly PromptGuard $guard,
    ) {}

    /**
     * @return array{reply:string, model:string, persona:array}
     * @throws AiUnavailableException
     */
    public function chat($user, string $message, array $persona, ?string $context = null): array
    {
        // Strip invalid UTF-8 sequences — a single malformed byte (truncated
        // multibyte char, pasted oddity) makes every provider's json_encode
        // throw and the whole chain dies with a 503.
        $message = self::utf8($message);
        $context = $context !== null ? self::utf8($context) : null;

        if (!$this->guard->isSafe($message)) {
            return [
                'reply' => 'عذراً، لا أستطيع الرد على هذا الطلب. هل أساعدك في شيء آخر يخص خدمات سايبر؟',
                'spoken' => 'عذراً، لا أستطيع الرد على هذا الطلب.',
                'model' => 'guard',
                'persona' => $persona,
            ];
        }

        $system = $this->systemPrompt($user, $persona, $context);
        $lastError = null;

        foreach ($this->models() as $candidate) {
            $endpoint = $candidate['provider'] === 'openrouter' ? 'openrouter' : 'groq';
            $keys = $endpoint === 'groq' ? $this->keys->groqKeys() : $this->keys->openrouterKeys();

            foreach ($keys as $key) {
                try {
                    $res = Http::timeout(config("ai.{$endpoint}.timeout", 20))
                        ->withToken($key)
                        ->post(config("ai.{$endpoint}.base_url") . '/chat/completions', [
                            'model'       => $candidate['id'],
                            'messages'    => [
                                ['role' => 'system', 'content' => $system],
                                ['role' => 'user',   'content' => $message],
                            ],
                            'max_tokens'  => 700,
                            'temperature' => 0.6,
                        ]);

                    if (!$res->ok()) {
                        $lastError = "{$endpoint}:{$candidate['id']} → {$res->status()}";
                        continue;
                    }

                    $raw = trim((string) data_get($res->json(), 'choices.0.message.content', ''));
                    if ($raw === '') {
                        continue;
                    }

                    ['reply' => $reply, 'spoken' => $spoken] = $this->splitReply($raw);

                    $this->log($user, $persona, $message, $reply, $candidate['id'], $res->json('usage'));
                    return ['reply' => $reply, 'spoken' => $spoken, 'model' => $candidate['id'], 'persona' => $persona];
                } catch (\Throwable $e) {
                    $lastError = "{$endpoint}:{$candidate['id']} → {$e->getMessage()}";
                }
            }
        }

        Log::warning('ai.chat all-providers-failed', ['last' => $lastError, 'user' => $user->id]);
        throw new AiUnavailableException($lastError ?? 'no provider responded');
    }

    public function transcribe($user, string $audioPath, string $mime): string
    {
        foreach ($this->keys->groqKeys() as $key) {
            try {
                $res = Http::timeout(30)
                    ->withToken($key)
                    ->attach('file', file_get_contents($audioPath), 'voice.' . $this->ext($mime), ['Content-Type' => $mime])
                    ->post(config('ai.groq.base_url') . '/audio/transcriptions', [
                        'model'    => config('ai.whisper_model'),
                        'language' => 'ar',
                    ]);

                $text = trim((string) $res->json('text', ''));
                if ($res->ok() && $text !== '') {
                    return $text;
                }
            } catch (\Throwable $e) {
                Log::info('ai.voice key failed', ['err' => $e->getMessage()]);
            }
        }

        throw new AiUnavailableException('transcription failed');
    }

    /** Daily-rotating persona: same face all day, a new one tomorrow. */
    public function personaFor($user, int $rateRowIndex): array
    {
        $personas = $this->personas();
        if ($personas === []) {
            return ['name' => 'سايبر', 'role' => 'المساعد الذكي', 'style' => 'ودود ومختصر', 'gender' => 'm', 'avatar_key' => 'cyber'];
        }

        return $personas[$rateRowIndex % count($personas)];
    }

    /** @return list<array{name:string,role:string,style:string,gender:string,avatar_key:string}> */
    public function personas(): array
    {
        $raw = AppSetting::get('ai.personas');
        $list = is_array($raw) ? $raw : (json_decode((string) $raw, true) ?: []);

        return array_values(array_filter(array_map(
            fn ($p) => is_array($p) && isset($p['name']) ? [
                'name'       => $p['name'],
                'role'       => $p['role'] ?? 'فريق سايبر',
                'style'      => $p['style'] ?? 'ودود ومختصر',
                'gender'     => $p['gender'] ?? 'm',
                'avatar_key' => $p['avatar_key'] ?? strtolower(preg_replace('/\s+/', '-', $p['name'])),
                'voice'      => $p['voice'] ?? null,
            ] : null,
            $list
        )));
    }

    /** Gemini TTS voice for a persona — user-approved voices only. */
    public function voiceFor(array $persona): string
    {
        $approved = ['Charon', 'Leda', 'Sulafat', 'Algenib'];
        if (isset($persona['voice']) && in_array($persona['voice'], $approved, true)) {
            return $persona['voice'];
        }

        // Deterministic variety: same persona keeps the same voice every day.
        $pool = ($persona['gender'] ?? 'm') === 'f' ? ['Leda', 'Sulafat'] : ['Charon', 'Algenib'];

        return $pool[crc32((string) ($persona['name'] ?? '')) % count($pool)];
    }

    /**
     * The model is asked for {"reply","spoken"} JSON — reply is the full
     * on-screen answer, spoken is a short (1-2 sentence) line for TTS.
     * Falls back gracefully when the model returns plain text.
     */
    private function splitReply(string $raw): array
    {
        $json = preg_replace('/^```(?:json)?\s*|\s*```$/s', '', $raw);
        $decoded = json_decode($json, true);

        if (is_array($decoded) && isset($decoded['reply']) && is_string($decoded['reply'])) {
            return [
                'reply'  => trim($decoded['reply']),
                'spoken' => isset($decoded['spoken']) && is_string($decoded['spoken']) && trim($decoded['spoken']) !== ''
                    ? trim($decoded['spoken'])
                    : trim($decoded['reply']),
            ];
        }

        return ['reply' => $raw, 'spoken' => $raw];
    }

    private function systemPrompt($user, array $persona, ?string $context): string
    {
        $base = (string) AppSetting::get('ai.system_prompt', '');
        if ($base === '') {
            $base = 'أنت موظف دعم في منصة «سايبر WiFi» اليمنية — منصة إنترنت لاسلكي تعمل '
                . 'عبر أصحاب الشبكات المحليين: كروت، محافظ رقمية، باقات، وتطبيقات '
                . '(تطبيق عميل وتطبيق صاحب شبكة). أجب بالعربية بإيجاز ودقة، بروح ودودة '
                . 'مهنية. أجب مباشرة بلا أسئلة توضيحية غير لازمة — إن سُئلت عن الأسعار '
                . 'أو الباقات اذكر ما تعرفه فوراً أو وجّه للقسم المناسب بجملة واحدة '
                . '(مثال: «أسعار الباقات تجدها في قسم مايكروتك — اضغط لعرضها»). '
                . 'إن لم تعرف شيئاً عن تفاصيل حساب المستخدم فلا تخترع بيانات — '
                . 'وجّهه لقسم التطبيق المناسب أو للدعم البشري.';
        }

        $audience = $user->type === 'network_owner'
            ? 'المتحدث صاحب شبكة (مالك) — ساعده في إدارة مستخدميه وكروته ومبيعاته وراوتره.'
            : 'المتحدث عميل — ساعده في الرصيد والباقات والشحن واستخدام التطبيق.';

        $identity = "اسمك «{$persona['name']}» ودورك «{$persona['role']}» في فريق سايبر. "
            . "أسلوبك: {$persona['style']}. قدّم نفسك باسمك عند أول تحية.";

        $format = 'أجب بصيغة JSON فقط بدون أي نص آخر أو markdown: '
            . '{"reply":"الرد الكامل الذي يُعرض كنص على الشاشة",'
            . '"spoken":"ملخص شفهي قصير جداً — جملة أو جملتان بأسلوبك الطبيعي تُنطق '
            . 'صوتياً وتلخّص الجواب؛ اذكر اسمك فيها فقط عند التحية الأولى"}';

        return implode("\n", array_filter([$base, $audience, $identity, $format, $context]));
    }

    private function models(): array
    {
        $raw = AppSetting::get('ai.models');
        $list = is_array($raw) ? $raw : (json_decode((string) $raw, true) ?: null);
        return $list ?: self::DEFAULT_MODELS;
    }

    private function log($user, array $persona, string $in, string $out, string $model, ?array $usage): void
    {
        try {
            AiMessage::create([
                'user_id'       => $user->id,
                'persona_name'  => $persona['name'],
                'direction'     => 'in',
                'kind'          => 'chat',
                'model'         => $model,
                'content'       => mb_substr($in, 0, 2000),
                'input_tokens'  => $usage['prompt_tokens'] ?? null,
            ]);
            AiMessage::create([
                'user_id'       => $user->id,
                'persona_name'  => $persona['name'],
                'direction'     => 'out',
                'kind'          => 'chat',
                'model'         => $model,
                'content'       => mb_substr($out, 0, 4000),
                'output_tokens' => $usage['completion_tokens'] ?? null,
            ]);
        } catch (\Throwable $e) {
            Log::info('ai.log skipped', ['err' => $e->getMessage()]);
        }
    }

    /** Force a string into valid UTF-8 — drops/replaces broken byte sequences. */
    private static function utf8(string $s): string
    {
        if (mb_check_encoding($s, 'UTF-8')) {
            return $s;
        }
        $fixed = @iconv('UTF-8', 'UTF-8//IGNORE', $s);
        if (is_string($fixed) && mb_check_encoding($fixed, 'UTF-8')) {
            return $fixed;
        }
        return (string) mb_convert_encoding($s, 'UTF-8', 'UTF-8');
    }

    private function ext(string $mime): string
    {
        return match (true) {
            str_contains($mime, 'mp4'), str_contains($mime, 'm4a'), str_contains($mime, 'aac') => 'm4a',
            str_contains($mime, 'wav') => 'wav',
            str_contains($mime, 'ogg') => 'ogg',
            str_contains($mime, 'webm') => 'webm',
            default => 'm4a',
        };
    }
}

class AiUnavailableException extends \RuntimeException {}
