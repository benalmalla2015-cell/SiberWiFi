<?php

namespace App\Http\Controllers\Api\Ai;

use App\Http\Controllers\Controller;
use App\Models\AiRateUsage;
use App\Models\AppSetting;
use App\Services\Ai\AiKeyProvider;
use App\Services\Ai\ReceiptParser;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Receipt OCR — suggestion-only autofill for bank/wallet transfer forms.
 * Extracted fields are proposals the user must confirm; never auto-submits.
 */
class OcrController extends Controller
{
    public function receipt(Request $request): JsonResponse
    {
        if (AppSetting::get('ai.ocr.enabled', '0') !== '1') {
            return response()->json(['success' => false, 'message' => 'الميزة غير مفعّلة حالياً.'], 503);
        }

        $request->validate([
            'image' => 'required|image|mimes:jpeg,jpg,png,webp|max:6144',
        ]);

        $user = $request->user();
        $keys = AiKeyProvider::forUser($user);
        if (!$keys->ocrKey() && $keys->openrouterKeys() === []) {
            return response()->json(['success' => false, 'message' => 'خدمة القراءة غير مهيأة.'], 503);
        }

        $limit = (int) AppSetting::get('ai.rate_limit_per_day', 50);
        $row = AiRateUsage::today($user->id, crc32($user->id . today()->toDateString()) % 8);
        if ($limit > 0 && $row->ocr_count >= $limit) {
            return response()->json(['success' => false, 'message' => 'وصلت لحد قراءات الإيصالات اليومية.'], 429);
        }

        $binary = $this->receiptBinary($request->file('image'));

        // Arabic-aware vision models first (receipts are Arabic), then
        // OCR.space as a fallback — its free key only accepts language=eng,
        // which still captures the numeric fields the parser needs.
        $raw = $this->visionText($keys, $binary)
            ?? $this->ocrSpaceText($keys->ocrKey(), $binary);

        if ($raw === null || trim($raw) === '') {
            return response()->json(['success' => false, 'message' => 'لم نستطع قراءة النص من الصورة — قرّب الكاميرا من الإيصال وحاول مجدداً.'], 422);
        }

        $row->increment('ocr_count');

        return response()->json([
            'success'   => true,
            'fields'    => (new ReceiptParser())->fields($raw),
            'raw_text'  => mb_substr(trim($raw), 0, 4000),
            'suggested' => true,
        ]);
    }

    /**
     * OCR.space rejects files over its ~1MB free-tier cap while camera
     * receipts are usually 2–6MB — that rejection used to surface as a
     * misleading «صورة أوضح» error. Downscale to a bounded JPEG so clear
     * photos are actually accepted.
     */
    private function receiptBinary($file): string
    {
        $raw = (string) file_get_contents($file->getRealPath());
        if (strlen($raw) < 950 * 1024 || !function_exists('imagecreatefromstring')) {
            return $raw;
        }
        $src = @imagecreatefromstring($raw);
        if ($src === false) {
            return $raw;
        }
        $w = imagesx($src);
        $h = imagesy($src);
        $best = $raw;
        foreach ([1600, 1200, 900, 640] as $max) {
            $scale = min(1.0, $max / max($w, $h));
            $dst = imagescale($src, max(1, (int) ($w * $scale)), max(1, (int) ($h * $scale)));
            if ($dst === false) {
                continue;
            }
            ob_start();
            imagejpeg($dst, null, 82);
            $out = (string) ob_get_clean();
            imagedestroy($dst);
            if ($out !== '') {
                $best = $out;
            }
            if ($out !== '' && strlen($out) < 950 * 1024) {
                break;
            }
        }
        imagedestroy($src);
        return $best;
    }

    /**
     * Multilingual vision models via OpenRouter free tier — they read
     * Arabic receipts directly. Tries each model × each key; returns the
     * extracted raw text or null when every attempt fails.
     */
    private function visionText(AiKeyProvider $keys, string $binary): ?string
    {
        $url = 'data:image/jpeg;base64,' . base64_encode($binary);
        foreach ($this->visionModels() as $model) {
            foreach ($keys->openrouterKeys() as $key) {
                try {
                    $res = Http::timeout(40)
                        ->withToken($key)
                        ->withHeaders([
                            'HTTP-Referer' => config('app.url'),
                            'X-Title'      => 'SaiberWiFi',
                        ])
                        ->post(config('ai.openrouter.base_url') . '/chat/completions', [
                            'model' => $model,
                            'messages' => [[
                                'role' => 'user',
                                'content' => [
                                    ['type' => 'text', 'text' => 'Extract ALL text from this receipt image exactly as written — preserve Arabic words, numbers, reference codes and names. Output the raw text only, no commentary.'],
                                    ['type' => 'image_url', 'image_url' => ['url' => $url]],
                                ],
                            ]],
                            'max_tokens'  => 700,
                            'temperature' => 0,
                        ]);

                    $text = trim((string) data_get($res->json(), 'choices.0.message.content', ''));
                    if ($res->ok() && $text !== '') {
                        return $text;
                    }
                    Log::info('ai.ocr vision attempt failed', [
                        'model' => $model,
                        'http'  => $res->status(),
                    ]);
                } catch (\Throwable $e) {
                    Log::info('ai.ocr vision attempt failed', ['model' => $model, 'err' => $e->getMessage()]);
                }
            }
        }
        return null;
    }

    /**
     * OCR.space fallback. The free API key rejects language=ara (E201),
     * so we ask for eng — numeric fields (amount/ref/phone) still parse.
     */
    private function ocrSpaceText(?string $key, string $binary): ?string
    {
        if (!$key) {
            return null;
        }
        try {
            $res = Http::timeout(config('ai.ocr.timeout', 25))
                ->asMultipart()
                ->post(config('ai.ocr.base_url'), [
                    ['name' => 'apikey',            'contents' => $key],
                    ['name' => 'language',          'contents' => 'eng'],
                    ['name' => 'isOverlayRequired', 'contents' => 'false'],
                    ['name' => 'scale',             'contents' => 'true'],
                    ['name' => 'detectOrientation', 'contents' => 'true'],
                    ['name' => 'isTable',           'contents' => 'true'],
                    ['name' => 'file', 'contents' => $binary, 'filename' => 'receipt.jpg'],
                ]);
        } catch (\Throwable $e) {
            Log::info('ai.ocr request failed', ['err' => $e->getMessage()]);
            return null;
        }

        $raw = collect($res->json('ParsedResults') ?? [])->pluck('ParsedText')->implode("\n");
        if (!$res->ok() || trim($raw) === '') {
            Log::info('ai.ocr empty result', [
                'http'    => $res->status(),
                'exit'    => $res->json('OCRExitCode'),
                'error'   => $res->json('ErrorMessage'),
                'details' => $res->json('ErrorDetails'),
            ]);
            return null;
        }
        return $raw;
    }

    /** @return list<string> */
    private function visionModels(): array
    {
        $raw = AppSetting::get('ai.vision_models');
        $list = is_array($raw) ? $raw : (json_decode((string) $raw, true) ?: null);
        return $list ?: config('ai.vision_models', []);
    }
}
