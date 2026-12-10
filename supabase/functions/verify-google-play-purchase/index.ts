import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "https://esm.sh/jose@5.9.6";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type"};
const packs:Record<string,number>={"fofo_coins_100":100,"fofo_coins_500":500,"fofo_coins_1200":1200};
Deno.serve(async(req)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 try{
  const auth=req.headers.get("Authorization"); if(!auth)throw new Error("Authentication required");
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const client=createClient(url,anon,{global:{headers:{Authorization:auth}}});
  const {data:{user},error:userError}=await client.auth.getUser(); if(userError||!user)throw new Error("Invalid user session");
  const {productId,purchaseToken}=await req.json(); const coins=packs[productId];
  if(!coins||typeof purchaseToken!=="string"||purchaseToken.length<20)throw new Error("Invalid purchase data");
  const pkg=Deno.env.get("GOOGLE_PLAY_PACKAGE_NAME")!,account=JSON.parse(Deno.env.get("GOOGLE_SERVICE_ACCOUNT_JSON")!);
  const key=await importPKCS8(account.private_key,"RS256");
  const jwt=await new SignJWT({scope:"https://www.googleapis.com/auth/androidpublisher"}).setProtectedHeader({alg:"RS256",typ:"JWT"}).setIssuer(account.client_email).setAudience("https://oauth2.googleapis.com/token").setIssuedAt().setExpirationTime("1h").sign(key);
  const tr=await fetch("https://oauth2.googleapis.com/token",{method:"POST",headers:{"content-type":"application/x-www-form-urlencoded"},body:new URLSearchParams({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:jwt})});
  const tj=await tr.json();if(!tr.ok)throw new Error("Google authorization failed");
  const expectedHash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(user.id)))).map(b=>b.toString(16).padStart(2,"0")).join("");
  const api="https://androidpublisher.googleapis.com/androidpublisher/v3/applications/"+pkg+"/purchases/products/"+productId+"/tokens/"+encodeURIComponent(purchaseToken);
  const vr=await fetch(api,{headers:{Authorization:"Bearer "+tj.access_token}});const receipt=await vr.json();
  if(!vr.ok||receipt.purchaseState!==0)throw new Error("Google Play purchase is not valid or completed");
  if(receipt.obfuscatedExternalAccountId!==expectedHash)throw new Error("Purchase does not belong to this FOFO account");
  if(receipt.consumptionState===0){const ack=await fetch(api+":consume",{method:"POST",headers:{Authorization:"Bearer "+tj.access_token}});if(!ack.ok)throw new Error("Google Play could not consume purchase");}
  const admin=createClient(url,service);
  const {data,error}=await admin.rpc("credit_verified_iap_purchase",{p_user_id:user.id,p_product_id:productId,p_purchase_token:purchaseToken,p_order_id:receipt.orderId??null,p_coins:coins});
  if(error)throw error;
  return new Response(JSON.stringify({verified:true,alreadyCredited:data===false,coins:data===false?0:coins}),{headers:{...cors,"content-type":"application/json"}});
 }catch(e){return new Response(JSON.stringify({error:String(e)}),{status:400,headers:{...cors,"content-type":"application/json"}});}
});