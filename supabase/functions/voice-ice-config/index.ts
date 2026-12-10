import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function base64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405, headers: { ...cors, "Content-Type": "application/json" },
    });
  }

  try {
    const authorization = req.headers.get("Authorization");
    if (!authorization) throw new Error("Authentication required");
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authorization } } },
    );
    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user) throw new Error("Invalid user session");

    const body = await req.json();
    const roomId = body.room_id;
    if (typeof roomId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(roomId)) {
      throw new Error("Invalid room id");
    }

    const { data: membership, error: memberError } = await supabase
      .from("room_members")
      .select("room_id")
      .eq("room_id", roomId)
      .eq("user_id", user.id)
      .maybeSingle();
    if (memberError || !membership) throw new Error("Join the room before requesting voice credentials");

    const iceServers: Record<string, unknown>[] = [
      { urls: "stun:stun.l.google.com:19302" },
      { urls: "stun:stun1.l.google.com:19302" },
    ];

    const urls = (Deno.env.get("TURN_URLS") ?? "")
      .split(",").map((value) => value.trim()).filter(Boolean);
    const sharedSecret = Deno.env.get("TURN_SHARED_SECRET");
    const ttl = Math.max(300, Math.min(3600,
      Number(Deno.env.get("TURN_TTL_SECONDS") ?? "1800") || 1800));

    if (urls.length > 0 && sharedSecret) {
      const expires = Math.floor(Date.now() / 1000) + ttl;
      const username = `${expires}:${user.id}`;
      const key = await crypto.subtle.importKey(
        "raw", new TextEncoder().encode(sharedSecret),
        { name: "HMAC", hash: "SHA-1" }, false, ["sign"],
      );
      const signature = new Uint8Array(await crypto.subtle.sign(
        "HMAC", key, new TextEncoder().encode(username),
      ));
      const credential = base64(signature);
      iceServers.push({ urls, username, credential });
    }

    return new Response(JSON.stringify({
      iceServers,
      turnAvailable: urls.length > 0 && Boolean(sharedSecret),
      credentialExpiresIn: ttl,
    }), { status: 200, headers: { ...cors, "Content-Type": "application/json" } });
  } catch (error) {
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "Voice config failed" }), {
      status: 400, headers: { ...cors, "Content-Type": "application/json" },
    });
  }
});
