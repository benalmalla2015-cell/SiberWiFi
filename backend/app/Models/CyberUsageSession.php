<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * One device's session on a joined network (RG-0), fed by RADIUS
 * accounting start/interim/stop. `nas_id` mirrors the router's
 * NAS-Identifier for attribution independent of the networks table.
 */
class CyberUsageSession extends Model
{
    protected $table = 'cyber_usage_sessions';

    protected $fillable = [
        'subscriber_id', 'network_id', 'nas_id',
        'client_ip', 'client_mac',
        'bytes_in', 'bytes_out',
        'started_at', 'ended_at', 'last_interim_at',
    ];

    protected $casts = [
        'bytes_in' => 'integer',
        'bytes_out' => 'integer',
        'started_at' => 'datetime',
        'ended_at' => 'datetime',
        'last_interim_at' => 'datetime',
    ];

    public function subscriber()
    {
        return $this->belongsTo(CyberSubscriber::class, 'subscriber_id');
    }

    public function network()
    {
        return $this->belongsTo(CyberNetwork::class, 'network_id');
    }

    public function getTotalBytesAttribute(): int
    {
        return (int) $this->bytes_in + (int) $this->bytes_out;
    }

    public function getIsOpenAttribute(): bool
    {
        return $this->ended_at === null;
    }
}
