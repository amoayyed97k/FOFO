import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SocialStoreScreen extends StatefulWidget {
  const SocialStoreScreen({super.key});
  @override
  State<SocialStoreScreen> createState() => _SocialStoreScreenState();
}
class _SocialStoreScreenState extends State<SocialStoreScreen> {
  final db = Supabase.instance.client;
  late Future<_StoreData> future;
  bool busy = false;
  @override
  void initState() { super.initState(); future = load(); }
  Future<_StoreData> load() async {
    final gifts = await db.from('gifts').select('id,name,coin_price').eq('is_active', true).order('coin_price');
    final plans = await db.from('vip_plans').select('id,name,coin_price,duration_days,benefits').eq('is_active', true).order('coin_price');
    final users = await db.from('profiles').select('id,display_name').neq('id', db.auth.currentUser!.id).order('display_name').limit(100);
    final wallet = await db.from('wallets').select('coin_balance').eq('user_id', db.auth.currentUser!.id).maybeSingle();
    final vip = await db.from('user_vip').select('expires_at,vip_plans(name)').eq('user_id', db.auth.currentUser!.id).maybeSingle();
    return _StoreData(List<Map<String,dynamic>>.from(gifts), List<Map<String,dynamic>>.from(plans), List<Map<String,dynamic>>.from(users), (wallet?['coin_balance'] as num?)?.toInt() ?? 0, vip);
  }
  Future<void> refresh() async { final next = load(); setState(() => future = next); await next; }
  Future<void> run(Future<void> Function() action, String message) async {
    if (busy) return; setState(() => busy = true);
    try { await action(); await refresh(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message))); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر تنفيذ العملية: $e'))); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> gift(Map<String,dynamic> item, List<Map<String,dynamic>> users) async {
    if (users.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا يوجد مستخدم آخر لإرسال الهدية إليه'))); return; }
    String recipient = users.first['id'] as String; int quantity = 1;
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx,setDialog) => AlertDialog(
      title: Text('إرسال ${item['name']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(value:recipient,isExpanded:true,decoration:const InputDecoration(labelText:'المستلم'),
          items:users.map((u)=>DropdownMenuItem<String>(value:u['id'] as String,child:Text(u['display_name'] as String? ?? 'مستخدم'))).toList(),
          onChanged:(v){if(v!=null)setDialog(()=>recipient=v);}),
        DropdownButtonFormField<int>(value:quantity,decoration:const InputDecoration(labelText:'الكمية'),
          items:[1,2,5,10].map((n)=>DropdownMenuItem(value:n,child:Text('$n'))).toList(),onChanged:(v)=>setDialog(()=>quantity=v??1)),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),
        FilledButton(onPressed:busy?null:(){Navigator.pop(ctx);run(() async {await db.rpc('send_gift',params:{'p_recipient_id':recipient,'p_gift_id':item['id'],'p_quantity':quantity});},'تم إرسال الهدية');},child:const Text('إرسال'))],
    )));
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('الهدايا وعضوية VIP')),
    body:FutureBuilder<_StoreData>(future:future,builder:(context,snapshot){
      if(snapshot.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError)return Center(child:Text('تعذر تحميل المتجر: ${snapshot.error}'));
      final s=snapshot.data!;
      return RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:ListTile(leading:const Icon(Icons.account_balance_wallet),title:const Text('رصيدك'),subtitle:Text('${s.balance} عملة'))),
        if(s.vip!=null)Card(child:ListTile(leading:const Icon(Icons.workspace_premium),title:Text('عضويتك: ${(s.vip!['vip_plans'] as Map?)?['name'] ?? 'VIP'}'),subtitle:Text('تنتهي: ${s.vip!['expires_at']}'))),
        const Text('الهدايا',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
        if(s.gifts.isEmpty)const Text('لا توجد هدايا مفعّلة حالياً'),
        ...s.gifts.map((g)=>Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.card_giftcard)),title:Text(g['name'] as String),subtitle:Text('${g['coin_price']} عملة'),trailing:FilledButton(onPressed:busy?null:()=>gift(g,s.users),child:const Text('إهداء'))))),
        const SizedBox(height:16),const Text('باقات VIP',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
        if(s.plans.isEmpty)const Text('لا توجد باقات VIP مفعّلة'),
        ...s.plans.map((p)=>Card(child:ListTile(leading:const Icon(Icons.workspace_premium),title:Text(p['name'] as String),subtitle:Text('${p['coin_price']} عملة • ${p['duration_days']} يوم'),trailing:FilledButton(onPressed:busy?null:()=>run(() async {await db.rpc('purchase_vip',params:{'p_plan_id':p['id']});},'تم تفعيل VIP'),child:const Text('اشتراك'))))),
        const Padding(padding:EdgeInsets.symmetric(vertical:16),child:Text('تُخصم العملات عند إرسال هدية أو شراء VIP. الشحن غير متاح من هذه الصفحة.')),
      ]));
    }));
}
class _StoreData {
  final List<Map<String,dynamic>> gifts,plans,users; final int balance; final Map<String,dynamic>? vip;
  _StoreData(this.gifts,this.plans,this.users,this.balance,this.vip);
}
