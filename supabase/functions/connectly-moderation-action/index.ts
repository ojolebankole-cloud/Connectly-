import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const url = Deno.env.get("SUPABASE_URL")!;
const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const json = (status: number, body: Record<string, unknown>) => Response.json(body, { status });

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405, { error: "Method not allowed." });
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return json(401, { error: "Sign in required." });
  const userClient = createClient(url, anon, { global: { headers: { Authorization: "Bearer " + token } }, auth: { persistSession: false, autoRefreshToken: false } });
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: { user }, error: userError } = await userClient.auth.getUser(token);
  if (userError || !user) return json(401, { error: "Your session is invalid." });
  const body = await req.json().catch(() => ({}));
  const reportType = String(body.reportType ?? "");
  const reportId = String(body.reportId ?? "");
  const action = String(body.action ?? "");
  const reason = String(body.reason ?? "").slice(0, 2000);
  const suspendHours = Number(body.suspendHours ?? 24);
  if (!["user", "content", "moment", "community"].includes(reportType) || !reportId || !["reviewed", "warned", "content_removed", "user_suspended", "user_banned", "user_restored", "dismissed", "referred"].includes(action)) return json(400, { error: "Invalid moderation request." });
  if (!Number.isInteger(suspendHours) || suspendHours < 1 || suspendHours > 720) return json(400, { error: "Suspension duration must be 1–720 hours." });
  let targetId: string | null = null;
  try {
    if (reportType === "user") { const { data, error } = await userClient.from("user_reports").select("reported_user_id").eq("id", reportId).maybeSingle(); if (error) throw error; targetId = data?.reported_user_id ?? null; }
    if (reportType === "content") { const { data, error } = await userClient.from("content_reports").select("reported_user_id").eq("id", reportId).maybeSingle(); if (error) throw error; targetId = data?.reported_user_id ?? null; }
    if (reportType === "moment") { const { data, error } = await userClient.from("moment_reports").select("moments!inner(creator_id)").eq("id", reportId).maybeSingle(); if (error) throw error; targetId = (data?.moments as { creator_id?: string } | null)?.creator_id ?? null; }
    if (reportType === "community") { const { data, error } = await userClient.from("community_reports").select("reported_user_id").eq("id", reportId).maybeSingle(); if (error) throw error; targetId = data?.reported_user_id ?? null; }
    const { error: moderationError } = await userClient.rpc("connectly_moderate_report", { p_report_type: reportType, p_report_id: reportId, p_action: action, p_reason: reason, p_suspend_hours: suspendHours });
    if (moderationError) return json(403, { error: moderationError.message });
    if (targetId && (action === "user_banned" || action === "user_suspended")) {
      const duration = action === "user_banned" ? "876000h" : String(suspendHours) + "h";
      const { error } = await admin.auth.admin.updateUserById(targetId, { ban_duration: duration });
      if (error) return json(502, { error: "Database restriction is active, but Auth ban synchronization failed. Retry this moderation action.", details: error.message, authBanPending: true });
    } else if (targetId && action === "user_restored") {
      const { error } = await admin.auth.admin.updateUserById(targetId, { ban_duration: "none" });
      if (error) return json(502, { error: "Database restriction was lifted, but Auth ban synchronization failed. Retry the restoration.", details: error.message, authUnbanPending: true });
    }
    return json(200, { success: true, targetId });
  } catch (error) {
    return json(500, { error: error instanceof Error ? error.message : "Moderation action failed." });
  }
});
