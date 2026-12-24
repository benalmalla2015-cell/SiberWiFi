<?php

namespace App\Services;

use App\Models\CyberSubscriber;
use Illuminate\Database\UniqueConstraintViolationException;

/**
 * CyberNet number issuance (CYB-03) — generates 9-digit numbers under
 * the configured prefix (1800XXXXX) and reserves them atomically.
 *
 * Reservation model: the unique index on cyber_subscribers.sim_no IS the
 * reservation. Callers run their insert inside withUniqueSim(); on a
 * concurrent-collision the unique violation is caught and retried with a
 * fresh candidate, so two parallel registrations can never share a number.
 *
 * The random pool is bounded below by cyber.sim_reserved_below and
 * additionally skips «premium» patterns (repdigits, runs, round numbers)
 * — those stay in the reserve for future campaigns.
 */
class CyberSimService
{
    /**
     * Generate a candidate number not currently present in the table.
     * (The uniqueness guarantee still lives in the DB index — this check
     * only avoids obvious retries.)
     */
    public function candidate(): string
    {
        $prefix = (string) config('cyber.sim_prefix', '1800');
        $suffixLength = max(1, (int) config('cyber.sim_length', 9) - strlen($prefix));
        $max = (int) ($prefix . str_repeat('9', $suffixLength));
        $min = min($max, (int) config('cyber.sim_reserved_below', (int) ($prefix . '1' . str_repeat('0', $suffixLength - 1))));

        do {
            $simNo = (string) random_int($min, $max);
        } while ($this->isPremium($simNo) || ! $this->isAvailable($simNo));

        return $simNo;
    }

    /**
     * Numbers we never hand out randomly — memorable patterns kept for
     * premium assignment: repdigits (…11111), monotonic runs (…12345 /
     * …54321) and round thousands (…X0000).
     */
    public function isPremium(string $simNo): bool
    {
        $prefix = (string) config('cyber.sim_prefix', '1800');
        $suffix = str_starts_with($simNo, $prefix) ? substr($simNo, strlen($prefix)) : $simNo;
        if (strlen($suffix) < 4) {
            return false;
        }

        $len = strlen($suffix);
        if (preg_match('/^(\d)\1+$/', $suffix)) {
            return true;
        }
        // Repeating short unit — «9898989» = unit '98' — memorable.
        for ($u = 2; $u <= intdiv($len, 2); $u++) {
            $unit = substr($suffix, 0, $u);
            if (str_repeat($unit, intdiv($len, $u))
                    . substr($unit, 0, $len % $u) === $suffix) {
                return true;
            }
        }
        // Palindromes — «9889889» reads the same both ways.
        if ($suffix === strrev($suffix)) {
            return true;
        }
        $first = (int) $suffix[0];
        if ($suffix === implode('', range($first, $first + $len - 1))
            || $suffix === implode('', range($first, $first - $len + 1))) {
            return true;
        }

        return ((int) $suffix) % 1000 === 0;
    }

    public function isAvailable(string $simNo): bool
    {
        return ! CyberSubscriber::where('sim_no', $simNo)->exists();
    }

    /**
     * Premium numbers owned by name (config cyber.premium_owners):
     * when the named subscriber registers, the reserved number is
     * issued to them instead of a random one.
     */
    public function premiumForName(?string $fullName): ?string
    {
        $name = trim((string) preg_replace('/\s+/u', ' ', (string) $fullName));
        $simNo = ((array) config('cyber.premium_owners', []))[$name] ?? null;

        return ($simNo !== null && $this->isAvailable($simNo)) ? $simNo : null;
    }

    /**
     * Run $callback with a freshly generated SIM number, retrying on
     * unique-constraint collisions up to $maxAttempts times.
     *
     * @template T
     *
     * @param  callable(string $simNo): T  $callback
     * @return T
     */
    public function withUniqueSim(callable $callback, int $maxAttempts = 5, ?string $fullName = null): mixed
    {
        $preferred = $this->premiumForName($fullName);
        for ($attempt = 1; ; $attempt++) {
            try {
                return $callback(
                    $attempt === 1 && $preferred !== null ? $preferred : $this->candidate()
                );
            } catch (UniqueConstraintViolationException $e) {
                if ($attempt >= $maxAttempts || ! str_contains($e->getMessage(), 'sim_no')) {
                    throw $e;
                }
            }
        }
    }
}
