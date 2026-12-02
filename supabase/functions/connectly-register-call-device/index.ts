import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { accountIsRestricted, authenticatedUser, json } from "./_shared.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return json({ ok: true });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const user = await authenticatedUser(req);
  if (!user) return json({ error: "Unauthorized" }, 401);
  const body = await req.json().catch(() => null);
  if (body?.remove !== true) {
    try { if (await accountIsRestricted(user.id)) return json({ error: "This account is restricted from using Connectly services." }, 403); } catch (_) { return json({ error: "Could not verify account status." }, 503); }
  }
  const token = typeof body?.token === "string" ? body.token.trim() : "";
  const tokenType = body?.token_type;
  const platform = body?.platform;
  if (token.length < 32 || token.length > 4096 ||
      !["fcm", "apns_voip"].includes(tokenType) ||
      !["android", "ios"].includes(platform) ||
      (platform === "android" && tokenType !== "fcm") ||
      (platform === "ios" && !["fcm", "apns_voip"].includes(tokenType))) {
    return json({ error: "Invalid device token registration." }, 400);
  }

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
  if (body?.remove === true) {
    const { error } = await admin.from("call_device_tokens").delete()
      .eq("user_id", user.id).eq("token_type", tokenType).eq("token", token);
    if (error) return json({ error: "Could not unregister this device." }, 500);
    return json({ registered: false });
  }

  const { error } = await admin.from("call_device_tokens").upsert({
    user_id: user.id,
    platform,
    token_type: tokenType,
    token,
    updated_at: new Date().toISOString(),
  }, { onConflict: "token_type,token" });
  if (error) {
    console.error("Device token registration failed", error.message);
    return json({ error: "Could not register this device." }, 500);
  }
  return json({ registered: true });
});
