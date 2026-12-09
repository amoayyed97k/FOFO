import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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
  XFile? receipt;
  bool isWithdrawal = false;
  bool busy = false;

  Future<void> chooseReceipt() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1600,
    );
    if (file != null && mounted) setState(() => receipt = file);
  }

  Future<void> submit() async {
    final coins = int.tryParse(amount.text.trim());
    if (coins == null || coins <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل عدد عملات صحيحاً أكبر من صفر')),
      );
      return;
    }
    if (!isWithdrawal && reference.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رقم عملية تحويل كي كارد')),
      );
      return;
    }
    if (!isWithdrawal && receipt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أرفق صورة وصل التحويل')),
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
        final request = await db.from('topup_requests').insert({
          'user_id': uid,
          'amount_coins': coins,
          'payment_reference': reference.text.trim(),
          'status': 'pending',
        }).select('id').single();
        final requestId = request['id'] as String;
        final path = '$uid/$requestId.jpg';
        await db.storage.from('payment-receipts').uploadBinary(
          path,
          await receipt!.readAsBytes(),
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: false,
          ),
        );
        await db.from('topup_requests').update({
          'receipt_path': path,
        }).eq('id', requestId).eq('user_id', uid);
      }

      if (!mounted) return;
      amount.clear();
      reference.clear();
      payout.clear();
      setState(() => receipt = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال الطلب والوصل للمراجعة الإدارية')),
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
              : (selection) => setState(() {
                    isWithdrawal = selection.first;
                    receipt = null;
                  }),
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
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الشحن عبر كي كارد',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  SizedBox(height: 8),
                  Text('حوّل المبلغ إلى حساب كي كارد الذي تعلنه الإدارة. أدخل رقم العملية وأرفق صورة الوصل. لا تشارك الرقم السري أو بيانات البطاقة.'),
                  SizedBox(height: 8),
                  Text('لا تحوّل أي مبلغ قبل إعلان الإدارة رقم الاستلام وسعر العملات.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: reference,
            decoration: const InputDecoration(
              labelText: 'رقم عملية تحويل كي كارد',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy ? null : chooseReceipt,
            icon: const Icon(Icons.image_outlined),
            label: Text(receipt == null ? 'إرفاق صورة وصل التحويل' : 'تم اختيار صورة الوصل'),
          ),
        ] else
          TextField(
            controller: payout,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'معلومات استلام السحب',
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
          'طلبات الشحن تُراجع يدوياً. لا تُضاف العملات إلا بعد تحقق الإدارة من وصول التحويل. طلب السحب لا يعني تحويل أموال تلقائياً.',
        ),
      ],
    ),
  );
}
