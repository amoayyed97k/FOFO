import 'package:flutter_test/flutter_test.dart';
import 'package:fofo/app_config.dart';

void main() {
  test('FOFO Supabase endpoint is configured', () {
    expect(AppConfig.supabaseUrl, startsWith('https://'));
    expect(AppConfig.supabasePublishableKey, startsWith('sb_publishable_'));
    expect(AppConfig.isConfigured, isTrue);
  });
}
