import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
class FofoCoinStore {
 FofoCoinStore._(); static final instance=FofoCoinStore._();
 final _iap=InAppPurchase.instance;
 StreamSubscription<List<PurchaseDetails>>? _subscription;
 final status=ValueNotifier<String?>(null);
 final _products={'fofo_coins_100','fofo_coins_500','fofo_coins_1200'};
 Future<void> initialize() async { await _subscription?.cancel(); _subscription=_iap.purchaseStream.listen(_handle,onError:(Object e){status.value='فشل الشراء: $e';});}
 Future<List<ProductDetails>> products() async {
  if(!await _iap.isAvailable()) throw StateError('متجر Google Play غير متاح');
  final r=await _iap.queryProductDetails(_products);
  if(r.error!=null) throw StateError(r.error!.message);
  return r.productDetails;
 }
 Future<void> buy(ProductDetails p) async {status.value='بانتظار إتمام الشراء من Google Play'; final user=Supabase.instance.client.auth.currentUser;
  if(user==null) throw StateError('يجب تسجيل الدخول قبل الشراء');
  final obfuscated=sha256.convert(utf8.encode(user.id)).toString();
  await _iap.buyConsumable(purchaseParam:PurchaseParam(productDetails:p,applicationUserName:obfuscated));}
 Future<void> _handle(List<PurchaseDetails> list) async {
  for(final p in list){
   if(p.status==PurchaseStatus.purchased||p.status==PurchaseStatus.restored){
    try{
     final r=await Supabase.instance.client.functions.invoke('verify-google-play-purchase',body:{'productId':p.productID,'purchaseToken':p.verificationData.serverVerificationData});
     if(r.status<200||r.status>=300) throw StateError('تعذر التحقق من الإيصال');
     status.value='تم التحقق من الشراء وإضافة العملات';
    }catch(e){status.value='لم يتم اعتماد الشراء بعد: $e';}
   }else if(p.status==PurchaseStatus.error){status.value='فشل الشراء: \${p.error?.message ?? 'خطأ غير معروف'}';}
   else if(p.status==PurchaseStatus.canceled){status.value='تم إلغاء الشراء';}
   if(p.pendingCompletePurchase) await _iap.completePurchase(p);
  }
 }
 Future<void> dispose() async {await _subscription?.cancel();status.dispose();}
}