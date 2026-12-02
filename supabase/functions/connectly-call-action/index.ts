import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { accountIsRestricted, json } from "./_shared.ts";
import { verifyCallActionToken } from "./_call_action_token.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return json({ ok: true });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const body = await req.json().catch(() => null);
  const action = body?.action;
  const token = typeof body?.token === "string" ? body.token : "";
  if (!["accept", "decline", "end", "timeout"].includes(action) || !token) {
    return json({ error: "Invalid call action." }, 400);
  }

  const secret = Deno.env.get("CONNECTLY_CALL_ACTION_SECRET");
  if (!secret || secret.length < 32) return json({ error: "Call action service is not configured." }, 503);
  let claims: Awaited<ReturnType<typeof verifyCallActionToken>>;
  try { claims = await verifyCallActionToken(token, secret); } catch (_) { claims = null; }
  if (!claims) return json({ error: "Invalid or expired call action token." }, 401);
  try { if (await accountIsRestricted(claims.userId)) return json({ error: "This account is restricted from using Connectly services." }, 403); } catch (_) { return json({ error: "Could not verify account status." }, 503); }

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
  const [{ data: participant }, { data: call }] = await Promise.all([
    admin.from("call_participants").select("state")
      .eq("call_id", claims.callId).eq("user_id", claims.userId).maybeSingle(),
    admin.from("call_sessions").select("status,initiator_id").eq("id", claims.callId).maybeSingle(),
  ]);
  if (!participant || !call) return json({ error: "Call participant not found." }, 404);
  if (!["ringing", "active"].includes(call.status)) {
    return json({ error: "This call has already ended." }, 409);
  }

  const { error: nonceError } = await admin.from("call_action_tokens").insert({
    nonce: claims.nonce,
    call_id: claims.callId,
    user_id: claims.userId,
    expires_at: new Date(claims.exp * 1000).toISOString(),
    used_at: new Date().toISOString(),
  });
  if (nonceError) return json({ error: "This call action token has already been used." }, 409);

  const now = new Date().toISOString();
  if (action === "accept") {
    if (participant.state !== "ringing" && participant.state !== "joined") {
      return json({ error: "This call can no longer be accepted." }, 409);
    }
    const { error } = await admin.from("call_participants").update({
      state: "joined", joined_at: now, last_seen_at: now,
    }).eq("call_id", claims.callId).eq("user_id", claims.userId).eq("state", "ringing");
    if (error) return json({ error: "Could not accept call." }, 500);
    await admin.from("call_sessions").update({ status: "active" })
      .eq("id", claims.callId).eq("status", "ringing");
  } else if (action === "decline") {
    if (participant.state !== "ringing") return json({ error: "Call is no longer ringing." }, 409);
    const { error } = await admin.from("call_participants").update({ state: "declined" })
      .eq("call_id", claims.callId).eq("user_id", claims.userId).eq("state", "ringing");
    if (error) return json({ error: "Could not decline call." }, 500);
    const { data: states } = await admin.from("call_participants")
      .select("user_id,state").eq("call_id", claims.callId);
    const otherLive = (states ?? []).some((row) =>
      row.user_id !== call.initiator_id && ["joined", "ringing"].includes(row.state)
    );
    if (!otherLive) {
      const terminalStatus = call.status === "ringing" ? "declined" : "ended";
      await admin.from("call_sessions").update({ status: terminalStatus, ended_at: now })
        .eq("id", claims.callId).eq("status", call.status);
    }
  } else if (action === "timeout") {
    if (participant.state === "ringing") {
      await admin.from("call_participants").update({ state: "missed" })
        .eq("call_id", claims.callId).eq("user_id", claims.userId).eq("state", "ringing");
    }
    const { data: states } = await admin.from("call_participants")
      .select("user_id,state").eq("call_id", claims.callId);
    const otherLive = (states ?? []).some((row) =>
      row.user_id !== call.initiator_id && ["joined", "ringing"].includes(row.state)
    );
    if (!otherLive) {
      const terminalStatus = call.status === "ringing" ? "missed" : "ended";
      await admin.from("call_sessions").update({ status: terminalStatus, ended_at: now })
        .eq("id", claims.callId).eq("status", call.status);
    }
  } else if (action === "end") {
    if (participant.state === "joined") {
      await admin.from("call_participants").update({ state: "left" })
        .eq("call_id", claims.callId).eq("user_id", claims.userId).eq("state", "joined");
    }
    const { data: states } = await admin.from("call_participants")
      .select("user_id,state").eq("call_id", claims.callId);
    const otherLive = (states ?? []).some((row) =>
      row.user_id !== call.initiator_id && ["joined", "ringing"].includes(row.state)
    );
    if (claims.userId === call.initiator_id) {
      await admin.from("call_sessions").update({ status: "ended", ended_at: now })
        .eq("id", claims.callId).in("status", ["ringing", "active"]);
    } else if (!otherLive) {
      await admin.from("call_sessions").update({ status: "ended", ended_at: now })
        .eq("id", claims.callId).eq("status", call.status);
    }
  }

  return json({ accepted: true, action });
});
