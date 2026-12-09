import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../services/fofo_coin_store.dart';
class CoinStoreScreen extends StatefulWidget{const CoinStoreScreen({super.key});@override State<CoinStoreScreen> createState()=>_CoinStoreScreenState();}
class _CoinStoreScreenState extends State<CoinStoreScreen>{
 final store=FofoCoinStore.instance; late Future<List<ProductDetails>> items;
 @override void initState(){super.initState();store.initialize();items=store.products();}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('شحن عملات FOFO')),body:ListView(padding:const EdgeInsets.all(16),children:[
 const Text('شراء العملات عبر Google Play. لا تتم إضافة الرصيد إلا بعد التحقق من إيصال الشراء على الخادم.'),
 const SizedBox(height:12),
 ValueListenableBuilder<String?>(valueListenable:store.status,builder:(context,status,_){if(status==null)return const SizedBox.shrink();return Card(child:Padding(padding:const EdgeInsets.all(12),child:Text(status)));}),
 FutureBuilder<List<ProductDetails>>(future:items,builder:(context,s){
  if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
  if(s.hasError)return Text('تعذر تحميل منتجات Google Play: '+s.error.toString());
  final products=s.data??[];
  if(products.isEmpty)return const Text('لم يتم نشر منتجات العملات بعد في Google Play Console. أضف fofo_coins_100 وfofo_coins_500 وfofo_coins_1200 ثم أعد المحاولة.');
  return Column(children:products.map((p)=>Card(child:ListTile(title:Text(p.title),subtitle:Text(p.description),trailing:FilledButton(onPressed:()=>store.buy(p),child:Text(p.price)))).toList());
 })
 ]));
 }
}