<?php

namespace App\Http\Controllers\Api\Ai;

use App\Http\Controllers\Controller;
use App\Models\AppSetting;
use App\Models\AiRateUsage;
use App\Services\Ai\AiChatService;
use App\Services\Ai\AiKeyProvider;
use App\Services\Ai\AiUnavailableException;
use App\Services\Ai\PromptGuard;
use App\Services\Ai\TtsService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class AssistantController extends Controller
{
    public function health(Request $request): JsonResponse
    {
        $keys = AiKeyProvider::forUser($request->user());
        $enabled = $this->flag('ai.assistant.enabled');
        // Rotate persona each screen visit — the user meets a different
        // team member every time they open the assistant.
        if ($enabled) {
            $row = $this->usageRow($request->user());
            $row->persona_index = ($row->persona_index + 1) % 8;
            $row->save();
        }
        return response()->json([
            'success' => true,
            'enabled' => $enabled,
            'assistant_enabled' => $enabled,
            'ocr_enabled'       => $this->flag('ai.ocr.enabled'),
            'chat_configured'   => $keys->hasAnyChatKey(),
            'ocr_configured'    => (bool) $keys->ocrKey(),
            'remaining_today'   => $this->remaining($request->user()),
        ]);
    }

    public function persona(Request $request): JsonResponse
    {
        if (!$this->flag('ai.assistant.enabled')) {
            return $this->disabled();
        }

        $keys = AiKeyProvider::forUser($request->user());
        $chat = new AiChatService($keys, new PromptGuard($keys));
        $row = $this->usageRow($request->user());
        return response()->json([
            'success' => true,
            'persona' => $chat->personaFor($request->user(), $row->persona_index),
            'remaining_today' => $this->remaining($request->user()),
        ]);
    }

    public function chat(Request $request): JsonResponse
    {
        if (!$this->flag('ai.assistant.enabled')) {
            return $this->disabled();
        }

        $data = $request->validate([
            'message' => 'required|string|max:2000',
            'context' => 'nullable|string|max:1000',
        ]);

        if (!$this->consume($request->user(), 'chat_count')) {
            return response()->json([
                'success' => false,
                'message' => 'وصلت لحد رسائلك اليومية — جرب بكرة أو تواصل مع الدعم.',
            ], 429);
        }

        $user = $request->user();
        $keys = AiKeyProvider::forUser($user);
        $chat = new AiChatService($keys, new PromptGuard($keys));
        $row  = $this->usageRow($user);
        $persona = $chat->personaFor($user, $row->persona_index);

        try {
            $result = $chat->chat($user, $data['message'], $persona, $data['context'] ?? null);
        } catch (AiUnavailableException) {
            return response()->json([
                'success' => false,
                'message' => 'المساعد غير متاح حالياً — حاول بعد قليل.',
            ], 503);
        }

        $spoken = $result['spoken'] ?? $result['reply'];

        return response()->json([
            'success' => true,
            'reply'   => $result['reply'],
            'spoken'  => $spoken,
            'audio_url' => $this->speak($chat, $keys, $spoken, $result['persona']),
            'model'   => $result['model'],
            'persona' => $result['persona'],
            'remaining_today' => $this->remaining($user),
        ]);
    }

    public function voice(Request $request): JsonResponse
    {
        if (!$this->flag('ai.assistant.enabled')) {
            return $this->disabled();
        }

        $request->validate([
            'audio' => 'required|file|mimes:m4a,aac,mp3,wav,ogg,webm,mp4,3gp,amr|max:10240',
            'context' => 'nullable|string|max:1000',
        ]);

        if (!$this->consume($request->user(), 'voice_count')) {
            return response()->json([
                'success' => false,
                'message' => 'وصلت لحد رسائلك الصوتية اليومية.',
            ], 429);
        }

        $user = $request->user();
        $keys = AiKeyProvider::forUser($user);
        $chat = new AiChatService($keys, new PromptGuard($keys));

        try {
            $audio = $request->file('audio');
            $transcript = $chat->transcribe($user, $audio->getRealPath(), $audio->getMimeType());

            $row = $this->usageRow($user);
            $persona = $chat->personaFor($user, $row->persona_index);
            $result = $chat->chat($user, $transcript, $persona, $request->input('context'));
        } catch (AiUnavailableException) {
            return response()->json([
                'success' => false,
                'message' => 'تعذّر سماع الرسالة — حاول مرة أخرى أو اكتب سؤالك.',
            ], 503);
        }

        $spoken = $result['spoken'] ?? $result['reply'];

        return response()->json([
            'success'    => true,
            'transcript' => $transcript,
            'reply'      => $result['reply'],
            'spoken'     => $spoken,
            'audio_url'  => $this->speak($chat, $keys, $spoken, $result['persona']),
            'model'      => $result['model'],
            'persona'    => $result['persona'],
            'remaining_today' => $this->remaining($user),
        ]);
    }

    /** Short spoken reply → Gemini TTS wav URL (null when disabled/failed). */
    private function speak(AiChatService $chat, AiKeyProvider $keys, string $spoken, array $persona): ?string
    {
        if (!$this->flag('ai.tts.enabled')) {
            return null;
        }

        return (new TtsService($keys))->speak($spoken, $chat->voiceFor($persona));
    }

    private function flag(string $key): bool
    {
        return AppSetting::get($key, '0') === '1' || AppSetting::get($key) === true;
    }

    private function usageRow($user): AiRateUsage
    {
        return AiRateUsage::today($user->id, crc32($user->id . today()->toDateString()) % 8);
    }

    private function remaining($user): int
    {
        $limit = (int) AppSetting::get('ai.rate_limit_per_day', 50);
        if ($limit <= 0) {
            return -1; // unlimited — the apps no longer display a counter
        }
        $row = AiRateUsage::where('user_id', $user->id)->where('date', today())->first();
        $used = $row ? $row->chat_count + $row->voice_count : 0;
        return max(0, $limit - $used);
    }

    private function consume($user, string $column): bool
    {
        $limit = (int) AppSetting::get('ai.rate_limit_per_day', 50);
        $row = $this->usageRow($user);
        $row->refresh();

        if ($limit > 0 && $row->chat_count + $row->voice_count >= $limit) {
            return false;
        }

        $row->increment($column);
        return true;
    }

    private function disabled(): JsonResponse
    {
        return response()->json([
            'success' => false,
            'message' => 'المساعد غير متاح حالياً.',
        ], 503);
    }
}
