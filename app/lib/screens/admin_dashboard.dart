import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  Future<Map<String, dynamic>> load() async {
    final db = Supabase.instance.client;
    final topups = await db.from('topup_requests')
        .select('id,user_id,amount_coins,payment_reference,receipt_path,status,created_at')
        .eq('status', 'pending').order('created_at', ascending: false);
    final withdrawals = await db.from('withdrawal_requests')
        .select('id,user_id,amount_coins,payout_details,status,created_at')
        .eq('status', 'pending').order('created_at', ascending: false);
    final myProfile = await db.from('profiles').select('role').eq('id', db.auth.currentUser!.id).maybeSingle();
    final users = await db.from('profiles')
        .select('id,display_name,role,is_banned,created_at')
        .order('created_at', ascending: false).limit(100);
    return {
      'topups': List<Map<String, dynamic>>.from(topups),
      'withdrawals': List<Map<String, dynamic>>.from(withdrawals),
      'users': List<Map<String, dynamic>>.from(users),
      'my_role': myProfile?['role'] as String? ?? 'user',
    };
  }

  Future<void> process(String tableAction, String id, String action) async {
    try {
      final db = Supabase.instance.client;
      if (tableAction == 'topup') {
        await db.rpc(
          action == 'approve' ? 'approve_topup_request' : 'reject_topup_request',
          params: {'p_request_id': id},
        );
      } else {
        await db.rpc('process_withdrawal_request', params: {
          'p_request_id': id,
          'p_action': action,
        });
      }
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(action == 'approve'
            ? (tableAction == 'topup'
                ? 'تمت الموافقة وإضافة العملات'
                : 'تم تأكيد السحب وخصم العملات')
            : 'تم رفض الطلب'),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تنفيذ الإجراء: $e')),
        );
      }
    }
  }


  Future<void> setBan(String userId, bool banned) async {
    try {
      await Supabase.instance.client.rpc('admin_set_user_ban',
        params: {'p_user_id': userId, 'p_banned': banned});
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحديث حالة المستخدم: $e')));
    }
  }

  Future<void> setRole(String userId, String role) async {
    try {
      await Supabase.instance.client.rpc('admin_set_user_role',
        params: {'p_user_id': userId, 'p_role': role});
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تغيير الصلاحية: $e')));
    }
  }

  Widget userCard(Map<String, dynamic> user, bool superAdmin) {
    final id = user['id'] as String;
    final banned = user['is_banned'] == true;
    final role = user['role'] as String? ?? 'user';
    final status = banned ? 'محظور' : 'نشط';
    return Card(child: ListTile(
      leading: Icon(banned ? Icons.block : Icons.person),
      title: Text(user['display_name'] as String? ?? 'مستخدم'),
      subtitle: Text('الدور: $role • $status'),
      trailing: Wrap(children: [
        IconButton(
          tooltip: banned ? 'إلغاء الحظر' : 'حظر المستخدم',
          onPressed: () => setBan(id, !banned),
          icon: Icon(banned ? Icons.lock_open : Icons.block),
        ),
        if (superAdmin) PopupMenuButton<String>(
          tooltip: 'تغيير الصلاحية',
          onSelected: (value) => setRole(id, value),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'user', child: Text('مستخدم')),
            PopupMenuItem(value: 'moderator', child: Text('مشرف')),
            PopupMenuItem(value: 'admin', child: Text('مدير')),
            PopupMenuItem(value: 'super_admin', child: Text('مدير أعلى')),
          ],
        ),
      ]),
    ));
  }


  Future<void> addGift() async {
    final name = TextEditingController();
    final price = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('إضافة هدية'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الهدية')),
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'سعر العملات')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
      ],
    ));
    if (ok != true) { name.dispose(); price.dispose(); return; }
    try {
      await Supabase.instance.client.from('gifts').insert({
        'name': name.text.trim(), 'coin_price': int.parse(price.text.trim()), 'is_active': true,
      });
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر إضافة الهدية: $e')));
    } finally { name.dispose(); price.dispose(); }
  }

  Future<void> addVipPlan() async {
    final tier = ValueNotifier<String>('vip1');
    final price = TextEditingController();
    final days = TextEditingController(text: '30');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('إضافة باقة VIP'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        ValueListenableBuilder<String>(valueListenable: tier, builder: (_, value, __) =>
          DropdownButton<String>(value: value, isExpanded: true, items: const [
            DropdownMenuItem(value: 'vip1', child: Text('VIP 1')),
            DropdownMenuItem(value: 'vip2', child: Text('VIP 2')),
            DropdownMenuItem(value: 'vip3', child: Text('VIP 3')),
          ], onChanged: (v) { if (v != null) tier.value = v; })),
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر بالعملات')),
        TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة بالأيام')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
      ],
    ));
    if (ok != true) { tier.dispose(); price.dispose(); days.dispose(); return; }
    try {
      await Supabase.instance.client.from('vip_plans').upsert({
        'tier': tier.value, 'coin_price': int.parse(price.text.trim()),
        'duration_days': int.parse(days.text.trim()), 'is_active': true,
      }, onConflict: 'tier');
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر حفظ باقة VIP: $e')));
    } finally { tier.dispose(); price.dispose(); days.dispose(); }
  }

  Widget receiptPreview(String? path) {
    if (path == null || path.isEmpty) {
      return const Text('لم يتم إرفاق وصل التحويل');
    }
    return FutureBuilder<String>(
      future: Supabase.instance.client.storage
          .from('payment-receipts').createSignedUrl(path, 300),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: CircularProgressIndicator(),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return const Text('تعذر عرض صورة الوصل');
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(snapshot.data!, height: 180,
              width: double.infinity, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Text('تعذر تحميل صورة الوصل')),
        );
      },
    );
  }

  Widget actions(String type, String id) => Wrap(
    spacing: 8,
    children: [
      FilledButton.icon(
        onPressed: () => process(type, id, 'approve'),
        icon: const Icon(Icons.check),
        label: Text(type == 'topup' ? 'تأكيد الشحن' : 'تأكيد تنفيذ السحب'),
      ),
      OutlinedButton.icon(
        onPressed: () => process(type, id, 'reject'),
        icon: const Icon(Icons.close),
        label: const Text('رفض'),
      ),
    ],
  );

  Widget topupCard(Map<String, dynamic> item) {
    final id = item['id'] as String;
    return Card(child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${item['amount_coins']} عملة',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        Text('المستخدم: ${item['user_id']}'),
        Text('رقم العملية: ${item['payment_reference'] ?? 'غير متوفر'}'),
        const SizedBox(height: 10),
        receiptPreview(item['receipt_path'] as String?),
        const SizedBox(height: 10),
        actions('topup', id),
      ]),
    ));
  }

  Widget withdrawalCard(Map<String, dynamic> item) {
    final id = item['id'] as String;
    return Card(child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${item['amount_coins']} عملة',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        Text('المستخدم: ${item['user_id']}'),
        Text('بيانات الاستلام: ${item['payout_details'] ?? 'لا توجد تفاصيل'}'),
        const SizedBox(height: 10),
        const Text('لا تضغط تأكيد إلا بعد تنفيذ التحويل خارج التطبيق والتحقق منه.'),
        const SizedBox(height: 8),
        actions('withdrawal', id),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة FOFO')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: load(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text('تعذر تحميل الطلبات: ${snapshot.error}'),
          ));
        }
        final data = snapshot.data!;
        final superAdmin = data['my_role'] == 'super_admin';
        return RefreshIndicator(
          onRefresh: () async { setState(() {}); },
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('طلبات الشحن المعلقة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (data['topups']!.isEmpty) const Text('لا توجد طلبات شحن معلقة'),
            ...data['topups']!.map(topupCard),
            const SizedBox(height: 20),
            const Text('طلبات السحب المعلقة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (data['withdrawals']!.isEmpty) const Text('لا توجد طلبات سحب معلقة'),
            ...data['withdrawals']!.map(withdrawalCard),
            const SizedBox(height: 20),
            const Text('إدارة المتجر وVIP', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (superAdmin || data['my_role'] == 'admin') Wrap(spacing: 8, children: [
              OutlinedButton.icon(onPressed: addGift, icon: const Icon(Icons.card_giftcard), label: const Text('إضافة هدية')),
              OutlinedButton.icon(onPressed: addVipPlan, icon: const Icon(Icons.workspace_premium), label: const Text('إضافة باقة VIP')),
            ]),
            const SizedBox(height: 16),
            const Text('إدارة المستخدمين', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Text('الحظر وإلغاء الحظر متاحان للمدير. تغيير الأدوار للمدير الأعلى فقط.'),
            ...data['users']!.map((u) => userCard(u, superAdmin)),
            const SizedBox(height: 12),
            const Text('الشحن لا يضيف العملات إلا بعد التحقق من الوصل. تأكيد السحب يخصم العملات بعد تنفيذ التحويل خارج التطبيق.'),
          ]),
        );
      },
    ),
  );
}
