import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

class FofoApp extends StatelessWidget {
  const FofoApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FOFO', debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF9A6BE8), brightness: Brightness.dark),
      scaffoldBackgroundColor: const Color(0xFF100D18)),
    home: AppConfig.isConfigured && Supabase.instance.isInitialized ? const AuthGate() : const Scaffold(body: Center(child: Text('FOFO — إعداد الاتصال مطلوب'))),
  );
}
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: Supabase.instance.client.auth.onAuthStateChange,
    builder: (context, snapshot) => Supabase.instance.client.auth.currentSession == null ? const AuthScreen() : const HomeScreen());
}
