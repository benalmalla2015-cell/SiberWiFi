<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class CyberRoamGrant extends Model
{
    protected $table = 'cyber_roam_grants';

    protected $fillable = [
        'nas_id', 'sim_no', 'device_id', 'client_ip',
        'expires_at', 'applied_at', 'revoked_at',
    ];

    protected $casts = [
        'expires_at' => 'datetime',
        'applied_at' => 'datetime',
        'revoked_at' => 'datetime',
    ];

    public function scopeLive($q)
    {
        return $q->whereNull('revoked_at')->where('expires_at', '>', now());
    }
}
