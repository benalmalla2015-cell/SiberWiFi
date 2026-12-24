<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\Crypt;

/**
 * A network that joined CyberNet roaming (RG-0) — walled-garden +
 * RADIUS layer injected beside the owner's existing setup.
 *
 * `radius_secret_hash` and `api_password_enc` hold Crypt-encrypted
 * payloads; use setRadiusSecret()/setApiPassword() to write and the
 * radius_secret/api_password accessors to read. Never expose either
 * to the admin UI in plaintext — mask on display.
 */
class CyberNetwork extends Model
{
    public const STATUS_PENDING = 'pending';
    public const STATUS_ACTIVE = 'active';
    public const STATUS_SUSPENDED = 'suspended';

    protected $table = 'cyber_networks';

    protected $fillable = [
        'owner_user_id', 'name', 'nas_identifier', 'radius_secret_hash',
        'api_host', 'api_port', 'api_user', 'api_password_enc',
        'router_identity', 'status', 'commission_pct',
    ];

    protected $casts = [
        'api_port' => 'integer',
        'commission_pct' => 'decimal:2',
    ];

    protected $hidden = ['radius_secret_hash', 'api_password_enc'];

    public function owner()
    {
        return $this->belongsTo(User::class, 'owner_user_id');
    }

    public function usageSessions()
    {
        return $this->hasMany(CyberUsageSession::class, 'network_id');
    }

    public function earnings()
    {
        return $this->hasMany(CyberOwnerEarning::class, 'network_id');
    }

    public function payoutRequests()
    {
        return $this->hasMany(CyberPayoutRequest::class, 'network_id');
    }

    public function setRadiusSecret(string $plain): void
    {
        $this->radius_secret_hash = Crypt::encryptString($plain);
    }

    public function setApiPassword(string $plain): void
    {
        $this->api_password_enc = Crypt::encryptString($plain);
    }

    public function getRadiusSecretAttribute(): ?string
    {
        return $this->decryptOrNull($this->radius_secret_hash);
    }

    public function getApiPasswordAttribute(): ?string
    {
        return $this->decryptOrNull($this->api_password_enc);
    }

    /** Total bytes consumed on this network (in + out). */
    public function getTotalUsageBytesAttribute(): int
    {
        return (int) $this->usageSessions()
            ->selectRaw('COALESCE(SUM(bytes_in + bytes_out), 0) as t')
            ->value('t');
    }

    private function decryptOrNull(?string $payload): ?string
    {
        if ($payload === null || $payload === '') {
            return null;
        }

        try {
            return Crypt::decryptString($payload);
        } catch (\Throwable) {
            return null;
        }
    }
}
