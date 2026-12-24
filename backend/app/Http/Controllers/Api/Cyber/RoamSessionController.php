<?php

namespace App\Http\Controllers\Api\Cyber;

use App\Http\Controllers\Controller;
use App\Models\CyberIdentity;
use App\Models\CyberNetwork;
use App\Models\CyberRoamGrant;
use App\Models\CyberSubscriber;
use App\Models\CyberSubscription;
use App\Models\CyberUsageSession;
use App\Services\CyberBillingService;
use App\Services\CyberSettlementService;
use Illuminate\Http\Request;

/*
|--------------------------------------------------------------------------
| CyberNet Roam session gate — CYB-RG2 (pull model)
|--------------------------------------------------------------------------
| Phone app → POST /cyber/session/connect (reachable inside the walled
| garden). If the SIM holds an active package we queue a grant row.
| A network agent (router scheduler / edge relay on the owner LAN)
| pulls GET /cyber/roam/pending and applies IPs to the MikroTik
| `cyber-auth` address-list — outbound only, works behind any NAT.
*/
class RoamSessionController extends Controller
{
    /*
     * Subscriber-chosen speed caps → MikroTik queue max-limit
     * (upload/download, symmetric). null = uncapped («5G قصوى»).
     */
    private const TIER_RATES = [
        '2g' => '512k/512k',
        '3g' => '4M/4M',
        '4g' => '16M/16M',
        '5g' => null,
    ];

    public function __construct(
        private readonly CyberBillingService $billing,
        private readonly CyberSettlementService $settlement,
    ) {}

    /* -------- client (phone) facing -------- */

    public function connect(Request $request)
    {
        return $this->grant($request);
    }

    public function heartbeat(Request $request)
    {
        return $this->grant($request);
    }

    public function disconnect(Request $request)
    {
        $v = $request->validate([
            'sim_no'    => 'required|string|size:9',
            'device_id' => 'required|string|max:64',
            'client_ip' => 'required|ip',
        ]);

        CyberRoamGrant::where('client_ip', $v['client_ip'])
            ->whereNull('revoked_at')
            ->update(['revoked_at' => now()]);

        return response()->json(['success' => true, 'granted' => false]);
    }

    /**
     * POST /cyber/session/speed — subscriber picks a speed cap
     * (2g/3g/4g/5g chips). Stored on the device identity; the
     * roam-pull translates it into a per-IP simple queue.
     */
    public function speed(Request $request)
    {
        $v = $request->validate([
            'sim_no'    => 'required|string|size:9',
            'device_id' => 'required|string|max:64',
            'tier'      => 'required|string|in:2g,3g,4g,5g',
        ]);

        $subscriber = $this->resolveSubscriber($v['sim_no'], $v['device_id']);
        if (!$subscriber) {
            return response()->json(['success' => false, 'error' => 'sim_not_found'], 404);
        }

        $identity = CyberIdentity::where('subscriber_id', $subscriber->id)
            ->where('device_id', $v['device_id'])
            ->where('status', '!=', 'revoked')
            ->first();
        if (!$identity) {
            return response()->json(['success' => false, 'error' => 'device_not_bound'], 403);
        }

        $identity->update(['speed_tier' => $v['tier']]);

        return response()->json(['success' => true, 'tier' => $v['tier']]);
    }

    /* -------- agent (edge/router) facing -------- */

    /** GET /cyber/roam/pending — token-gated pull for the network agent. */
    public function pending(Request $request)
    {
        $tok = $request->header('X-Roam-Token') ?: $request->query('token');
        if ($tok !== config('cyber.roam.agent_token')) {
            return response()->json(['success' => false], 403);
        }
        $this->settlement->sweepExpired();
        $nas = $request->query('nas', 'lab');
        $grants = CyberRoamGrant::live()
            ->where('nas_id', $nas)
            ->get(['client_ip', 'expires_at']);

        $ttl = (int) config('cyber.roam.grant_ttl_sec', 180);
        if ($request->query('format') === 'txt') {
            $body = 'ttl=' . $ttl . "\n";
            foreach ($grants as $g) { $body .= $g->client_ip . "\n"; }
            return response($body, 200, ['Content-Type' => 'text/plain']);
        }

        // RouterOS-importable script — the router fetches this to a file
        // and /import runs it: each granted IP lands in cyber-auth with
        // a self-expiring timeout (idempotent, no manual sync needed).
        if ($request->query('format') === 'rsc') {
            $tiers = CyberIdentity::whereIn(
                'device_id',
                $grants->pluck('device_id')->filter()->unique()->values()
            )->pluck('speed_tier', 'device_id');

            $body = "# cyber-pull sync\n";
            foreach ($grants as $g) {
                $body .= ':do {/ip firewall address-list remove [find list=cyber-auth address=' . $g->client_ip . ']} on-error={}' . "\n"
                    . '/ip firewall address-list add list=cyber-auth address=' . $g->client_ip
                    . ' timeout=' . $ttl . 's comment=cyber:pull' . "\n";
                // Every granted IP gets a cyber-<ip> simple queue — its
                // byte counters feed /cyber/roam/usage (consumed_bytes ←
                // real traffic) even when the subscriber runs uncapped;
                // capped tiers add max-limit on top.
                $rate = self::TIER_RATES[$tiers[$g->device_id] ?? '5g'] ?? null;
                $body .= ':do {/queue simple remove [find name=cyber-' . $g->client_ip . ']} on-error={}' . "\n"
                    . '/queue simple add name=cyber-' . $g->client_ip
                    . ' target=' . $g->client_ip . '/32'
                    . ($rate !== null ? ' max-limit=' . $rate : '')
                    . ' comment=cyber:speed' . "\n";
            }
            return response($body, 200, ['Content-Type' => 'text/plain']);
        }

        return response()->json([
            'success' => true,
            'ttl_sec' => (int) config('cyber.roam.grant_ttl_sec', 180),
            'grants'  => $grants,
        ]);
    }

