<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class AiRateUsage extends Model
{
    protected $table = 'ai_rate_usage';

    protected $fillable = [
        'user_id', 'date', 'chat_count', 'voice_count', 'ocr_count', 'persona_index',
    ];

    protected $casts = [
        'date' => 'date',
    ];

    public static function today(int $userId, int $personaIndex): self
    {
        return static::firstOrCreate(
            ['user_id' => $userId, 'date' => today()->toDateString()],
            ['persona_index' => $personaIndex]
        );
    }
}
