/// CyberNet client app (CYB-05) — build-time configuration.
///
/// The default base URL targets the local API served by
/// `testapp/tools/cyber_local_api.php --serve` and tunnelled to a USB
/// device with `adb reverse tcp:8090 tcp:8090`.
/// Override for LAN/staging builds:
///   flutter run --dart-define=CYBER_API_URL=https://staging.saiberwifi.net/api
class AppConfig {
  static const String appName = 'سايبر نت';
  static const String appVersion = '0.1.2';

  /// Mirrors pubspec's +N build number — the update check compares it
  /// against the server's version_code. Bump both together.
  static const int appBuild = 3;

  /// Identifies this app to shared middleware (same header the other
  /// saiberwifi apps send).
  static const String appType = 'cyber_client_app';

  static const String baseUrl = String.fromEnvironment(
    'CYBER_API_URL',
    defaultValue: 'https://staging.saiberwifi.net/api',
  );

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 20);

  /// SSID suggested by «تفعيل الشريحة» — matches the CYB-02 host template.
  static const String ssid = 'CyberNet';

  /// CyberNet numbers are 9 digits (new plan: 98XXXXXXX). The regex
  /// accepts any 9-digit number so legacy 1800XXXXX / 74XXXXXXX
  /// subscribers keep working — only NEW issuance uses the 98 scheme.
  static const String simPrefix = '98';
  static const int simLength = 9;
  static final RegExp simRegex = RegExp(r'^\d{9}$');

  /// Secure-storage keys for the agent session (CYB-07 screens share
  /// this app). Keyed under cyber.* to never collide with other apps'
  /// secure entries on the same device.
  static const String agentTokenKey = 'cyber.agent.token';
  static const String agentUserKey = 'cyber.agent.user';

  /// Pilot profile security. The CyberNet APs are WPA2-Enterprise
  /// (EAP-TLS), but certificate issuance is still a stub — until the
  /// identity endpoint returns a real cert the suggestion goes out as
  /// `open`. Flip to 'eap-tls' and feed identity/certs when CYB-01 lands.
  static const String wifiSecurity = 'open';

  // ---------- CYB-14 hardening (build-time secrets, never in repo) ----------

  /// Expected SHA-256 of the release signing certificate. Empty on dev
  /// builds — the gate then reports the actual digest without failing.
  static const String expectedSignatureSha256 = String.fromEnvironment(
    'CYBER_SIGN_SHA256',
    defaultValue: '',
  );

  /// Root/frida enforcement — release builds set it via
  /// --dart-define=CYBER_STRICT_TAMPER=true.
  static const bool strictTamperCheck = bool.fromEnvironment(
    'CYBER_STRICT_TAMPER',
    defaultValue: false,
  );

  /// Request-signing key for /cyber/* calls. Empty disables signing so
  /// dev builds keep working against local backends without the key.
  static const String hmacKey = String.fromEnvironment(
    'CYBER_HMAC_KEY',
    defaultValue: '',
  );

  /// Leaf-cert DER SHA-256 pin for the API host (empty = standard TLS).
  static const String tlsPin = String.fromEnvironment(
    'CYBER_TLS_PIN',
    defaultValue: '',
  );

  /// Firebase project «siber-net» — the cyber package IS registered in
  /// android/app/google-services.json (applied via the gms plugin), and
  /// we still initialise manually so the same options drive the FCM
  /// background isolate. The backend pushes via the siber-net service
  /// account in android/app/firebase/.
  static const String firebaseApiKey =
      'AIzaSyBznXQvzK_Sxs1CzNoL4SvjE_t8159fL6Q';
  static const String firebaseAppId =
      '1:951484906690:android:5a0f56de151350d6140f5b';
  static const String firebaseSenderId = '951484906690';
  static const String firebaseProjectId = 'siber-net';
}
