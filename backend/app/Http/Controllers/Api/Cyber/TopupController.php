<?php

namespace App\Http\Controllers\Api\Cyber;

use App\Http\Controllers\Controller;
use App\Services\CyberBillingException;
use App\Services\CyberBillingService;
use Illuminate\Http\Request;

/**
 * POST /api/cyber/topup (CYB-04) — agent credits a subscriber by SIM
 * number; instant balance + FCM notification to the subscriber.
 */
class TopupController extends Controller
{
    public function store(Request $request, CyberBillingService $billing)
    {
        // 9-digit number — prefix-agnostic so legacy 74XXXXXXX and new
        // 1800XXXXX subscribers can both be charged.
        $data = $request->validate([
            'sim_no' => ['required', 'string', 'regex:/^\d{9}$/'],
            'amount' => ['required', 'numeric', 'min:1', 'max:1000000'],
            'package_id' => ['nullable', 'integer', 'exists:cyber_packages,id'],
            'idempotency_key' => ['required', 'string', 'max:120'],
        ]);

        try {
            $result = $billing->topup(
                (int) $request->user()->id,
                $data['sim_no'],
                (float) $data['amount'],
                $data['idempotency_key']
            );
        } catch (CyberBillingException $e) {
            return response()->json(['success' => false, 'message' => $e->getMessage()], $e->status);
        }

        $topup = $result['topup'];

        // «شحن وتفعيل»: a package was picked — credit already landed, so
        // activate it for the subscriber in the same request. Derived
        // idempotency key keeps a retried call from double-activating.
        $subscription = null;
        $activationError = null;
        if (! empty($data['package_id']) && ! $result['duplicate']) {
            try {
                $subscription = $billing->activate(
                    (int) $topup->subscriber_id,
                    (int) $data['package_id'],
                    $data['idempotency_key'] . ':act'
                );
            } catch (CyberBillingException $e) {
                $activationError = $e->getMessage();
            }
        }

        return response()->json([
            'success' => true,
            'data' => [
                'topup_id' => $topup->id,
                'sim_no' => $topup->sim_no,
                'amount' => (float) $topup->amount,
                'currency' => $topup->currency,
                'balance' => (float) $billing->walletFor((int) $topup->subscriber_id)->balance,
                'duplicate' => $result['duplicate'],
                'activated' => $subscription !== null,
                'activation_error' => $activationError,
                'subscription' => $subscription ? [
                    'package_id' => $subscription->package_id,
                    'ends_at' => $subscription->ends_at?->toIso8601String(),
                    'status' => $subscription->status,
                ] : null,
                'created_at' => $topup->created_at?->toIso8601String(),
            ],
        ]);
    }
}
