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
            // The digits group is $m[1] in the first pattern, $m[2] in the second.
            $raw = isset($m[2]) && !preg_match('/ريال|YER|يمني|^ر\.?ي$/ui', $m[2]) ? $m[2] : $m[1];
            $num = str_replace([',', ' '], '', trim($raw, " ,."));
            return $num !== '' ? $num : null;
        }
        return null;
    }

    /** Reference: explicit voucher/transfer/operation number — must contain a digit. */
    private function reference(string $text): ?string
    {
        preg_match_all(
            '/(سند|حوالة|رقم\s*عملية|عملية|سريال|سيريال|receipt|trans(?:action)?|voucher|ref)\s*(?:رقم|no\.?|#)?\s*[:：#]?\s*([A-Za-z0-9][A-Za-z0-9-]{3,24})/ui',
            $text,
            $mm,
            PREG_SET_ORDER
        );
        foreach ($mm as $m) {
            // Skip keyword-only captures («Receipt» itself, «Transfer»...) —
            // a real reference always carries digits.
            if (preg_match('/\d/', $m[2]) && !preg_match('/^(receipt|transfer|transaction|voucher|no)$/i', $m[2])) {
                return $m[2];
            }
        }
        return null;
    }

    /** Sender name: text after «من» / «المودع» / from — Arabic or Latin. */
    private function name(string $text): ?string
    {
        if (preg_match('/(?:^|\s|:)(المودع|المرسل|العميل|من|from|sender)\s*[:：]?\s*([^\r\n:]{4,60})/ui', $text, $m)) {
            $name = trim(preg_replace('/\s{2,}/', ' ', $m[2]));
            // Must contain letters — a bare number is a phone/ref, not a name.
            if (mb_strlen($name) >= 4 && preg_match('/[\p{Arabic}A-Za-z]/u', $name)) {
                return $name;
            }
        }
        return null;
    }
}
