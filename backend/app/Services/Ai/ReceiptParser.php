<?php

namespace App\Services\Ai;

/**
 * Suggestion-only field extraction for Yemeni payment receipts.
 * Anything not matching a strong pattern stays null — we never guess.
 */
class ReceiptParser
{
    public function fields(string $rawText): array
    {
        return [
            'amount' => $this->amount($rawText),
            'ref'    => $this->reference($rawText),
            'name'   => $this->name($rawText),
        ];
    }

    /** Money: a number followed by a currency marker. */
    private function amount(string $text): ?string
    {
        if (preg_match('/([\d,.\s]{2,15})\s*(ريال|ر\.?ي|YER|يمني)/u', $text, $m)
            || preg_match('/(مبلغ|المبلغ|amount)\s*[:：]?\s*([\d,.\s]{2,15})/ui', $text, $m)) {
            $num = trim(end($m), " ,.");
            return $num !== '' ? $num : null;
        }
        return null;
    }

    /** Reference: explicit voucher/transfer/operation number. */
    private function reference(string $text): ?string
    {
        if (preg_match('/(سند|حوالة|رقم\s*عملية|عملية|سريال|سيريال|receipt|trans(?:action)?|voucher|ref)\s*(?:رقم|no\.?|#)?\s*[:：#]?\s*([A-Za-z0-9]{4,25})/ui', $text, $m)) {
            return $m[2];
        }
        return null;
    }

    /** Sender name: text after «من» / «المودع» / from. */
    private function name(string $text): ?string
    {
        if (preg_match('/(المودع|المرسل|العميل|من|from|sender)\s*[:：]?\s*([\p{Arabic}\s]{6,50})/u', $text, $m)) {
            $name = trim(preg_replace('/\s{2,}/', ' ', $m[2]));
            return mb_strlen($name) >= 4 ? $name : null;
        }
        return null;
    }
}
