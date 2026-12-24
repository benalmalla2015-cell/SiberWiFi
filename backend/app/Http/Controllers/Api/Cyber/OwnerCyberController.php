<?php

namespace App\Http\Controllers\Api\Cyber;

use App\Http\Controllers\Controller;
use App\Models\CyberNetwork;
use App\Models\CyberOwnerEarning;
use App\Models\CyberRoamGrant;
use App\Models\CyberSubscription;
use App\Models\CyberUsageSession;
use App\Services\CyberSettlementService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/**
 * Owner-facing CyberNet endpoints (sanctum) — the network-owner app
 * calls these from its «أرباح سايبرنت» screen:
 *
 *   POST /cyber/networks              — join/register the router
 *   GET  /cyber/networks/{id}/earnings?from&to — withdrawable balance,
 *                                       period usage, per-SIM and
 *                                       per-package breakdown, live
 *                                       subscriber sessions
 *   POST /cyber/networks/{id}/payout  — manual payout request
 */
class OwnerCyberController extends Controller
{
    public function __construct(private readonly CyberSettlementService $settlement) {}

    /** Join a router to CyberNet — idempotent per (owner, nas_identifier). */
    public function register(Request $request): JsonResponse
    {
        $v = $request->validate([
            'name'           => 'required|string|max:120',
            'nas_identifier' => 'required|string|max:120',
            'api_host'       => 'nullable|string|max:190',
            'api_port'       => 'nullable|integer|min:1|max:65535',
        ]);

        $network = CyberNetwork::updateOrCreate(
            [
                'owner_user_id' => $request->user()->id,
                'nas_identifier' => $v['nas_identifier'],
            ],
            [
                'name' => $v['name'],
                'api_host' => $v['api_host'] ?? null,
                'api_port' => $v['api_port'] ?? 8728,
                'status' => 'active',
            ]
        );

        return response()->json([
            'success' => true,
            'id' => $network->id,
            'api_token' => config('cyber.roam.agent_token'),
            'status' => $network->status,
        ]);
    }

