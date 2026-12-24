<?php

/*
|--------------------------------------------------------------------------
| CyberNet module configuration — Track CYB
|--------------------------------------------------------------------------
| Central, additive-only settings for the digital-subscriber network.
| Read via config('cyber.*'). Nothing here alters core behaviour.
*/

return [

    /*
    | Master switch for the module (feature gate mirrors).
    */
    'enabled' => env('CYBER_ENABLED', true),

    /*
    | Subscriber numbering: 9 digits starting with the prefix
    | (1800XXXXX). sim_reserved_below is the floor of the auto-issuance
    | pool — every number under it (180000000…180000999) is reserved
    | for premium assignment and is never handed out randomly.
    */
    'sim_prefix' => env('CYBER_SIM_PREFIX', '98'),
    'sim_length' => env('CYBER_SIM_LENGTH', 9),
    'sim_reserved_below' => (int) env('CYBER_SIM_RESERVED_BELOW', 981000000),

    /*
    | Reserved premium numbers assigned by owner full name — when the
    | named subscriber registers, this number is issued to them.
    | Premium-looking numbers (repdigits, runs, round, repeating units,
    | palindromes) are never generated randomly — they live below
    | sim_reserved_below or are skipped by CyberSimService::isPremium.
    */
    'premium_owners' => [
        'مدحت رشاد سعيد عبدالله' => '980000000',
    ],

    /*
    | Registration document rules (CYB-03).
    */
    'min_name_parts' => 4,
    'id_types' => ['national_id', 'passport'],

    /*
    | When true, a registration is REJECTED if the vision chain cannot
    | verify the document (model outage/quota) — fail closed. When
    | false, an outage skips the check (availability-first).
    */
    'id_verify_strict' => (bool) env('CYBER_ID_VERIFY_STRICT', true),

    /*
    | Sideloaded APK release metadata — GET /api/cyber/app/latest reads
    | this. Bump version_code + fill apk_url on every published build;
    | force=true makes the client dialog non-dismissible.
    */
    'app_releases' => [
        'cyber_client_app' => [
            'version_name' => env('CYBER_APP_VERSION_NAME', '0.1.0'),
            'version_code' => (int) env('CYBER_APP_VERSION_CODE', 1),
            'apk_url'      => env('CYBER_APP_APK_URL', ''),
            'notes'        => env('CYBER_APP_NOTES', ''),
            'force'        => (bool) env('CYBER_APP_FORCE_UPDATE', false),
        ],
    ],

    /*
    | RADIUS integration (CYB-01/CYB-04). The backend talks to the
    | CyberNet engine over a private channel; CoA disconnects go out
    | to NAS clients on port 3799. Filled at deployment — safe defaults
    | keep the app fully functional before the VPS exists.
    */
    'radius' => [
        'host' => env('CYBER_RADIUS_HOST', '127.0.0.1'),
        'auth_port' => (int) env('CYBER_RADIUS_AUTH_PORT', 1812),
        'acct_port' => (int) env('CYBER_RADIUS_ACCT_PORT', 1813),
        'coa_port' => (int) env('CYBER_RADIUS_COA_PORT', 3799),
        'secret' => env('CYBER_RADIUS_SECRET', ''),
        'engine_url' => env('CYBER_ENGINE_URL', ''),
        'engine_token' => env('CYBER_ENGINE_TOKEN', ''),
    ],

    /*
    | Host revenue share defaults (CYB-11) — host / platform percent.
    */
    'host_share_percent' => (int) env('CYBER_HOST_SHARE', 65),

    /*
    | Agent commission on each top-up (CYB-07) — percent of the
    | topped-up amount credited to the agent's ledger.
    */
    'agent_commission_percent' => (float) env('CYBER_AGENT_COMMISSION', 5),

    /*
    | Pilot SSID presented to subscribers (CYB-02 host template).
    */
    'ssid' => env('CYBER_SSID', 'CyberNet'),

    /*
    | CYB-14 request signing. The Flutter release build carries
    | --dart-define=CYBER_HMAC_KEY; the same value goes in the server
    | env as CYBER_HMAC_KEY. Signatures bind method|path|ts|nonce|
    | sha256(body)|device_id with a ±300s replay window. Disabled
    | when the env key is absent (local dev/pilot).
    */
    'hmac' => [
        'enabled' => env('CYBER_HMAC_ENABLED', false),
        'key' => env('CYBER_HMAC_KEY', ''),
    ],

    /*
    | EAP-TLS provisioning (CYB-01/02 pilot): the device-bound certificate
    | endpoint serves bundles staged by ops under storage/app/{dir}
    | ({sim}.p12 + ca.crt); p12 export passwords follow the
    | issue-cert.sh convention "cyber{sim_no}". The real CYB-01 issuer
    | keeps the same contract once it lands.
    */
    'cert' => [
        'dir' => 'cyber/certs',
        'domain' => env('CYBER_RADIUS_DOMAIN', 'radius.cybernet.local'),
    ],

    /*
    | «سلفني» subscriber credit (CYB-06). default_limit seeds a
    | subscriber's cyber_credit_limits row on first use; ops may raise
    | it per subscriber directly on the row.
    */
    'credit' => [
        'default_limit' => (float) env('CYBER_CREDIT_LIMIT', 500),
    ],

    /*
    | Roam gate (CYB-RG2): the backend talks RouterOS API to the joined
    | network's MikroTik and toggles clients in/out of the `cyber-auth`
    | address-list. v0 = single lab gate configured here; the
    | cyber_networks table (session A) replaces this per-network.
    */
    'roam' => [
        'auth_list' => env('CYBER_ROAM_AUTH_LIST', 'cyber-auth'),
        'grant_ttl_sec' => (int) env('CYBER_ROAM_GRANT_TTL', 180),
        'agent_token' => env('CYBER_ROAM_AGENT_TOKEN', ''),
    ],
];
