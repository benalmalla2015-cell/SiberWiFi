<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class AiMessage extends Model
{
    protected $fillable = [
        'user_id', 'persona_name', 'direction', 'kind', 'model',
        'content', 'input_tokens', 'output_tokens',
    ];
}
