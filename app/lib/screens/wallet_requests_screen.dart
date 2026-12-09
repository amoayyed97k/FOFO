import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class WalletRequestsScreen extends StatefulWidget {
  const WalletRequestsScreen({super.key});
  @override
  State<WalletRequestsScreen> createState() => _WalletRequestsScreenState();
}

class _WalletRequestsScreenState extends State<WalletRequestsScreen> {
  final amount = TextEditingController();
  final reference = TextEditingController();
  final payout = TextEditingController();
  bool isWithdrawal = false;
  bool busy = false;

  Future<void> submit() async {
    final coins = int.tryParse(amount.text.trim());
    if (coins == null || coins <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل مبلغاً صحيحاً أكبر من صفر')),
      );
      return;
    }
    if (!isWithdrawal && reference.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رقم عملية التحويل بعد الدفع عبر كي كارد')),
      );
      return;
    }
    if (isWithdrawal && payout.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل معلومات استلام السحب')),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final db = Supabase.instance.client;
      final uid = db.auth.currentUser!.id;
      if (isWithdrawal) {
        await db.from('withdrawal_requests').insert({
          'user_id': uid,
          'amount_coins': coins,
          'payout_details': {'details': payout.text.trim()},
          'status': 'pending',
        });
      } else {
        await db.from('topup_requests').insert({
          'user_id': uid,
          'amount_coins': coins,
          'payment_reference': reference.text.trim(),
          'status': 'pending',
        });
      }
      if (!mounted) return;
      amount.clear();
      reference.clear();
      payout.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال الطلب للمراجعة الإدارية')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر إرسال الطلب: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    amount.dispose();
    reference.dispose();
    payout.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('طلبات المحفظة')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('طلب شحن')),
            ButtonSegment(value: true, label: Text('طلب سحب')),
          ],
          selected: {isWithdrawal},
          onSelectionChanged: busy
              ? null
              : (selection) => setState(() => isWithdrawal = selection.first),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'عدد العملات',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        if (!isWithdrawal) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text('الشحن عبر كي كارد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  SizedBox(height: 8),
                  Text('حوّل المبلغ إلى حساب كي كارد الذي تعلنه إدارة FOFO، ثم أدخل رقم العملية/مرجع التحويل أدناه. لا ترسل بيانات بطاقتك أو الرقم السري لأي شخص.'),
                  SizedBox(height: 8),
                  Text('ملاحظة: رقم الاستلام ومقدار العملات لكل مبلغ يجب أن تعلنه الإدارة قبل التحويل.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (isWithdrawal)
          TextField(
            controller: payout,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'معلومات استلام السحب',
              border: OutlineInputBorder(),
            ),
          )
        else
          TextField(
            controller: reference,
            decoration: const InputDecoration(
              labelText: 'رقم عملية تحويل كي كارد',
              border: OutlineInputBorder(),
            ),
          ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'جارٍ الإرسال...' : 'إرسال الطلب'),
        ),
        const SizedBox(height: 12),
        const Text(
          'إرسال الطلب لا يعني إضافة رصيد أو تحويل أموال تلقائياً. تتم مراجعة الطلب يدوياً، ولا تُنفّذ أي عملية مالية من هذا التطبيق حالياً.',
        ),
      ],
    ),
  );
}
