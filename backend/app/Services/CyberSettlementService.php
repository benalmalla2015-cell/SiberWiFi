<?php

namespace App\Services;

use App\Models\AppSetting;
use App\Models\CyberNetwork;
use App\Models\CyberOwnerEarning;
use App\Models\CyberPayoutRequest;
use App\Models\CyberSubscription;
use App\Models\CyberTopup;
use App\Models\CyberUsageSession;
use Illuminate\Support\Facades\DB;

/**
 * CyberNet roaming settlement (RG-6).
 *
 * - attributeSession(): prices one usage session against the package
 *   that funded it and books the network owner's share into
 *   cyber_owner_earnings. Idempotent — safe to re-run on every
 *   interim accounting update; the row tracks the session's bytes
 *   until it is linked to a payout (status paid is never rewritten).
 *
 *   Money model (owner example in PLAN §2.D): a 200-YER package's
 *   consumption value splits 180 owner / 20 commission — and the 20
 *   commission pool splits 10 grocery / 10 platform. So:
 *     owner_amount  = session_value × (1 − cyber.commission_pct/100)
 *     pool          = session_value × cyber.commission_pct/100
 *     grocery share = pool × agent_pct/(platform_pct + agent_pct)
 *                     attributed to the funding topup's agent_id
 *     platform net  = pool − grocery share
 *   With no attributable agent the platform keeps the whole pool.
 *
 *   The grocery share is an attribution figure for reporting — the
 *   agent's actual payout already accrued at topup time (CYB-07).
 *
 * - ownerSummary(): pending/payable/paid totals behind «أرباحي».
 * - requestPayout()/resolvePayout(): manual cash settlement —
 *   payable earnings get linked to the payout request, then flip to
 *   paid when ops marks the request paid (or unlink on rejection).
 */
class CyberSettlementService
{
    /**
     * Book (or refresh) the owner-earnings row for a usage session.
     * Returns the ledger row, or null when the session cannot be
     * priced (no joined network, no covering subscription, or the
     * package carries no data capacity to price bytes against).
     */
    public function attributeSession(CyberUsageSession $session, ?CyberSubscription $subscription = null): ?CyberOwnerEarning
    {
        $network = $this->networkFor($session);
        if ($network === null) {
            return null;
        }

        $subscription ??= $this->subscriptionFor($session);
        $split = $this->split($session, $subscription);
        if ($split === null) {
            return null;
        }

        $earning = DB::transaction(function () use ($session, $network, $subscription, $split) {
            $earning = CyberOwnerEarning::where('usage_session_id', $session->id)
                ->lockForUpdate()
                ->first();

            // A settled row is immutable — interim re-attribution
            // must never rewrite money already paid out.
            if ($earning?->status === CyberOwnerEarning::STATUS_PAID) {
                return $earning;
            }

            $attributes = [
                'network_id' => $network->id,
                'bytes' => $split['bytes'],
                'amount' => $split['owner_amount'],
                'currency' => 'YER',
                'status' => $session->ended_at !== null
                    ? CyberOwnerEarning::STATUS_PAYABLE
                    : CyberOwnerEarning::STATUS_PENDING,
            ];

            if ($earning === null) {
                $earning = CyberOwnerEarning::create(
                    $attributes + ['usage_session_id' => $session->id]
                );
            } else {
                $earning->fill($attributes)->save();
            }

            // Record which joined network consumed the subscription
            // (first-writer wins; the column stays null for legacy
            // platform-wide rows).
            if ($subscription !== null && $subscription->network_id === null) {
                $subscription->forceFill(['network_id' => $network->id])->save();
            }

            return $earning;
        });

        return $earning;
    }

    /**
     * The full money split for a session — used by attributeSession
     * and available to reports without writing the ledger.
     *
     * @return array{network_id: int, bytes: int, session_value: float, commission_pool: float, agent_share: float, agent_id: ?int, platform_net: float, owner_amount: float}|null
     */
    public function split(CyberUsageSession $session, ?CyberSubscription $subscription): ?array
    {
        $network = $this->networkFor($session);
        $subscription ??= $this->subscriptionFor($session);

        if ($network === null || $subscription === null) {
            return null;
        }

        $capacity = (int) $subscription->data_limit_bytes;
        $bytes = (int) $session->bytes_in + (int) $session->bytes_out;
        $price = (float) ($subscription->package?->price ?? 0);

        if ($capacity <= 0 || $price <= 0) {
            return null;
        }

        $sessionValue = $price * $bytes / $capacity;
        $platformPct = max(0, min(100, (float) AppSetting::get('cyber.commission_pct', 10)));
        $agentPct = max(0, min(100, (float) AppSetting::get('cyber.agent_commission_pct', 10)));

        $pool = $sessionValue * $platformPct / 100;
        $agentId = $this->fundingAgentId($subscription);
        $agentShare = $agentId !== null && ($platformPct + $agentPct) > 0
            ? $pool * $agentPct / ($platformPct + $agentPct)
            : 0.0;

        return [
            'network_id' => (int) $network->id,
            'bytes' => $bytes,
            'session_value' => round($sessionValue, 2),
            'commission_pool' => round($pool, 2),
            'agent_share' => round($agentShare, 2),
            'agent_id' => $agentId,
            'platform_net' => round($pool - $agentShare, 2),
            'owner_amount' => round($sessionValue - $pool, 2),
        ];
    }

