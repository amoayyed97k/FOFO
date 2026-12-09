// Use only the public Supabase key in a mobile app. Never embed service_role.
class AppConfig {
  static const supabaseUrl = 'https://gzjtikaluqnohvzcthuq.supabase.co';
  static const supabasePublishableKey = 'sb_publishable_kELv8TPW5J0XTeByYKbxLA__TBbxeoo';
  static bool get isConfigured => supabaseUrl.startsWith('https://') && supabasePublishableKey.startsWith('sb_publishable_');
}
