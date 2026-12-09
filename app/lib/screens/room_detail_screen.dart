import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RoomDetailScreen extends StatefulWidget {
  final String roomId;
  final String roomTitle;
  const RoomDetailScreen({super.key, required this.roomId, required this.roomTitle});
  @override
  State<RoomDetailScreen> createState() => _RoomDetailScreenState();
}
class _RoomDetailScreenState extends State<RoomDetailScreen> {
  final db = Supabase.instance.client;
  bool busy = false;
  late Future<List<Map<String,dynamic>>> seats;
  Future<List<Map<String,dynamic>>> load() async {
    final rows = await db.from('room_seats').select(
      'seat_no,user_id,is_muted,profiles!room_seats_user_id_fkey(display_name)'
    ).eq('room_id',widget.roomId).order('seat_no');
    return List<Map<String,dynamic>>.from(rows);
  }
  @override void initState(){super.initState();seats=load();}
  Future<void> refresh() async {final f=load();setState(()=>seats=f);await f;}
  Future<void> take(int n) async {
    setState(()=>busy=true);
    try {await db.rpc('take_room_seat',params:{'p_room_id':widget.roomId,'p_seat_no':n});await refresh();}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر حجز المقعد: $e')));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> leave() async {
    setState(()=>busy=true);
    try{await db.rpc('leave_room_seat',params:{'p_room_id':widget.roomId});await refresh();}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.roomTitle)),
    body:FutureBuilder<List<Map<String,dynamic>>>(
      future:seats,builder:(context,s){
        if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
        if(s.hasError)return Center(child:Text('تعذر تحميل المقاعد: ${s.error}'));
        final rows=s.data??[];
        final mine=rows.any((r)=>r['user_id']==db.auth.currentUser?.id);
        return RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(16),children:[
          const Text('مقاعد الغرفة',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          const Text('هذه إدارة مقاعد تجريبية. الصوت الحي والمايك يحتاجان مزود اتصال صوتي معتمد.'),
          const SizedBox(height:16),
          GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
            gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:3,childAspectRatio:1.15),
            itemCount:12,itemBuilder:(context,i){
              final n=i+1;
              final row=rows.where((r)=>r['seat_no']==n).firstOrNull;
              final uid=row?['user_id'];
              final profile=row?['profiles'] as Map<String,dynamic>?;
              final occupied=uid!=null;
              final isMine=uid==db.auth.currentUser?.id;
              return Card(child:InkWell(onTap:busy||occupied?null:()=>take(n),child:Column(
                mainAxisAlignment:MainAxisAlignment.center,children:[
                  Icon(occupied?Icons.person:Icons.event_seat,size:30,color:isMine?Colors.green:null),
                  Text('مقعد $n'),
                  Text(occupied?(profile?['display_name'] as String? ?? 'مشغول'):'متاح',maxLines:1,overflow:TextOverflow.ellipsis),
                ])));
            }),
          if(mine)FilledButton.icon(onPressed:busy?null:leave,icon:const Icon(Icons.exit_to_app),label:const Text('مغادرة المقعد')),
        ]));
      }),
  );
}
