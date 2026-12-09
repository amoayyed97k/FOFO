import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RoomsScreen extends StatefulWidget {
  const RoomsScreen({super.key});
  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  final title = TextEditingController();
  final description = TextEditingController();
  late Future<List<Map<String, dynamic>>> roomFuture;
  bool busy = false;

  Future<List<Map<String, dynamic>>> loadRooms() async {
    final rows = await Supabase.instance.client.from('rooms')
        .select('id,title,description').eq('is_active', true)
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  @override
  void initState() {
    super.initState();
    roomFuture = loadRooms();
  }

  Future<void> refreshRooms() async {
    final next = loadRooms();
    setState(() => roomFuture = next);
    await next;
  }

  Future<void> joinRoom(String roomId) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await Supabase.instance.client.rpc('join_room', params: {'p_room_id': roomId});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انضممت إلى الغرفة')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر الانضمام: $e')),
      );
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> leaveRoom(String roomId) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await Supabase.instance.client.rpc('leave_room', params: {'p_room_id': roomId});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('غادرت الغرفة')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر مغادرة الغرفة: $e')),
      );
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> createRoom() async {
    if (title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل اسم الغرفة أولاً')),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final db = Supabase.instance.client;
      await db.from('rooms').insert({
        'owner_id': db.auth.currentUser!.id,
        'title': title.text.trim(),
        'description': description.text.trim(),
      });
      title.clear();
      description.clear();
      await refreshRooms();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إنشاء الغرفة: $e')),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('غرف FOFO')),
    body: RefreshIndicator(
      onRefresh: refreshRooms,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: roomFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return ListView(children: [
            Padding(padding: const EdgeInsets.all(24),
              child: Text('تعذر تحميل الغرف: ${snapshot.error}')),
          ]);
          final rows = snapshot.data ?? [];
          return ListView(padding: const EdgeInsets.all(16), children: [
            TextField(controller: title,
              decoration: const InputDecoration(labelText: 'اسم الغرفة')),
            TextField(controller: description,
              decoration: const InputDecoration(labelText: 'الوصف')),
            FilledButton(onPressed: busy ? null : createRoom,
              child: Text(busy ? 'جارٍ الإنشاء...' : 'إنشاء غرفة')),
            if (rows.isEmpty) const Padding(padding: EdgeInsets.all(16),
              child: Text('لا توجد غرف حالياً')),
            ...rows.map((room) => Card(child: ListTile(
              leading: const Icon(Icons.mic),
              title: Text(room['title'] as String? ?? 'غرفة'),
              subtitle: Text(room['description'] as String? ?? ''),
              trailing: FilledButton(
                onPressed: busy ? null : () => joinRoom(room['id'] as String),
                child: const Text('انضمام'),
              ),
              onLongPress: () => leaveRoom(room['id'] as String),
            ))),
          ]);
        },
      ),
    ),
  );
}