    /**
     * Final settlement when a package window ends (expired or
     * exhausted). Books the immutable split onto the subscription row:
     *
     *   consumed_value = price × min(1, consumed/limit)
     *   pool           = consumed_value × commission_pct%
     *   agent          = pool share attributed to the funding topup's
     *                    agent (platform keeps it when unattributable)
     *   owner_net      = consumed_value − pool
     *   admin          = platform's pool share + (price − consumed_value)
     *                    — the unused remainder of an expired package
     *                    belongs to the platform, the owner only earns
     *                    on data actually consumed.
     *
     * Idempotent (settled_at), and also closes the subscriber's open
     * usage sessions so their earnings flip pending → payable.
     */
    public function settleSubscription(CyberSubscription $sub): void
    {
        if ($sub->settled_at !== null) {
            return;
        }

        $capacity = (int) $sub->data_limit_bytes;
        $price = (float) ($sub->package?->price ?? 0);

        $consumedValue = $capacity > 0 && $price > 0
            ? $price * min(1, $sub->consumed_bytes / $capacity)
            : 0.0;

        $platformPct = max(0, min(100, (float) AppSetting::get('cyber.commission_pct', 10)));
        $agentPct = max(0, min(100, (float) AppSetting::get('cyber.agent_commission_pct', 10)));

        $pool = $consumedValue * $platformPct / 100;
        $agentId = $this->fundingAgentId($sub);
        $agentShare = $agentId !== null && ($platformPct + $agentPct) > 0
            ? $pool * $agentPct / ($platformPct + $agentPct)
            : 0.0;
        $platformCommission = $pool - $agentShare;
        $unused = max(0.0, $price - $consumedValue);

        DB::transaction(function () use ($sub, $consumedValue, $pool, $agentShare, $platformCommission, $unused) {
            $sub->forceFill([
                'settled_owner' => round($consumedValue - $pool, 2),
                'settled_agent' => round($agentShare, 2),
                'settled_admin' => round($platformCommission + $unused, 2),
                'settled_at' => now(),
            ])->save();

            // Close every open usage session tied to this subscriber —
            // final attributeSession marks the earnings payable.
            CyberUsageSession::where('subscriber_id', $sub->subscriber_id)
                ->whereNull('ended_at')
                ->get()
                ->each(function (CyberUsageSession $session) use ($sub) {
                    $session->ended_at = now();
                    $session->save();
                    $this->attributeSession($session, $sub);
                });
        });
    }

    /**
     * Lazy expiry sweep — subs whose window closed but were never
     * flipped (no cron needed: called by pending()/earnings()/grant()).
     * Returns the number of subscriptions settled this pass.
     */
    public function sweepExpired(): int
    {
        $due = CyberSubscription::where('status', CyberSubscription::STATUS_ACTIVE)
            ->where(function ($q) {
                $q->where('ends_at', '<=', now())
                    ->orWhereColumn('consumed_bytes', '>=', 'data_limit_bytes');
            })
            ->get();

        foreach ($due as $sub) {
            $sub->status = $sub->consumed_bytes >= ($sub->data_limit_bytes ?? PHP_INT_MAX)
                ? CyberSubscription::STATUS_EXHAUSTED
                : CyberSubscription::STATUS_EXPIRED;
            $sub->ended_at ??= now();
            $sub->save();
            $this->settleSubscription($sub);
        }

        return $due->count();
    }

    /**
     * Totals behind the owner's «أرباحي» screen.
     *
     * @return array{pending: string, payable: string, paid: string, bytes: int}
     */
    public function ownerSummary(int $networkId): array
    {
        $base = fn () => CyberOwnerEarning::where('network_id', $networkId);

        return [
            'pending' => (string) $base()->where('status', CyberOwnerEarning::STATUS_PENDING)->sum('amount'),
            'payable' => (string) $base()->where('status', CyberOwnerEarning::STATUS_PAYABLE)
                ->whereNull('payout_request_id')->sum('amount'),
            'paid' => (string) $base()->where('status', CyberOwnerEarning::STATUS_PAID)->sum('amount'),
            'bytes' => (int) $base()->sum('bytes'),
        ];
    }

