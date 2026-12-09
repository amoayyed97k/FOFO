import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});
  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final composer = TextEditingController();
  bool posting = false;
  late Future<List<Map<String, dynamic>>> posts;

  SupabaseClient get db => Supabase.instance.client;

  Future<List<Map<String, dynamic>>> loadPosts() async {
    final rows = await db.from('posts').select(
      'id,user_id,body,created_at,profiles!posts_user_id_fkey(display_name),post_likes(user_id),post_comments(id)'
    ).order('created_at', ascending: false).limit(60);
    return List<Map<String, dynamic>>.from(rows);
  }

  @override
  void initState() {
    super.initState();
    posts = loadPosts();
  }

  Future<void> refresh() async {
    final next = loadPosts();
    setState(() => posts = next);
    await next;
  }

  Future<void> publish() async {
    final body = composer.text.trim();
    if (body.isEmpty || posting) return;
    setState(() => posting = true);
    try {
      await db.from('posts').insert({'user_id': db.auth.currentUser!.id, 'body': body});
      composer.clear();
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر نشر المنشور: $e')));
    } finally {
      if (mounted) setState(() => posting = false);
    }
  }

  Future<void> toggleLike(Map<String, dynamic> post) async {
    final uid = db.auth.currentUser!.id;
    final likes = List<Map<String, dynamic>>.from(post['post_likes'] as List? ?? []);
    final liked = likes.any((item) => item['user_id'] == uid);
    try {
      if (liked) {
        await db.from('post_likes').delete().eq('post_id', post['id']).eq('user_id', uid);
      } else {
        await db.from('post_likes').insert({'post_id': post['id'], 'user_id': uid});
      }
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحديث الإعجاب: $e')));
    }
  }

  Future<void> showComments(String postId) async {
    final controller = TextEditingController();
    try {
      final rows = await db.from('post_comments').select(
        'id,body,user_id,created_at,profiles!post_comments_user_id_fkey(display_name)'
      ).eq('post_id', postId).order('created_at');
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context, isScrollControlled: true,
        builder: (sheetContext) => Padding(
          padding: EdgeInsets.only(left: 16,right: 16,top: 18,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 18),
          child: SizedBox(height: 420, child: Column(children: [
            const Text('التعليقات', style: TextStyle(fontSize: 18,fontWeight: FontWeight.bold)),
            Expanded(child: ListView(children: rows.map((row) {
              final profile = row['profiles'] as Map<String,dynamic>?;
              return ListTile(title: Text(profile?['display_name'] as String? ?? 'مستخدم'),
                subtitle: Text(row['body'] as String));
            }).toList())),
            Row(children: [
              Expanded(child: TextField(controller: controller, maxLength: 1000,
                decoration: const InputDecoration(hintText: 'اكتب تعليقاً'))),
              IconButton(icon: const Icon(Icons.send), onPressed: () async {
                final body = controller.text.trim();
                if (body.isEmpty) return;
                await db.from('post_comments').insert({
                  'post_id': postId, 'user_id': db.auth.currentUser!.id, 'body': body
                });
                controller.clear();
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                await refresh();
              })
            ])
          ])),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحميل التعليقات: $e')));
    } finally {
      controller.dispose();
    }
  }

  @override
  void dispose() {
    composer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('منشورات FOFO')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: Column(children: [
        TextField(controller: composer, maxLength: 2000, maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'شارك لحظتك مع مجتمع FOFO', border: OutlineInputBorder())),
        Align(alignment: Alignment.centerLeft,
          child: FilledButton.icon(onPressed: posting ? null : publish,
            icon: const Icon(Icons.send), label: Text(posting ? 'جارٍ النشر...' : 'نشر')))
      ])),
      Expanded(child: RefreshIndicator(onRefresh: refresh,
        child: FutureBuilder<List<Map<String,dynamic>>>(
          future: posts, builder: (context,snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return ListView(children: [
              Padding(padding: const EdgeInsets.all(24),
                child: Text('تعذر تحميل المنشورات. تأكد من تطبيق ترحيل قاعدة البيانات.\n${snapshot.error}'))
            ]);
            final items = snapshot.data ?? [];
            if (items.isEmpty) return ListView(children: const [
              Padding(padding: EdgeInsets.all(30), child: Center(child: Text('لا توجد منشورات بعد. كن أول من ينشر!')))
            ]);
            return ListView.builder(itemCount: items.length, itemBuilder: (context,index) {
              final item = items[index];
              final profile = item['profiles'] as Map<String,dynamic>?;
              final likes = List<Map<String,dynamic>>.from(item['post_likes'] as List? ?? []);
              final uid = db.auth.currentUser!.id;
              final liked = likes.any((like) => like['user_id'] == uid);
              final comments = List<Map<String,dynamic>>.from(item['post_comments'] as List? ?? []);
              return Card(margin: const EdgeInsets.symmetric(horizontal: 12,vertical: 6),
                child: Padding(padding: const EdgeInsets.all(14), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const CircleAvatar(child: Icon(Icons.person)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(profile?['display_name'] as String? ?? 'عضو FOFO',
                        style: const TextStyle(fontWeight: FontWeight.bold))),
                    ]),
                    const SizedBox(height: 12),
                    Text(item['body'] as String),
                    const SizedBox(height: 10),
                    Row(children: [
                      TextButton.icon(onPressed: () => toggleLike(item),
                        icon: Icon(liked ? Icons.favorite : Icons.favorite_border,
                          color: liked ? Colors.pink : null),
                        label: Text('${likes.length} إعجاب')),
                      TextButton.icon(onPressed: () => showComments(item['id'] as String),
                        icon: const Icon(Icons.mode_comment_outlined),
                        label: Text('${comments.length} تعليق')),
                    ])
                  ])));
            });
          }),
        )),
    ]),
  );
}
