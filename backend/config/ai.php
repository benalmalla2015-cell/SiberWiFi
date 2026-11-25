<?php

/*
|--------------------------------------------------------------------------
| AI features — Cyber Assistant (text + voice) & receipt OCR
|--------------------------------------------------------------------------
| All values here are DEFAULTS. Runtime behaviour is governed by the
| ai.* rows in app_settings (admin-editable, no deploy needed).
| API keys live in .env / encrypted app_settings — never in the apps.
*/

return [

    'groq' => [
        'base_url' => 'https://api.groq.com/openai/v1',
        'timeout'  => 20,
        // env fallback when app_settings rows are absent — comma separated
        'keys_customer' => env('AI_GROQ_KEYS_CUSTOMER', ''),
        'keys_owner'    => env('AI_GROQ_KEYS_OWNER', ''),
    ],

    'openrouter' => [
        'base_url' => 'https://openrouter.ai/api/v1',
        'timeout'  => 20,
        'keys_customer' => env('AI_OPENROUTER_KEYS_CUSTOMER', ''),
        'keys_owner'    => env('AI_OPENROUTER_KEYS_OWNER', ''),
    ],

    'ocr' => [
        'base_url' => 'https://api.ocr.space/parse/image',
        'timeout'  => 25,
        'key_customer' => env('AI_OCR_KEY_CUSTOMER', ''),
        'key_owner'    => env('AI_OCR_KEY_OWNER', ''),
    ],

    'whisper_model' => env('AI_WHISPER_MODEL', 'whisper-large-v3-turbo'),
    'guard_model'   => env('AI_GUARD_MODEL', 'meta-llama/llama-prompt-guard-2-86m'),

    // Receipt OCR vision chain (OpenRouter free tier) — admin-editable
    // via the ai.vision_models app_setting JSON, tried in order.
    'vision_models' => [
        'nvidia/nemotron-3.5-super-vl:free',
        'google/gemma-4-31b-it:free',
        'google/gemma-4-26b-a4b-it:free',
    ],

];
