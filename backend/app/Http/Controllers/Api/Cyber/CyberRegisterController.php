<?php

namespace App\Http\Controllers\Api\Cyber;

use App\Http\Controllers\Api\Cyber\Requests\CyberRegisterRequest;
use App\Http\Controllers\Controller;
use App\Models\CyberIdentity;
use App\Models\CyberSubscriber;
use App\Services\CyberIdVerifier;
use App\Services\CyberRegistrationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class CyberRegisterController extends Controller
{
    public function __construct(
        private CyberRegistrationService $registrations,
        private CyberIdVerifier $idVerifier,
    ) {}

    /**
     * POST /api/cyber/register — first-time client enrolment.
     * Issues the permanent 74XXXXXXX SIM number.
     */
    public function register(CyberRegisterRequest $request): JsonResponse
    {
        $verdict = $this->idVerifier->verify(
            $request->file('id_front_image'),
            $request->file('id_back_image'),
            (string) $request->validated('full_name'),
        );
        if (! $verdict['ok']) {
            return response()->json([
                'success' => false,
                'message' => 'فشل التحقق من الوثيقة — راجع الأخطاء وأعد المحاولة',
                'errors' => $verdict['errors'],
            ], 422);
        }

        $subscriber = $this->registrations->register(
            $request->validated(),
            $request->file('id_front_image'),
            $request->file('id_back_image'),
        );

        return response()->json([
            'success' => true,
            'message' => 'تم إنشاء حسابك الرقمي بنجاح — هذا رقم سايبر نت الخاص بك',
            'data' => [
                'sim_no' => $subscriber->sim_no,
                'full_name' => $subscriber->full_name,
                'status' => $subscriber->status,
            ],
        ], 201);
    }

    /**
     * POST /api/cyber/account/restore — «لدي حساب رقمي بالفعل».
     * Three-factor proof: the registered 4-part name + the SIM number +
     * the WhatsApp number must ALL match the same subscriber row before
     * this device is bound to the account again. Deliberately strict —
     * a wrong guess returns the same generic mismatch, leaking nothing
     * about which field failed.
     */
    public function restore(Request $request): JsonResponse
    {
        $v = $request->validate([
            'full_name'   => 'required|string|max:190',
            'sim_no'      => 'required|string|digits:9',
            'whatsapp_no' => 'required|string|max:20',
            'device_id'   => 'required|string|max:120',
        ]);

        $norm   = fn (string $s) => trim((string) preg_replace('/\s+/u', ' ', $s));
        $digits = fn (string $s) => preg_replace('/\D+/', '', $s);
        // Yemen numbers may be stored with/without the 967 country code —
        // compare on the last 9 digits.
        $sameWa = function (?string $a, ?string $b) use ($digits) {
            $a = $digits((string) $a);
            $b = $digits((string) $b);

            return $a !== '' && $b !== '' && strlen($a) >= 9 && strlen($b) >= 9
                && substr($a, -9) === substr($b, -9);
        };

        $subscriber = CyberSubscriber::where('sim_no', $v['sim_no'])->first();
        $matched = $subscriber !== null
            && $norm($subscriber->full_name) === $norm($v['full_name'])
            && $sameWa($subscriber->whatsapp_no, $v['whatsapp_no']);

        if (! $matched) {
            return response()->json([
                'success' => false,
                'message' => 'البيانات غير متطابقة — تأكد من الاسم الرباعي ورقم سايبر نت ورقم الواتساب كما سجّلتها',
            ], 422);
        }

        // Rebind this device — same open-binding rule as the session
        // gate: unknown device gets a fresh active identity, a revoked
        // one stays the hard reject.
        $identity = CyberIdentity::where('subscriber_id', $subscriber->id)
            ->where('device_id', $v['device_id'])
            ->first();
        if ($identity?->status === 'revoked') {
            return response()->json([
                'success' => false,
                'message' => 'هذا الجهاز محظور على هذا الحساب',
            ], 403);
        }
        if (! $identity) {
            CyberIdentity::create([
                'subscriber_id' => $subscriber->id,
                'device_id'     => $v['device_id'],
                'status'        => 'active',
            ]);
        } elseif ($identity->status !== 'active') {
            $identity->update(['status' => 'active']);
        }

        return response()->json([
            'success' => true,
            'message' => 'مرحباً بعودتك — تم استعادة حسابك الرقمي',
            'data' => [
                'sim_no'    => $subscriber->sim_no,
                'full_name' => $subscriber->full_name,
                'status'    => $subscriber->status,
            ],
        ]);
    }

    /**
     * GET /api/cyber/subscribers/{sim_no} — number lookup (agents, CYB-07).
     * Never exposes document file paths.
     */
    public function show(string $sim_no): JsonResponse
    {
        $subscriber = $this->registrations->findBySim($sim_no);

        if (! $subscriber) {
            return response()->json([
                'success' => false,
                'message' => 'رقم سايبر نت غير موجود',
            ], 404);
        }

        $billing = app(\App\Services\CyberBillingService::class);
        $subscription = $billing->activeSubscription((int) $subscriber->id);

        return response()->json([
            'success' => true,
            'data' => [
                'sim_no' => $subscriber->sim_no,
                'full_name' => $subscriber->full_name,
                'status' => $subscriber->status,
                'directorate_id' => $subscriber->directorate_id,
                'sub_directorate_id' => $subscriber->sub_directorate_id,
                'document_review' => $subscriber->documents->first()?->review_status,
                'identity_status' => $subscriber->identity?->status,
                'wallet_balance' => (float) $billing->walletFor((int) $subscriber->id)->balance,
                'active_package' => $subscription ? [
                    'name' => $subscription->package?->name,
                    'name_ar' => $subscription->package?->name_ar,
                    'ends_at' => $subscription->ends_at?->toIso8601String(),
                    'data_limit_bytes' => $subscription->data_limit_bytes,
                    'consumed_bytes' => $subscription->consumed_bytes,
                    'status' => $subscription->status,
                ] : null,
                'created_at' => $subscriber->created_at?->toIso8601String(),
            ],
        ]);
    }
}