    /**
     * Earnings + usage stats for one owned network.
     * ?from=&to= (ISO datetimes) bound the report window; defaults cover
     * the last 30 days. Per-SIM rows and per-package totals land in the
     * same payload as the withdrawable balance.
     */
    public function earnings(Request $request, int $id): JsonResponse
    {
        $network = $this->ownedNetwork($request, $id);

        $this->settlement->sweepExpired();

        $from = $request->date('from') ?? now()->subDays(30)->startOfDay();
        $to = $request->date('to') ?? now()->endOfDay();

        $summary = $this->settlement->ownerSummary($network->id);

        $sessions = CyberUsageSession::where('network_id', $network->id)
            ->where(function ($q) use ($from, $to) {
                $q->whereBetween('started_at', [$from, $to])
                    ->orWhereBetween('last_interim_at', [$from, $to]);
            })
            ->with('subscriber:id,sim_no')
            ->orderByDesc('started_at')
            ->limit(300)
            ->get();

        // Earnings rows inside the window — usage_session → sub →
        // package gives the per-package rollup and the money column.
        $earnings = CyberOwnerEarning::where('network_id', $network->id)
            ->whereIn('usage_session_id', $sessions->pluck('id'))
            ->get()
            ->keyBy('usage_session_id');

        $perSim = [];
        $perPackage = [];
        foreach ($sessions as $s) {
            $sim = $s->subscriber?->sim_no ?? '—';
            $e = $earnings[$s->id] ?? null;
            $bytes = $s->total_bytes;
            $amount = (float) ($e?->amount ?? 0);

            $r = &$perSim[$sim];
            $r['sim'] = $sim;
            $r['bytes'] = ($r['bytes'] ?? 0) + $bytes;
            $r['amount'] = ($r['amount'] ?? 0) + $amount;
            $r['sessions'] = ($r['sessions'] ?? 0) + 1;

            $pkg = $this->packageNameFor($s);
            if ($pkg !== null) {
                $p = &$perPackage[$pkg];
                $p['package'] = $pkg;
                $p['bytes'] = ($p['bytes'] ?? 0) + $bytes;
                $p['amount'] = ($p['amount'] ?? 0) + $amount;
                $p['sessions'] = ($p['sessions'] ?? 0) + 1;
            }
        }

        $live = CyberRoamGrant::live()
            ->whereIn('client_ip', $sessions->whereNull('ended_at')->pluck('client_ip'))
            ->pluck('client_ip')
            ->unique()
            ->count();

        $sessionRows = $sessions->take(60)->map(fn ($s) => [
            'sim' => $s->subscriber?->sim_no ?? '—',
            'bytes' => $s->total_bytes,
            'nas_id' => $s->nas_id,
            'started_at' => $s->started_at?->toIso8601String(),
            'ended_at' => $s->ended_at?->toIso8601String(),
            'online' => $s->ended_at === null,
            'amount' => (float) ($earnings[$s->id]?->amount ?? 0),
            'status' => $s->ended_at === null ? 'live' : 'done',
        ])->values();

        return response()->json([
            'success' => true,
            'payable' => (int) round((float) $summary['payable']),
            'pending' => (float) $summary['pending'],
            'paid' => (float) $summary['paid'],
            'today_bytes' => $this->bytesSince($network->id, now()->startOfDay()),
            'week_bytes' => $this->bytesSince($network->id, now()->startOfWeek()),
            'online' => $live,
            'range' => [
                'from' => $from->toIso8601String(),
                'to' => $to->toIso8601String(),
                'bytes' => (int) $sessions->sum('total_bytes'),
                'amount' => round($perSim ? array_sum(array_column($perSim, 'amount')) : 0, 2),
            ],
            'per_sim' => array_values($perSim),
            'per_package' => array_values($perPackage),
            'sessions' => $sessionRows,
        ]);
    }

    /** Manual payout request against the payable pool. */
    public function payout(Request $request, int $id): JsonResponse
    {
        $network = $this->ownedNetwork($request, $id);
        $v = $request->validate(['amount' => 'required|numeric|min:1']);

        try {
            $payout = $this->settlement->requestPayout($network->id, (float) $v['amount']);
        } catch (\InvalidArgumentException $e) {
            return response()->json(['success' => false, 'message' => $e->getMessage()], 422);
        }

        return response()->json([
            'success' => true,
            'message' => 'تم استلام طلب السحب — تتم التسوية يدوياً عبر المنصة',
            'status' => $payout->status,
            'amount' => (float) $payout->amount,
        ]);
    }

    /* -------- internals -------- */

    private function ownedNetwork(Request $request, int $id): CyberNetwork
    {
        $network = CyberNetwork::findOrFail($id);
        abort_if($network->owner_user_id !== $request->user()->id, 403, 'not your network');

        return $network;
    }

    private function bytesSince(int $networkId, $since): int
    {
        return (int) CyberUsageSession::where('network_id', $networkId)
            ->where('last_interim_at', '>=', $since)
            ->sum(DB::raw('bytes_in + bytes_out'));
    }

    /** Package that funded a session — covering subscription snapshot. */
    private function packageNameFor(CyberUsageSession $session): ?string
    {
        static $cache = [];
        $key = $session->subscriber_id . ':' . ($session->started_at?->timestamp ?? 0);
        if (isset($cache[$key])) {
            return $cache[$key];
        }

        $sub = CyberSubscription::where('subscriber_id', $session->subscriber_id)
            ->when($session->started_at, fn ($q) => $q
                ->where('starts_at', '<=', $session->started_at)
                ->where('ends_at', '>=', $session->started_at))
            ->latest('id')
            ->with('package:id,name,name_ar')
            ->first();

        return $cache[$key] = $sub?->package?->name_ar ?? $sub?->package?->name;
    }
}