    /**
     * Open a manual payout request for the network's unattributed
     * payable earnings (cash/transfer settlement like the existing
     * billing flow). Links the covered earnings so a second request
     * cannot re-claim them while this one is in flight.
     */
    public function requestPayout(int $networkId, ?float $amount = null): CyberPayoutRequest
    {
        return DB::transaction(function () use ($networkId, $amount) {
            $payable = CyberOwnerEarning::where('network_id', $networkId)
                ->where('status', CyberOwnerEarning::STATUS_PAYABLE)
                ->whereNull('payout_request_id')
                ->lockForUpdate()
                ->get();

            $available = (float) $payable->sum('amount');
            $amount ??= $available;
            if ($amount <= 0 || $amount > $available) {
                throw new \InvalidArgumentException(
                    "Payout {$amount} exceeds payable balance {$available} for network {$networkId}"
                );
            }

            $payout = CyberPayoutRequest::create([
                'network_id' => $networkId,
                'amount' => $amount,
                'status' => CyberPayoutRequest::STATUS_PENDING,
            ]);

            // Link rows oldest-first until the requested amount is
            // covered; the remainder stays in the payable pool.
            $covered = 0.0;
            foreach ($payable as $earning) {
                if ($covered >= $amount) {
                    break;
                }
                $earning->payout_request_id = $payout->id;
                $earning->save();
                $covered += (float) $earning->amount;
            }

            return $payout;
        });
    }

    /**
     * Ops settlement of a payout request: 'paid' flips its linked
     * earnings to paid; 'rejected' (or 'approved') releases them back
     * to the payable pool. Returns the updated request.
     */
    public function resolvePayout(CyberPayoutRequest $payout, string $status, ?int $adminId = null, ?string $note = null): CyberPayoutRequest
    {
        return DB::transaction(function () use ($payout, $status, $adminId, $note) {
            $payout->fill([
                'status' => $status,
                'admin_note' => $note ?? $payout->admin_note,
                'processed_by' => $adminId,
                'processed_at' => now(),
            ])->save();

            $earnings = CyberOwnerEarning::where('payout_request_id', $payout->id)->get();
            foreach ($earnings as $earning) {
                if ($status === CyberPayoutRequest::STATUS_PAID) {
                    $earning->status = CyberOwnerEarning::STATUS_PAID;
                } else {
                    // Not paid out — release the rows so they can be
                    // claimed by a future request.
                    $earning->payout_request_id = null;
                }
                $earning->save();
            }

            return $payout;
        });
    }

    /**
     * The network a usage session belongs to: the stored link first,
     * then the NAS-Identifier mirror for rows ingested before the
     * network link resolved.
     */
    private function networkFor(CyberUsageSession $session): ?CyberNetwork
    {
        if ($session->network_id) {
            return CyberNetwork::find($session->network_id);
        }

        if ($session->nas_id) {
            return CyberNetwork::where('nas_identifier', $session->nas_id)->first();
        }

        return null;
    }

    /**
     * The subscription that funded this session: the subscriber's
     * window covering started_at; falls back to the most recent
     * subscription that began before the session ended.
     */
    private function subscriptionFor(CyberUsageSession $session): ?CyberSubscription
    {
        $covering = CyberSubscription::where('subscriber_id', $session->subscriber_id)
            ->when($session->started_at, fn ($q) => $q
                ->where('starts_at', '<=', $session->started_at)
                ->where('ends_at', '>=', $session->started_at))
            ->latest('id')
            ->first();

        if ($covering !== null) {
            return $covering;
        }

        return CyberSubscription::where('subscriber_id', $session->subscriber_id)
            ->when($session->ended_at ?? $session->last_interim_at ?? now(),
                fn ($q, $end) => $q->where('starts_at', '<=', $end))
            ->latest('id')
            ->first();
    }

    /**
     * The grocery agent who funded this subscription: agent_id of the
     * subscriber's latest completed top-up at or before the package
     * window opened (fallback: latest completed top-up overall).
     */
    private function fundingAgentId(CyberSubscription $subscription): ?int
    {
        $base = fn () => CyberTopup::where('subscriber_id', $subscription->subscriber_id)
            ->where('status', 'completed')
            ->whereNotNull('agent_id')
            ->latest('id');

        $topup = $base()->where('created_at', '<=', $subscription->starts_at)->first()
            ?? $base()->first();

        return $topup?->agent_id !== null ? (int) $topup->agent_id : null;
    }
}
