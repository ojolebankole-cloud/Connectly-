import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { accountIsRestricted, authenticatedUser, json } from "./_shared.ts";
import { createCallActionToken } from "./_call_action_token.ts";

const enc = new TextEncoder();
const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
const utf8b64url = (value: string) => b64url(enc.encode(value));
function pemBytes(pem: string): Uint8Array {
  const raw = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  return Uint8Array.from(atob(raw), (c) => c.charCodeAt(0));
}
async function signJwt(payload: Record<string, unknown>, privateKeyPem: string, alg: "RS256" | "ES256", header: Record<string, unknown>) {
  const unsigned = `${utf8b64url(JSON.stringify({ alg, typ: "JWT", ...header }))}.${utf8b64url(JSON.stringify(payload))}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemBytes(privateKeyPem),
    alg === "RS256"
      ? { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }
      : { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    alg === "RS256" ? "RSASSA-PKCS1-v1_5" : { name: "ECDSA", hash: "SHA-256" },
    key,
    enc.encode(unsigned),
  );
  return `${unsigned}.${b64url(new Uint8Array(signature))}`;
}

async function fcmAccessToken(serviceAccount: Record<string, string>) {
  const now = Math.floor(Date.now() / 1000);
  const assertion = await signJwt({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }, serviceAccount.private_key, "RS256", {});
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || !data.access_token) throw new Error("FCM OAuth token request failed.");
  return data.access_token as string;
}

async function apnsBearer() {
  const key = Deno.env.get("APNS_VOIP_KEY_P8");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  if (!key || !keyId || !teamId) return null;
  const now = Math.floor(Date.now() / 1000);
  return await signJwt({ iss: teamId, iat: now }, key, "ES256", { kid: keyId });
}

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
  const { data: call, error: callError } = await admin.from("call_sessions")
    .select("id,initiator_id,call_type,status")
    .eq("id", callId).maybeSingle();
  if (callError || !call || call.initiator_id !== user.id) {
    return json({ error: "Call not found or caller is not authorized." }, 403);
  }
  if (call.status !== "ringing") return json({ delivered: 0, reason: "Call is no longer ringing." });

  const { data: recipients, error: recipientError } = await admin.from("call_participants")
    .select("user_id").eq("call_id", callId).eq("state", "ringing").neq("user_id", user.id);
  if (recipientError) return json({ error: "Could not load call recipients." }, 500);
  const candidateIds = [...new Set((recipients ?? []).map((row) => row.user_id))];
  let recipientIds: string[];
  try {
    const eligible = await Promise.all(candidateIds.map(async (id) => await accountIsRestricted(id) ? null : id));
    recipientIds = eligible.filter((id): id is string => id !== null);
  } catch (_) { return json({ error: "Could not verify recipient account status." }, 503); }
  if (!recipientIds.length) return json({ delivered: 0 });

  const [{ data: profile }, { data: tokens, error: tokenError }] = await Promise.all([
    admin.from("profiles").select("display_name,username").eq("id", user.id).maybeSingle(),
    admin.from("call_device_tokens").select("user_id,platform,token_type,token").in("user_id", recipientIds),
  ]);
  if (tokenError) return json({ error: "Could not load call devices." }, 500);
  const callerName = profile?.display_name || profile?.username || "Connectly contact";
  const actionSecret = Deno.env.get("CONNECTLY_CALL_ACTION_SECRET");
  const actionUrl = `${Deno.env.get("SUPABASE_URL")}/functions/v1/connectly-call-action`;
  if (!actionSecret || actionSecret.length < 32) {
    return json({ error: "Signed call actions are not configured." }, 503);
  }

  let delivered = 0;
  const fcmTokens = (tokens ?? []).filter((row) => row.token_type === "fcm");
  const voipTokens = (tokens ?? []).filter((row) => row.token_type === "apns_voip");

  const serviceJson = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
  if (serviceJson && fcmTokens.length) {
    try {
      const serviceAccount = JSON.parse(serviceJson);
      const bearer = await fcmAccessToken(serviceAccount);
      for (const row of fcmTokens) {
        const callActionToken = await createCallActionToken(call.id, row.user_id, actionSecret);
        const payload = {
          type: "incoming_call",
          callId: call.id,
          callerName,
          callType: call.call_type,
          callActionToken,
          callActionUrl: actionUrl,
        };
        const response = await fetch(
          `https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`,
          {
            method: "POST",
            headers: { Authorization: `Bearer ${bearer}`, "Content-Type": "application/json" },
            body: JSON.stringify({
              message: {
                token: row.token,
                data: payload,
                android: { priority: "HIGH", ttl: "45s" },
                apns: { headers: { "apns-priority": "10" }, payload: { aps: { "content-available": 1 } } },
              },
            }),
          },
        );
        if (response.ok) delivered++;
        else {
          const errorBody = await response.json().catch(() => ({}));
          const errorCode = errorBody?.error?.details?.[0]?.errorCode;
          console.error("FCM delivery failed", response.status, errorCode ?? "");
          if (errorCode === "UNREGISTERED") {
            await admin.from("call_device_tokens").delete()
              .eq("token_type", "fcm").eq("token", row.token);
          }
        }
      }
    } catch (error) {
      console.error("FCM send error", String(error));
    }
  }

  const apnsTopic = Deno.env.get("APNS_VOIP_TOPIC");
  const apnsEnvironment = Deno.env.get("APNS_ENVIRONMENT") === "sandbox"
    ? "https://api.sandbox.push.apple.com"
    : "https://api.push.apple.com";
  if (voipTokens.length && apnsTopic) {
    try {
      const bearer = await apnsBearer();
      if (bearer) {
        for (const row of voipTokens) {
          const callActionToken = await createCallActionToken(call.id, row.user_id, actionSecret);
          const response = await fetch(`${apnsEnvironment}/3/device/${row.token}`, {
            method: "POST",
            headers: {
              Authorization: `bearer ${bearer}`,
              "apns-topic": apnsTopic,
              "apns-push-type": "voip",
              "apns-priority": "10",
              "apns-expiration": String(Math.floor(Date.now() / 1000) + 45),
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              aps: { "content-available": 1 },
              id: call.id,
              nameCaller: callerName,
              handle: "Connectly",
              isVideo: call.call_type === "video",
              extra: {
                callId: call.id,
                callType: call.call_type,
                callActionToken,
                callActionUrl: actionUrl,
              },
            }),
          });
          if (response.ok) delivered++;
          else {
            const errorText = await response.text();
            console.error("APNs VoIP delivery failed", response.status, errorText);
            if (response.status === 410) {
              await admin.from("call_device_tokens").delete()
                .eq("token_type", "apns_voip").eq("token", row.token);
            }
          }
        }
      }
    } catch (error) {
      console.error("APNs VoIP send error", String(error));
    }
  }

  return json({ delivered, recipients: recipientIds.length });
});
