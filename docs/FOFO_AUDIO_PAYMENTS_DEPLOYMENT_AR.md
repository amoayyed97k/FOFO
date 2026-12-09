# FOFO - تشغيل ميزات الصوت والمتجر

## 1) تطبيق قاعدة البيانات
من Supabase Dashboard افتح SQL Editor ثم نفّذ بالترتيب:
1. `supabase/social_feed.sql`
2. `supabase/social_features.sql`

يجب تنفيذ الملف الثاني كاملاً بعد مراجعة مخطط المشروع الحالي. لا تنفذ ملفاً جزئياً. بعد التنفيذ اختبر RPCs وRLS بحساب مستخدم عادي وحساب super_admin.

## 2) الصوت المباشر
التطبيق يستخدم WebRTC mesh للصوت مع Supabase Realtime كقناة signaling خاصة بأعضاء الغرفة. هذا يوفّر اتصالاً صوتياً تجريبياً متعدد الأطراف للغرف الصغيرة، وليس بنية إنتاجية لغرف كبيرة.
- يجب أن يكون المستخدم عضواً في `room_members` قبل دخول الصوت.
- يلزم تفعيل Supabase Realtime وتشغيل سياسات `realtime.messages` المضافة في migration.
- STUN العام مضاف للتجربة. الاتصالات خلف بعض شبكات NAT لن تعمل دون TURN.
- للإنتاج والغرف الكبيرة، يلزم SFU مثل LiveKit أو Agora أو 100ms، ومفاتيح مشروع وخادم يصدر access tokens. لا تضع أسرار المزود داخل تطبيق Android.

## 3) الهدايا المتحركة
يوجد تأثير حركة أصلي داخل Flutter عبر `FofoGiftAnimation` ولا يعتمد على صور خارجية. الهدايا تبقى افتراضية، وتُخصم العملات وتُسجل عبر RPC الخادم.

## 4) مشتريات Google Play
أنشئ في Google Play Console منتجات in-app consumable بهذه المعرفات الدقيقة:
- `fofo_coins_100`
- `fofo_coins_500`
- `fofo_coins_1200`

اربط حساب خدمة Google Play Developer API بالتطبيق ومنحه صلاحية الاطلاع على الطلبات. أضف أسرار Supabase Edge Function التالية من لوحة Supabase (لا تضعها في Git):
- `GOOGLE_PLAY_PACKAGE_NAME`
- `GOOGLE_SERVICE_ACCOUNT_JSON`
- متغيرات Supabase الافتراضية: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`

انشر الدالة:
```sh
supabase functions deploy verify-google-play-purchase
```
ثم اختبر بمشتريات License Testing قبل الإطلاق. يجب أن يطابق package name معرف التطبيق النهائي وأن تكون المنتجات مفعلة في Play Console.

## 5) Qi Card / ZainCash / USDT / السحب النقدي
لم يتم تفعيل هذه القنوات. تتطلب حساب تاجر/موافقة مزود الدفع، API credentials، webhooks موقعة، KYC/AML حسب المتطلبات، ومطابقة محاسبية. لا تستخدم تحويل USDT أو رصيداً افتراضياً على أنه سحب نقدي. لا تُصدر أي دفعات للمنشئين قبل التحقق القانوني ومزود دفع معتمد.

## حدود مهمة
- لا تشارك مفاتيح service role أو مفاتيح Google الخاصة في المحادثة أو داخل التطبيق.
- لا تعتمد على نجاح واجهة المتجر وحدها؛ يجب أن يأتي اعتماد الرصيد من دالة التحقق على الخادم.
- لا تعتبر اتصال WebRTC عبر STUN فقط مضموناً على كل الشبكات؛ أضف TURN/SFU قبل إطلاق واسع.
