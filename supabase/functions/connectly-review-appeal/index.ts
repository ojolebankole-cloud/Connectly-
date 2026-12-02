import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";
const url = Deno.env.get("SUPABASE_URL")!;
const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return Response.json({ error: "Method not allowed." }, { status: 405 });
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return Response.json({ error: "Sign in required." }, { status: 401 });
  const userClient = createClient(url, anon, { global: { headers: { Authorization: "Bearer " + token } }, auth: { persistSession: false, autoRefreshToken: false } });
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: { user }, error: userError } = await userClient.auth.getUser(token);
  if (userError || !user) return Response.json({ error: "Your session is invalid." }, { status: 401 });
  const body = await req.json().catch(() => ({}));
  const appealId = String(body.appealId ?? "");
  const decision = String(body.decision ?? "");
  const reason = String(body.reason ?? "").slice(0, 3000);
  if (!appealId || !["upheld", "overturned", "dismissed"].includes(decision)) return Response.json({ error: "Invalid appeal decision." }, { status: 400 });
  const { data: targetId, error } = await userClient.rpc("connectly_review_moderation_appeal", { p_appeal_id: appealId, p_decision: decision, p_reason: reason });
  if (error) return Response.json({ error: error.message }, { status: 403 });
  if (decision === "overturned" && typeof targetId === "string") {
    const { error: unbanError } = await admin.auth.admin.updateUserById(targetId, { ban_duration: "none" });
    if (unbanError) return Response.json({ error: "Appeal was overturned and database restrictions were lifted, but Auth unban synchronization failed. Retry the restoration.", details: unbanError.message, authUnbanPending: true }, { status: 502 });
  }
  return Response.json({ success: true, targetId });
});
