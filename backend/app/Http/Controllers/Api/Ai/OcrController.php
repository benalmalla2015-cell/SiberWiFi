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
        $key = AiKeyProvider::forUser($user)->ocrKey();
        if (!$key) {
            return response()->json(['success' => false, 'message' => 'خدمة القراءة غير مهيأة.'], 503);
        }

        $limit = (int) AppSetting::get('ai.rate_limit_per_day', 50);
        $row = AiRateUsage::today($user->id, crc32($user->id . today()->toDateString()) % 8);
        if ($row->ocr_count >= $limit) {
            return response()->json(['success' => false, 'message' => 'وصلت لحد قراءات الإيصالات اليومية.'], 429);
        }

        try {
            $res = Http::timeout(config('ai.ocr.timeout', 25))
                ->asMultipart()
                ->post(config('ai.ocr.base_url'), [
                    ['name' => 'apikey',            'contents' => $key],
                    ['name' => 'language',          'contents' => 'ara'],
                    ['name' => 'isOverlayRequired', 'contents' => 'false'],
                    ['name' => 'file', 'contents' => file_get_contents($request->file('image')->getRealPath()), 'filename' => 'receipt.' . $request->file('image')->extension()],
                ]);
        } catch (\Throwable $e) {
            Log::info('ai.ocr request failed', ['err' => $e->getMessage()]);
            return response()->json(['success' => false, 'message' => 'تعذّرت قراءة الصورة — جرّب صورة أوضح.'], 502);
        }

        $raw = collect($res->json('ParsedResults') ?? [])->pluck('ParsedText')->implode("\n");
        if (!$res->ok() || trim($raw) === '') {
            return response()->json(['success' => false, 'message' => 'لم نستطع قراءة النص من الصورة — جرّب صورة أوضح.'], 422);
        }

        $row->increment('ocr_count');

        return response()->json([
            'success'   => true,
            'fields'    => (new ReceiptParser())->fields($raw),
            'raw_text'  => mb_substr(trim($raw), 0, 4000),
            'suggested' => true,
        ]);
    }
}
