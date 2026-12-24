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

    // Vision fallbacks for the CyberNet ID-verification chain — each is
    // a separate free quota, so one provider's outage/rate-limit never
    // stalls registrations. Tried after OpenRouter, in order.
    'mistral' => [
        'base_url' => 'https://api.mistral.ai/v1',
        'keys_customer' => env('AI_MISTRAL_KEYS_CUSTOMER', ''),
        'keys_owner'    => env('AI_MISTRAL_KEYS_OWNER', ''),
    ],
    'sambanova' => [
        'base_url' => 'https://api.sambanova.ai/v1',
        'keys_customer' => env('AI_SAMBANOVA_KEYS_CUSTOMER', ''),
        'keys_owner'    => env('AI_SAMBANOVA_KEYS_OWNER', ''),
    ],
    'gemini' => [
        'base_url' => 'https://generativelanguage.googleapis.com/v1beta',
        'keys_customer' => env('AI_GEMINI_KEYS_CUSTOMER', ''),
        'keys_owner'    => env('AI_GEMINI_KEYS_OWNER', ''),
    ],

    // Per-provider vision model lists — tried in order per provider.
    // Verified against each account's live /models listing (2026-12):
    // the Groq key exposes no VLM right now, so its list stays empty;
    // Mistral needs the free «Experiment» tier activated in the console
    // before these answer (402 otherwise).
    'vision_models_groq' => [
    ],
    'vision_models_gemini' => [
        'gemini-2.5-flash',
        'gemini-2.5-flash-lite',
    ],
    'vision_models_mistral' => [
        'mistral-small-latest',
        'mistral-medium-latest',
    ],
    'vision_models_sambanova' => [
        'gemma-4-31B-it',
    ],

    'ocr' => [
        'base_url' => 'https://api.ocr.space/parse/image',
        'timeout'  => 25,
        'key_customer' => env('AI_OCR_KEY_CUSTOMER', ''),
        'key_owner'    => env('AI_OCR_KEY_OWNER', ''),
    ],

    'whisper_model' => env('AI_WHISPER_MODEL', 'whisper-large-v3-turbo'),
    'guard_model'   => env('AI_GUARD_MODEL', 'meta-llama/llama-prompt-guard-2-86m'),

    // Spoken replies — Google Gemini TTS (natural Arabic voices).
    // Gated by the ai.tts.enabled app_setting; keys per app channel.
    'tts' => [
        'base_url'  => 'https://generativelanguage.googleapis.com/v1beta/models',
        'model'     => env('AI_TTS_MODEL', 'gemini-2.5-flash-preview-tts'),
        'timeout'   => (int) env('AI_TTS_TIMEOUT', 12),
        // Spoken text is trimmed to this many chars to protect quota —
        // the model is prompted to keep `spoken` to 1-2 short sentences.
        'max_chars' => 800,
        'key_customer' => env('AI_TTS_KEY_CUSTOMER', ''),
        'key_owner'    => env('AI_TTS_KEY_OWNER', ''),
        // ElevenLabs fallback when Gemini quota/key is exhausted.
        'el_key'       => env('AI_TTS_EL_KEY', ''),
    ],

    // Receipt OCR vision chain (OpenRouter free tier) — admin-editable
    // via the ai.vision_models app_setting JSON, tried in order.
    'vision_models' => [
        'nvidia/nemotron-3.5-super-vl:free',
        'nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free',
        'google/gemma-4-31b-it:free',
        'google/gemma-4-26b-a4b-it:free',
    ],

];
