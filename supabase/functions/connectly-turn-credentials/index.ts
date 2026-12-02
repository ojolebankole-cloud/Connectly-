import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { accountIsRestricted, authenticatedUser, json } from "./_shared.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return json({ ok: true });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const user = await authenticatedUser(req);
  if (!user) return json({ error: "Unauthorized" }, 401);
  try { if (await accountIsRestricted(user.id)) return json({ error: "This account is restricted from using Connectly services." }, 403); } catch (_) { return json({ error: "Could not verify account status." }, 503); }

  const body = await req.json().catch(() => null);
  const callId = typeof body?.call_id === "string" ? body.call_id : "";
  if (!/^[0-9a-f-]{36}$/i.test(callId)) return json({ error: "Invalid call id." }, 400);

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
  const [{ data: participant }, { data: call }] = await Promise.all([
    admin.from("call_participants").select("state")
      .eq("call_id", callId).eq("user_id", user.id).maybeSingle(),
    admin.from("call_sessions").select("status").eq("id", callId).maybeSingle(),
  ]);
  if (!participant || !call || !["ringing", "joined"].includes(participant.state) ||
      !["ringing", "active"].includes(call.status)) {
    return json({ error: "An active call participant session is required." }, 403);
  }

  const keyId = Deno.env.get("CONNECTLY_TURN_KEY_ID");
  const apiToken = Deno.env.get("CONNECTLY_TURN_API_TOKEN");
  if (!keyId || !apiToken) return json({ error: "TURN relay is not configured on the server." }, 503);

  const response = await fetch(
    `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(keyId)}/credentials/generate-ice-servers`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ ttl: 21600 }),
    },
  );
  const result = await response.json().catch(() => ({}));
  if (!response.ok || !Array.isArray(result.iceServers)) {
    console.error("TURN credential generation failed", response.status);
    return json({ error: "Unable to obtain TURN credentials." }, 502);
  }

  return json({ iceServers: result.iceServers, expiresInSeconds: 21600 });
});
