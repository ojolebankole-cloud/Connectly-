import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { accountIsRestricted, authenticatedUser, json } from "./_shared.ts";
import { createCallActionToken } from "./_call_action_token.ts";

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
  if (!participant || !call || participant.state !== "ringing" || !["ringing", "active"].includes(call.status)) {
    return json({ error: "This user is not an invited ringing participant." }, 403);
  }
  const secret = Deno.env.get("CONNECTLY_CALL_ACTION_SECRET");
  if (!secret || secret.length < 32) return json({ error: "Call action signing is not configured." }, 503);

  const actionToken = await createCallActionToken(callId, user.id, secret);
  return json({
    callActionToken: actionToken,
    callActionUrl: `${Deno.env.get("SUPABASE_URL")}/functions/v1/connectly-call-action`,
  });
});