    /** POST /cyber/roam/ack — agent confirms applied IPs (optional telemetry). */
    public function ack(Request $request)
    {
        if ($request->header('X-Roam-Token') !== config('cyber.roam.agent_token')) {
            return response()->json(['success' => false], 403);
        }
        $v = $request->validate(['ips' => 'required|array', 'ips.*' => 'ip']);
        CyberRoamGrant::live()
            ->whereIn('client_ip', $v['ips'])
            ->whereNull('applied_at')
            ->update(['applied_at' => now()]);
        return response()->json(['success' => true]);
    }

    /* -------- internals -------- */

    private function grant(Request $request)
    {
        $v = $request->validate([
            'sim_no'    => 'required|string|size:9',
            'device_id' => 'required|string|max:64',
            'client_ip' => 'required|ip',
        ]);

        $subscriber = $this->resolveSubscriber($v['sim_no'], $v['device_id']);
        if (!$subscriber) {
            return response()->json(['success' => false, 'granted' => false, 'error' => 'sim_not_found'], 404);
        }

        // Open device binding: any device may hold the SIM — the first
        // connect from an unknown device binds it (restore-after-loss
        // flow). Revoked identities stay the only hard reject.
        $identity = CyberIdentity::where('subscriber_id', $subscriber->id)
            ->where('device_id', $v['device_id'])
            ->first();
        if ($identity?->status === 'revoked') {
            return response()->json(['success' => false, 'granted' => false, 'error' => 'device_not_bound'], 403);
        }
        if (!$identity) {
            CyberIdentity::create([
                'subscriber_id' => $subscriber->id,
                'device_id' => $v['device_id'],
                'status' => 'active',
            ]);
        } elseif ($identity->status !== 'active') {
            $identity->update(['status' => 'active']);
        }

        $sub = CyberSubscription::where('subscriber_id', $subscriber->id)
            ->where('status', 'active')
            ->where('ends_at', '>', now())
            ->whereColumn('consumed_bytes', '<', 'data_limit_bytes')
            ->latest('ends_at')
            ->first();
        if (!$sub) {
            return response()->json([
                'success' => true, 'granted' => false, 'error' => 'no_active_package',
            ]);
        }

        $this->maybeNotifyLowQuota($subscriber, $sub);

        $ttl = (int) config('cyber.roam.grant_ttl_sec', 180);
        CyberRoamGrant::updateOrCreate(
            ['client_ip' => $v['client_ip'], 'revoked_at' => null],
            [
                'nas_id'    => 'lab',
                'sim_no'    => $v['sim_no'],
                'device_id' => $v['device_id'],
                'expires_at' => now()->addSeconds($ttl),
            ]
        );

        return response()->json([
            'success' => true,
            'granted' => true,
            'ttl_sec' => $ttl,
            'sim_no'  => $subscriber->sim_no,
            'plan'    => $sub->package?->name,
            'ends_at' => $sub->ends_at?->toIso8601String(),
        ]);
    }

