import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DirectMessagesScreen extends StatefulWidget {
 const DirectMessagesScreen({super.key});
 @override State<DirectMessagesScreen> createState()=>_DirectMessagesScreenState();
}
class _DirectMessagesScreenState extends State<DirectMessagesScreen>{
 final db=Supabase.instance.client;
 final search=TextEditingController();
 bool busy=false;
 late Future<List<Map<String,dynamic>>> users;
 Future<List<Map<String,dynamic>>> loadUsers() async{
  final rows=await db.from('profiles').select('id,display_name,bio').neq('id',db.auth.currentUser!.id).eq('is_banned',false).order('display_name').limit(80);
  return List<Map<String,dynamic>>.from(rows);
 }
 @override void initState(){super.initState();users=loadUsers();}
 Future<void> openChat(Map<String,dynamic> user) async{
  setState(()=>busy=true);
  try{
   final id=await db.rpc('start_direct_conversation',params:{'p_other_user':user['id']});
   if(!mounted)return;
   await Navigator.push(context,MaterialPageRoute(builder:(_)=>ChatScreen(conversationId:id as String,title:user['display_name'] as String? ?? 'محادثة')));
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر فتح المحادثة: $e')));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('الرسائل الخاصة')),
  body:FutureBuilder<List<Map<String,dynamic>>>(future:users,builder:(context,s){
   if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
   if(s.hasError)return Center(child:Text('تعذر تحميل المستخدمين: ${s.error}'));
   final rows=s.data??[];
   return ListView(children:[
    const Padding(padding:EdgeInsets.all(16),child:Text('اختر عضواً لبدء محادثة خاصة')),
    ...rows.map((u)=>ListTile(leading:const CircleAvatar(child:Icon(Icons.person)),
      title:Text(u['display_name'] as String? ?? 'عضو FOFO'),
      subtitle:Text(u['bio'] as String? ?? ''),
      trailing:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator()):const Icon(Icons.chat),
      onTap:busy?null:()=>openChat(u))),
   ]);
  }));
}
class ChatScreen extends StatefulWidget{
 final String conversationId,title;
 const ChatScreen({super.key,required this.conversationId,required this.title});
 @override State<ChatScreen> createState()=>_ChatScreenState();
}
class _ChatScreenState extends State<ChatScreen>{
 final db=Supabase.instance.client;
 final input=TextEditingController();
 bool sending=false;
 late Future<List<Map<String,dynamic>>> messages;
 Future<List<Map<String,dynamic>>> load()async{
  final rows=await db.from('direct_messages').select('id,sender_id,body,created_at')
   .eq('conversation_id',widget.conversationId).order('created_at');
  return List<Map<String,dynamic>>.from(rows);
 }
 @override void initState(){super.initState();messages=load();}
 Future<void> refresh()async{final f=load();setState(()=>messages=f);await f;}
 Future<void> send()async{
  final body=input.text.trim();if(body.isEmpty||sending)return;
  setState(()=>sending=true);
  try{
   await db.from('direct_messages').insert({'conversation_id':widget.conversationId,'sender_id':db.auth.currentUser!.id,'body':body});
   input.clear();await refresh();
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إرسال الرسالة: $e')));}
  finally{if(mounted)setState(()=>sending=false);}
 }
 @override void dispose(){input.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:Text(widget.title)),
  body:Column(children:[
   Expanded(child:FutureBuilder<List<Map<String,dynamic>>>(future:messages,builder:(context,s){
    if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
    if(s.hasError)return Center(child:Text('تعذر تحميل الرسائل: ${s.error}'));
    final rows=s.data??[];
    return ListView(padding:const EdgeInsets.all(12),children:rows.map((m){
     final mine=m['sender_id']==db.auth.currentUser!.id;
     return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,
      child:Container(margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.all(12),
       decoration:BoxDecoration(color:mine?Theme.of(context).colorScheme.primaryContainer:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(14)),
       child:Text(m['body'] as String)));
    }).toList());
   })),
   SafeArea(child:Padding(padding:const EdgeInsets.all(8),child:Row(children:[
    Expanded(child:TextField(controller:input,maxLength:4000,decoration:const InputDecoration(hintText:'اكتب رسالة',counterText:''))),
    IconButton(onPressed:sending?null:send,icon:const Icon(Icons.send))
   ])))
  ]));
}
