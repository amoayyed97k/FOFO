import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool create = false;
  bool busy = false;
  String? error;
  String? detail;
  String? notice;

  Future<void> submit() async {
    final address = email.text.trim();
    final secret = password.text;
    setState(() {
      error = null;
      detail = null;
      notice = null;
    });

    if (address.isEmpty || !address.contains('@')) {
      setState(() => error = 'يرجى إدخال بريد إلكتروني صحيح.');
      return;
    }
    if (secret.length < 6) {
      setState(() => error = 'كلمة المرور يجب أن تكون 6 أحرف على الأقل.');
      return;
    }

    setState(() => busy = true);
    try {
      final auth = Supabase.instance.client.auth;
      if (create) {
        final response = await auth.signUp(email: address, password: secret);
        if (response.session == null && mounted) {
          setState(() => notice =
              'تم إرسال طلب إنشاء الحساب. افحص بريدك الإلكتروني واضغط رابط التأكيد، ثم ارجع لتسجيل الدخول.');
        }
      } else {
        await auth.signInWithPassword(email: address, password: secret);
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          error = e.message;
          detail = 'رمز الخطأ: ${e.statusCode ?? 'غير متوفر'}';
        });
      }
    } catch (e, stack) {
      debugPrint('FOFO auth failure: $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        setState(() {
          error = 'تعذر إكمال الاتصال بخدمة الحسابات.';
          detail = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.diamond,
                      size: 68, color: Color(0xFFB58AF2)),
                  const Text('FOFO',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
                  Text(create ? 'إنشاء حساب' : 'تسجيل الدخول',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'البريد الإلكتروني',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => busy ? null : submit(),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, style: const TextStyle(color: Colors.red)),
                    if (detail != null)
                      SelectableText(detail!,
                          style: const TextStyle(
                              color: Colors.orange, fontSize: 12)),
                  ],
                  if (notice != null) ...[
                    const SizedBox(height: 12),
                    Text(notice!,
                        style: const TextStyle(color: Colors.green)),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(busy
                        ? 'يرجى الانتظار'
                        : create
                            ? 'إنشاء الحساب'
                            : 'دخول'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                              create = !create;
                              error = null;
                              detail = null;
                              notice = null;
                            }),
                    child: Text(create
                        ? 'لديك حساب؟ تسجيل الدخول'
                        : 'إنشاء حساب جديد'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
