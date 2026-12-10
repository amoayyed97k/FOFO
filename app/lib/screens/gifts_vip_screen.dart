import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets/fofo_gift_animation.dart';

class GiftsVipScreen extends StatefulWidget{
 const GiftsVipScreen({super.key});
 @override State<GiftsVipScreen> createState()=>_GiftsVipScreenState();
}
class _GiftsVipScreenState extends State<GiftsVipScreen>{
 final db=Supabase.instance.client;
 late Future<List<Map<String,dynamic>>> gifts;
 late Future<List<Map<String,dynamic>>> plans;
 final receiver=TextEditingController();
 bool busy=false;
 Future<List<Map<String,dynamic>>> load()async{
  final rows=await db.from('gifts').select('id,name,coin_price,image_url').eq('is_active',true).order('coin_price');
  return List<Map<String,dynamic>>.from(rows);
 }
 Future<List<Map<String,dynamic>>> loadPlans() async {
  final rows=await db.from('vip_plans').select('id,tier,coin_price,duration_days').eq('is_active',true).order('coin_price');
  return List<Map<String,dynamic>>.from(rows);
 }
 @override void initState(){super.initState();gifts=load();plans=loadPlans();}
 Future<void> send(Map<String,dynamic> gift)async{
  final id=receiver.text.trim();if(id.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أدخل معرف المستخدم المستلم')));return;}
  setState(()=>busy=true);
  try{
   await db.rpc('send_virtual_gift',params:{'p_receiver_id':id,'p_gift_id':gift['id'],'p_quantity':1,'p_room_id':null});
   if(mounted) showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
    content:const Column(mainAxisSize:MainAxisSize.min,children:[FofoGiftAnimation(emoji:'🎉',size:76),SizedBox(height:12),Text('تم إرسال الهدية بنجاح',textAlign:TextAlign.center)]),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('حسناً'))],
   ));
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إرسال الهدية: $e')));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> buyVip(Map<String,dynamic> plan) async {
  setState(()=>busy=true);
  try {
   await db.rpc('purchase_vip_plan',params:{'p_plan_id':plan['id']});
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم تفعيل عضوية VIP')));
  } catch(e) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر شراء VIP: $e'))); }
  finally { if(mounted)setState(()=>busy=false); }
 }
 @override void dispose(){receiver.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('الهدايا وVIP')),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('الهدايا الافتراضية',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
   const Text('هذه هدايا رمزية تجريبية؛ لا تمثل أموالاً مستحقة أو أرباحاً قابلة للسحب.'),
   TextField(controller:receiver,decoration:const InputDecoration(labelText:'معرف المستخدم المستلم')),
   const SizedBox(height:12),
   FutureBuilder<List<Map<String,dynamic>>>(future:gifts,builder:(context,s){
    if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
    if(s.hasError)return Text('تعذر تحميل الهدايا: ${s.error}');
    final rows=s.data??[];
    if(rows.isEmpty)return const Text('لم تتم إضافة هدايا بعد من لوحة الإدارة.');
    return Column(children:rows.map((g)=>Card(child:ListTile(
     leading:const FofoGiftAnimation(emoji:'🎁',size:34),
     title:Text(g['name'] as String),
     subtitle:Text('${g['coin_price']} عملة'),
     trailing:FilledButton(onPressed:busy?null:()=>send(g),child:const Text('إرسال'))
    ))).toList());
   }),
   const Divider(height:32),
   const Text('عضوية VIP',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
   const Text('الشراء بالعملات الافتراضية فقط. الأسعار والمدة يحددها المدير من قاعدة البيانات.'),
   FutureBuilder<List<Map<String,dynamic>>>(future:plans,builder:(context,s){
    if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
    if(s.hasError)return Text('تعذر تحميل باقات VIP: ${s.error}');
    final rows=s.data??[];
    if(rows.isEmpty)return const Text('لا توجد باقات منشورة حالياً. على المدير إضافة الباقات من لوحة الإدارة.');
    return Column(children:rows.map((p)=>Card(child:ListTile(
     leading:const Icon(Icons.workspace_premium),
     title:Text((p['tier'] as String).toUpperCase()),
     subtitle:Text('${p['coin_price']} عملة • ${p['duration_days']} يوم'),
     trailing:FilledButton(onPressed:busy?null:()=>buyVip(p),child:const Text('شراء'))
    ))).toList());
   }),
  ]));
}
