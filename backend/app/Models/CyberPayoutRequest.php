<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * Owner withdrawal request (RG-0/RG-6) — manual settlement over
 * cash/transfer like the existing billing flow:
 * pending → approved → paid, or rejected with `admin_note`.
 */
class CyberPayoutRequest extends Model
{
    public const STATUS_PENDING = 'pending';
    public const STATUS_APPROVED = 'approved';
    public const STATUS_PAID = 'paid';
    public const STATUS_REJECTED = 'rejected';

    protected $table = 'cyber_payout_requests';

    protected $fillable = [
        'network_id', 'amount', 'status', 'admin_note',
        'processed_by', 'processed_at',
    ];

    protected $casts = [
        'amount' => 'decimal:2',
        'processed_at' => 'datetime',
    ];

    public function network()
    {
        return $this->belongsTo(CyberNetwork::class, 'network_id');
    }

    public function processor()
    {
        return $this->belongsTo(User::class, 'processed_by');
    }

    public function earnings()
    {
        return $this->hasMany(CyberOwnerEarning::class, 'payout_request_id');
    }

    public function scopePending($query)
    {
        return $query->where('status', self::STATUS_PENDING);
    }
}
