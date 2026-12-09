import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../services/fofo_coin_store.dart';

class CoinStoreScreen extends StatefulWidget {
  const CoinStoreScreen({super.key});
  @override
  State<CoinStoreScreen> createState() => _CoinStoreScreenState();
}

class _CoinStoreScreenState extends State<CoinStoreScreen> {
  final store = FofoCoinStore.instance;
  late Future<List<ProductDetails>> items;

  @override
  void initState() {
    super.initState();
    store.initialize();
    items = store.products();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('شحن عملات FOFO')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('شراء العملات عبر Google Play. لا تتم إضافة الرصيد إلا بعد التحقق من إيصال الشراء على الخادم.'),
      const SizedBox(height: 12),
      ValueListenableBuilder<String?>(
        valueListenable: store.status,
        builder: (context, status, _) => status == null
          ? const SizedBox.shrink()
          : Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(status))),
      ),
      FutureBuilder<List<ProductDetails>>(
        future: items,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Text('تعذر تحميل منتجات Google Play: '+snapshot.error.toString());
          }
          final products = snapshot.data ?? [];
          if (products.isEmpty) {
            return const Text('لم يتم نشر منتجات العملات بعد في Google Play Console. أضف fofo_coins_100 وfofo_coins_500 وfofo_coins_1200 ثم أعد المحاولة.');
          }
          return Column(children: products.map((product) {
            return Card(child: ListTile(
              title: Text(product.title),
              subtitle: Text(product.description),
              trailing: FilledButton(
                onPressed: () => store.buy(product),
                child: Text(product.price),
              ),
            ));
          }).toList());
        },
      ),
    ]),
  );
}
