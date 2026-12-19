class AppConfig {
  AppConfig._();

  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ozdjkgcyttdykdxlcfym.supabase.co',
  );

  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_z4hP2eL9XxvMQnkZU5raeg_k_q8KsIy',
  );

  static const authRedirectUrl =
      'com.qamvio.qamvio_rider://rider-login-callback';
  static String get supabaseSessionStorageKey =>
      'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';
}