    /**
     * POST /cyber/roam/usage — token-gated usage feed. The router-side
     * pull script reads per-IP byte counters (queue simple) and reports
     * DELTAS; each delta lands on the SIM's live subscription and can
     * trip the low-quota push / mark the sub exhausted.
     * Body: {entries: [{client_ip, bytes}]}
     */
    public function usage(Request $request)
    {
        if ($request->header('X-Roam-Token') !== config('cyber.roam.agent_token')) {
            return response()->json(['success' => false], 403);
        }
        $v = $request->validate([
            'entries'         => 'required|array|max:200',
            'entries.*.client_ip' => 'required|ip',
            'entries.*.bytes' => 'required|integer|min:0',
        ]);

        $this->settlement->sweepExpired();

        $updated = 0;
        foreach ($v['entries'] as $e) {
            if ($e['bytes'] === 0) continue;
            $grant = CyberRoamGrant::where('client_ip', $e['client_ip'])
                ->latest('id')->first();
            if (!$grant?->sim_no) continue;
            $subscriber = CyberSubscriber::where('sim_no', $grant->sim_no)->first();
            if (!$subscriber) continue;
            $sub = CyberSubscription::where('subscriber_id', $subscriber->id)
                ->where('status', 'active')->latest('ends_at')->first();
            if (!$sub) continue;

            $sub->increment('consumed_bytes', (int) $e['bytes']);
            $sub->refresh();

            // Book the delta into the roaming usage ledger — this is
            // what prices the owner's earnings for roam traffic.
            $session = CyberUsageSession::where('subscriber_id', $subscriber->id)
                ->where('client_ip', $e['client_ip'])
                ->whereNull('ended_at')
                ->first();
            if ($session === null) {
                $session = CyberUsageSession::create([
                    'subscriber_id' => $subscriber->id,
                    'network_id' => $this->networkForGrant($grant)?->id,
                    'nas_id' => $grant->nas_id,
                    'client_ip' => $e['client_ip'],
                    'started_at' => $grant->created_at ?? now(),
                ]);
            }
            $session->increment('bytes_out', (int) $e['bytes']);
            $session->last_interim_at = now();
            $session->save();
            $this->settlement->attributeSession($session->refresh(), $sub);

            if ($sub->is_due) {
                $sub->status = $sub->consumed_bytes >= ($sub->data_limit_bytes ?? PHP_INT_MAX)
                    ? CyberSubscription::STATUS_EXHAUSTED
                    : CyberSubscription::STATUS_EXPIRED;
                $sub->ended_at = now();
                $sub->save();
                $this->settlement->settleSubscription($sub);
                // Stop granting on the very next heartbeat.
            } else {
                $this->maybeNotifyLowQuota($subscriber, $sub);
            }
            $updated++;
        }

        return response()->json(['success' => true, 'updated' => $updated]);
    }

    /* -------- shared internals -------- */

    /**
     * Map a roam grant's nas_id to a joined network — nas_identifier
     * match first, then the (single) active network as the lab
     * fallback since the pull agent reports nas=lab.
     */
    private function networkForGrant(CyberRoamGrant $grant): ?CyberNetwork
    {
        return CyberNetwork::where('nas_identifier', $grant->nas_id)->first()
            ?? CyberNetwork::where('status', 'active')->latest('id')->first();
    }

    /**
     * sim_no primary, renumbered-account fallback: a stale client keeps
     * sending the old sim_no — the newest non-revoked identity bound to
     * this device identifies the subscriber currently on the phone.
     */
    private function resolveSubscriber(string $simNo, string $deviceId): ?CyberSubscriber
    {
        $subscriber = CyberSubscriber::where('sim_no', $simNo)->first();
        if (!$subscriber) {
            $subscriber = CyberIdentity::where('device_id', $deviceId)
                ->where('status', '!=', 'revoked')
                ->latest('id')
                ->first()?->subscriber;
        }
        return $subscriber;
    }

    /**
     * «10% remaining» marketing push — fires once per subscription
     * (low_quota_notified_at) whenever a heartbeat sees the quota nearly
     * gone. consumed_bytes is fed by RADIUS accounting; stays silent
     * while that stream hasn't reported yet.
     */
    private function maybeNotifyLowQuota(CyberSubscriber $subscriber, CyberSubscription $sub): void
    {
        if (!$sub->data_limit_bytes || $sub->low_quota_notified_at !== null) {
            return;
        }
        $remaining = max(0, $sub->data_limit_bytes - $sub->consumed_bytes);
        if ($remaining > $sub->data_limit_bytes * 0.10) {
            return;
        }

        $sub->low_quota_notified_at = now();
        $sub->save();

        $pct = max(1, (int) round($remaining / $sub->data_limit_bytes * 100));
        $pkg = $sub->package?->name_ar ?? $sub->package?->name ?? 'باقتك';
        try {
            $this->billing->notifySubscriber(
                $subscriber,
                'باقتك أوشكت على الانتهاء ⚡',
                "تبقّى {$pct}% فقط من {$pkg}! جدّد الآن بضغطة واحدة واستمتع بإنترنت سايبر نت بلا انقطاع — باقات وعروض خاصة بانتظارك.",
                ['type' => 'low_quota', 'subscription_id' => $sub->id, 'remaining_bytes' => $remaining],
            );
        } catch (\Throwable $e) {
            // Push infra outage must never break the session grant.
        }
    }
}
