import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'rooms_screen.dart';
import 'admin_dashboard.dart';
import 'wallet_requests_screen.dart';
import 'feed_screen.dart';
import 'direct_messages_screen.dart';
import 'gifts_vip_screen.dart';
import 'coin_store_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int balance = 0;
  String name = 'FOFO';
  String role = 'user';
  bool loading = true;
  String? loadError;

  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    try {
      final db = Supabase.instance.client;
      final user = db.auth.currentUser;
      if (user == null) throw const AuthException('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      final profile = await db.from('profiles')
          .select('display_name,role').eq('id', user.id).maybeSingle();
      final wallet = await db.from('wallets')
          .select('coin_balance').eq('user_id', user.id).maybeSingle();
      if (mounted) {
        setState(() {
          name = profile?['display_name'] as String? ?? 'FOFO';
          role = profile?['role'] as String? ?? 'user';
          balance = (wallet?['coin_balance'] as num?)?.toInt() ?? 0;
        });
      }
    } catch (e) {
      if (mounted) setState(() => loadError = 'تعذر تحميل بيانات الحساب: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> signOut() async {
    await Supabase.instance.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('مرحباً $name'),
      actions: [IconButton(
        tooltip: 'تسجيل الخروج',
        onPressed: signOut,
        icon: const Icon(Icons.logout),
      )],
    ),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.all(18), children: [
        if (loadError != null) Card(child: ListTile(
          leading: const Icon(Icons.error_outline, color: Colors.red),
          title: Text(loadError!),
          trailing: IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.account_balance_wallet),
          title: const Text('محفظتي'),
          subtitle: Text(loading ? 'جارٍ التحميل...' : '$balance عملة'),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.add_shopping_cart),
          title: const Text('شراء العملات'),
          subtitle: const Text('شحن آمن عبر Google Play'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinStoreScreen())),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.swap_horiz),
          title: const Text('طلبات الشحن والسحب'),
          subtitle: const Text('إرسال طلب للمراجعة'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const WalletRequestsScreen())),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.dynamic_feed),
          title: const Text('المنشورات واللحظات'),
          subtitle: const Text('شارك منشوراتك وتفاعل مع الأعضاء'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const FeedScreen())),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.chat_bubble_outline),
          title: const Text('الرسائل الخاصة'),
          subtitle: const Text('ابدأ محادثة مع أعضاء FOFO'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const DirectMessagesScreen())),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.card_giftcard),
          title: const Text('الهدايا وعضوية VIP'),
          subtitle: const Text('الهدايا الافتراضية والعضويات'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const GiftsVipScreen())),
        )),
        if (role == 'admin' || role == 'super_admin') ...[
          const SizedBox(height: 12),
          Card(child: ListTile(
            leading: const Icon(Icons.admin_panel_settings),
            title: const Text('لوحة الإدارة'),
            subtitle: Text('الصلاحية: $role'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AdminDashboard())),
          )),
        ],
        const SizedBox(height: 12),
        Card(child: ListTile(
          leading: const Icon(Icons.mic),
          title: const Text('الغرف الصوتية'),
          subtitle: const Text('إنشاء واستعراض الغرف'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const RoomsScreen())),
        )),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text('المتجر يستخدم التحقق من مشتريات Google Play على الخادم.'),
        ),
      ]),
    ),
  );
}
