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
        .select('id,user_id,amount_coins,payment_reference,receipt_path,status,created_at')
        .eq('status', 'pending').order('created_at', ascending: false);
    final withdrawals = await db.from('withdrawal_requests')
        .select('id,user_id,amount_coins,payout_details,status,created_at')
        .eq('status', 'pending').order('created_at', ascending: false);
    return {
      'topups': List<Map<String, dynamic>>.from(topups),
      'withdrawals': List<Map<String, dynamic>>.from(withdrawals),
    };
  }

  Future<void> processTopup(String id, String action) async {
    try {
      await Supabase.instance.client.rpc(
        action == 'approve' ? 'approve_topup_request' : 'reject_topup_request',
        params: {'p_request_id': id},
      );
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(action == 'approve'
            ? 'تمت الموافقة وإضافة العملات'
            : 'تم رفض طلب الشحن')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تنفيذ الإجراء: $e')),
        );
      }
    }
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
          child: Image.network(
            snapshot.data!,
            height: 180,
            width: double.infinity,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Text('تعذر تحميل صورة الوصل'),
          ),
        );
      },
    );
  }

  Widget topupCard(Map<String, dynamic> item) {
    final id = item['id'] as String;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${item['amount_coins']} عملة',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            Text('المستخدم: ${item['user_id']}'),
            Text('رقم العملية: ${item['payment_reference'] ?? 'غير متوفر'}'),
            const SizedBox(height: 10),
            receiptPreview(item['receipt_path'] as String?),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => processTopup(id, 'approve'),
                  icon: const Icon(Icons.check),
                  label: const Text('تأكيد الشحن وإضافة العملات'),
                ),
                OutlinedButton.icon(
                  onPressed: () => processTopup(id, 'reject'),
                  icon: const Icon(Icons.close),
                  label: const Text('رفض'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget withdrawalCard(Map<String, dynamic> item) => Card(
    child: ListTile(
      title: Text('${item['amount_coins']} عملة'),
      subtitle: Text('المستخدم: ${item['user_id']}\n'
          '${item['payout_details'] ?? 'لا توجد تفاصيل'}'),
      isThreeLine: true,
      trailing: const Chip(label: Text('قيد المراجعة')),
    ),
  );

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
              const Text('طلبات الشحن المعلقة',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              if (data['topups']!.isEmpty) const Text('لا توجد طلبات شحن معلقة'),
              ...data['topups']!.map(topupCard),
              const SizedBox(height: 20),
              const Text('طلبات السحب المعلقة',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              if (data['withdrawals']!.isEmpty) const Text('لا توجد طلبات سحب معلقة'),
              ...data['withdrawals']!.map(withdrawalCard),
              const SizedBox(height: 12),
              const Text('تأكيد الشحن يضيف العملات عبر إجراء آمن في قاعدة البيانات ويسجل العملية في دفتر الحسابات. السحب ما زال للمراجعة اليدوية فقط ولا يحوّل الأموال تلقائياً.'),
            ],
          ),
        );
      },
    ),
  );
}
