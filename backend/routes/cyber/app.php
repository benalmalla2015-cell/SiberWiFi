<?php

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

/*
|--------------------------------------------------------------------------
| App distribution — latest-release metadata (loaded by api_cyber.php)
|--------------------------------------------------------------------------
| GET /api/cyber/app/latest?app=cyber_client_app
| Public: the sideloaded APK checks this on launch; when the returned
| version_code is higher than the installed build the app shows the
| update dialog pointing at apk_url. Bump config('cyber.app_releases')
| on each published release.
*/

if (config('cyber.enabled', true)) {
    Route::get('app/latest', function (Request $request) {
        $app = (string) $request->query('app', 'cyber_client_app');
        $release = config("cyber.app_releases.$app");
        abort_unless(is_array($release), 404);

        return response()->json([
            'app'          => $app,
            'version_name' => (string) ($release['version_name'] ?? ''),
            'version_code' => (int) ($release['version_code'] ?? 0),
            'apk_url'      => (string) ($release['apk_url'] ?? ''),
            'notes'        => (string) ($release['notes'] ?? ''),
            'force'        => (bool) ($release['force'] ?? false),
        ]);
    })->middleware('throttle:60,1')->name('app.latest');

    // APK download — the shared host's docroot doesn't serve arbitrary
    // public/ files, so stream the release through Laravel itself.
    Route::get('app/download', function () {
        $path = storage_path('app/releases/cyber_client_app-latest.apk');
        abort_unless(is_file($path), 404);

        return response()->download(
            $path,
            'cyber_client_app-latest.apk',
            ['Content-Type' => 'application/vnd.android.package-archive'],
        );
    })->middleware('throttle:30,1')->name('app.download');
}
