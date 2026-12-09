import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'rooms_screen.dart';
import 'admin_dashboard.dart';

class HomeScreen extends StatefulWidget { const HomeScreen({super.key}); @override State<HomeScreen> createState()=>_HomeScreenState(); }
class _HomeScreenState extends State<HomeScreen>{ int balance=0; String name='FOFO'; String role='user'; bool loading=true;
 Future<void> load() async { try { final c=Supabase.instance.client; final id=c.auth.currentUser!.id; final p=await c.from('profiles').select('display_name,role').eq('id',id).maybeSingle(); final w=await c.from('wallets').select('coin_balance').eq('user_id',id).maybeSingle(); if(mounted)setState((){name=p?['display_name'] as String? ?? 'FOFO';role=p?['role'] as String? ?? 'user';balance=(w?['coin_balance'] as num?)?.toInt()??0;}); }catch(_){} if(mounted)setState(()=>loading=false); }
 @override void initState(){super.initState();load();}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('مرحباً $name'),actions:[IconButton(onPressed:()=>Supabase.instance.client.auth.signOut(),icon:const Icon(Icons.logout))]),body:RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(18),children:[Card(child:ListTile(leading:const Icon(Icons.account_balance_wallet),title:const Text('محفظتي'),subtitle:Text(loading?'...':'$balance عملة'))),if(role=='admin'||role=='super_admin') ...[const SizedBox(height:12),Card(child:ListTile(leading:const Icon(Icons.admin_panel_settings),title:const Text('لوحة الإدارة'),subtitle:Text('الصلاحية: $role'),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const AdminDashboard()))))],const SizedBox(height:12),Card(child:ListTile(leading:const Icon(Icons.mic),title:const Text('الغرف الصوتية'),subtitle:const Text('إنشاء واستعراض الغرف'),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const RoomsScreen()))),),const Padding(padding:EdgeInsets.all(12),child:Text('ملاحظة: الشحن والسحب والصوت المباشر غير مفعّلة بعد.'))])));
}
