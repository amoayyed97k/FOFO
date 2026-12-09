import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  Future<Map<String, List<Map<String, dynamic>>>> load() async {
    final db = Supabase.instance.client;
    final topups = await db.from('topup_requests')
        .select('id,user_id,amount_coins,payment_reference,status,created_at')
        .eq('status', 'pending').order('created_at', ascending: false);
    final withdrawals = await db.from('withdrawal_requests')
        .select('id,user_id,amount_coins,payout_details,status,created_at')
        .eq('status', 'pending').order('created_at', ascending: false);
    return {
      'topups': List<Map<String, dynamic>>.from(topups),
      'withdrawals': List<Map<String, dynamic>>.from(withdrawals),
    };
  }

  Widget requestCard(Map<String, dynamic> item, bool withdrawal) {
    final amount = item['amount_coins'] ?? 0;
    final user = item['user_id'] ?? '';
    final extra = withdrawal
        ? (item['payout_details']?.toString() ?? 'لا توجد تفاصيل')
        : (item['payment_reference']?.toString() ?? 'لا يوجد رقم مرجعي');
    return Card(
      child: ListTile(
        title: Text('$amount عملة'),
        subtitle: Text('المستخدم: $user\n$extra'),
        isThreeLine: true,
        trailing: const Chip(label: Text('قيد المراجعة')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة FOFO')),
    body: FutureBuilder<Map<String, List<Map<String, dynamic>>>>(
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
        return RefreshIndicator(
          onRefresh: () async => setState(() {}),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('طلبات الشحن المعلقة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              if (data['topups']!.isEmpty) const Text('لا توجد طلبات شحن معلقة'),
              ...data['topups']!.map((r) => requestCard(r, false)),
              const SizedBox(height: 20),
              const Text('طلبات السحب المعلقة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              if (data['withdrawals']!.isEmpty) const Text('لا توجد طلبات سحب معلقة'),
              ...data['withdrawals']!.map((r) => requestCard(r, true)),
              const SizedBox(height: 12),
              const Text('هذه لوحة مراجعة للطلبات فقط. لم يتم تفعيل الموافقة أو تحويل الأموال؛ يجب ربط إجراءات مالية آمنة على الخادم قبل تفعيلها.'),
            ],
          ),
        );
      },
    ),
  );
}
