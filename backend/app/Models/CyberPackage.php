<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * A sellable CyberNet package (CYB-04): duration + data quota + YER
 * price + optional Mikrotik-Rate-Limit override.
 *
 * `duration_hours` (RG-5) is the real duration source when set;
 * `duration_days` stays synced (ceil) for the API contract and any
 * legacy consumer. `data_limit_gb` carries MB-granularity quotas at
 * decimal(12,6) precision (400MB = 0.390625).
 */
class CyberPackage extends Model
{
    protected $table = 'cyber_packages';

    protected $fillable = [
        'name', 'name_ar', 'duration_days', 'duration_hours', 'data_limit_gb',
        'price', 'rate_limit', 'is_active', 'sort_order',
    ];

    protected $casts = [
        'data_limit_gb' => 'decimal:6',
        'price' => 'decimal:2',
        'duration_days' => 'integer',
        'duration_hours' => 'integer',
        'is_active' => 'boolean',
    ];

    public function scopeActive($query)
    {
        return $query->where('is_active', true)->orderBy('sort_order');
    }

    public function subscriptions()
    {
        return $this->hasMany(CyberSubscription::class, 'package_id');
    }

    /** Real validity length in hours (sub-day packages included). */
    public function getEffectiveDurationHoursAttribute(): int
    {
        if ($this->duration_hours) {
            return (int) $this->duration_hours;
        }

        return max(1, (int) $this->duration_days * 24);
    }

    public function getDataLimitBytesAttribute(): ?int
    {
        if ($this->data_limit_gb === null) {
            return null;
        }

        return (int) round(((float) $this->data_limit_gb) * 1024 * 1024 * 1024);
    }

    /** Friendly quota label: "400 ميجا" / "3 جيجا" / "بلا حد". */
    public function getQuotaLabelAttribute(): string
    {
        if ($this->data_limit_gb === null) {
            return 'بلا حد';
        }

        $gb = (float) $this->data_limit_gb;

        return $gb < 1
            ? $this->trimNumber($gb * 1024) . ' MB'
            : $this->trimNumber($gb) . ' GB';
    }

    /** Friendly duration label: "24 ساعة" / "7 أيام". */
    public function getDurationLabelAttribute(): string
    {
        $hours = $this->effective_duration_hours;

        return $hours % 24 === 0
            ? $this->trimNumber($hours / 24) . ' يوم'
            : $this->trimNumber($hours) . ' ساعة';
    }

    private function trimNumber(float $n): string
    {
        return rtrim(rtrim(number_format($n, 2, '.', ''), '0'), '.');
    }
}
