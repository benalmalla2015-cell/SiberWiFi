<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * Owner earnings ledger (RG-0/RG-6) — one row per attributed usage
 * session. `amount` is the owner's net share after the platform
 * commission snapshot; status pending → payable → paid, and
 * `payout_request_id` ties settled rows to their payout.
 */
class CyberOwnerEarning extends Model
{
    public const STATUS_PENDING = 'pending';
    public const STATUS_PAYABLE = 'payable';
    public const STATUS_PAID = 'paid';

    protected $table = 'cyber_owner_earnings';

    protected $fillable = [
        'network_id', 'usage_session_id', 'payout_request_id',
        'bytes', 'amount', 'currency', 'status',
    ];

    protected $casts = [
        'bytes' => 'integer',
        'amount' => 'decimal:2',
    ];

    public function network()
    {
        return $this->belongsTo(CyberNetwork::class, 'network_id');
    }

    public function usageSession()
    {
        return $this->belongsTo(CyberUsageSession::class, 'usage_session_id');
    }

    public function payoutRequest()
    {
        return $this->belongsTo(CyberPayoutRequest::class, 'payout_request_id');
    }
}
