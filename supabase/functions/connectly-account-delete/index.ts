import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

function decodeClaims(token: string): Record<string, unknown> {
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("Invalid access token.");
  const normalized = parts[1].replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized.padEnd(Math.ceil(normalized.length / 4) * 4, "=");
  return JSON.parse(atob(padded));
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { error: "Method not allowed." });

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return json(401, { error: "Authentication required." });
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return json(500, { error: "Account deletion is not configured." });

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  try {
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData.user) return json(401, { error: "Your session is no longer valid. Sign in again." });
    const userId = userData.user.id;
    const claims = decodeClaims(token);
    const nowSeconds = Math.floor(Date.now() / 1000);
    const amr = Array.isArray(claims.amr) ? claims.amr as { method?: string; timestamp?: number }[] : [];
    const recentTotp = amr.some((entry) =>
      (entry.method ?? "").toLowerCase().includes("totp") &&
      typeof entry.timestamp === "number" && entry.timestamp <= nowSeconds && nowSeconds - entry.timestamp <= 600
    );
    if (claims.aal !== "aal2") return json(403, { error: "Enable and verify an authenticator before deleting your account." });
    if (!recentTotp) return json(403, { error: "Verify an authenticator code again, then retry within 10 minutes." });
    const body = await req.json().catch(() => ({}));
    if (body?.confirmation !== "DELETE MY CONNECTLY ACCOUNT") {
      return json(400, { error: "The account deletion confirmation phrase does not match." });
    }

    // Delete Cloudflare renditions first. If credentials are absent while the
    // account owns provider assets, fail closed and keep the account intact.
    const { data: videoRows, error: videoError } = await admin.rpc("connectly_list_account_video_assets", { p_user_id: userId });
    if (videoError) throw new Error("Could not enumerate account video renditions and pending provider deletions.");
    const assetIds = [...new Set((videoRows ?? [])
      .map((row: Record<string, unknown>) => row.provider_asset_id)
      .filter((value): value is string => typeof value === "string" && value.length > 0))];
    const cfAccount = Deno.env.get("CLOUDFLARE_ACCOUNT_ID") ?? "";
    const cfToken = Deno.env.get("CLOUDFLARE_STREAM_API_TOKEN") ?? "";
    if (assetIds.length > 0 && (!cfAccount || !cfToken)) {
      return json(503, { error: "This account has adaptive video assets. Configure Cloudflare Stream deletion credentials before deleting the account so those copies are not orphaned." });
    }
    for (const assetId of assetIds) {
      const response = await fetch(
        `https://api.cloudflare.com/client/v4/accounts/${cfAccount}/stream/${encodeURIComponent(assetId)}`,
        { method: "DELETE", headers: { Authorization: `Bearer ${cfToken}` } },
      );
      if (!response.ok && response.status !== 404) {
        throw new Error(`Could not delete an adaptive video asset (${response.status}); the Connectly account remains active.`);
      }
    }

    // Enumerate both Storage owner metadata and the app's known nested path
    // conventions. This catches older objects whose owner_id was not populated.
    const { data: buckets, error: bucketError } = await admin.schema("storage").from("buckets").select("id");
    if (bucketError) throw new Error("Could not enumerate Storage buckets.");
    const bucketIds = (buckets ?? []).map((bucket: { id: string }) => bucket.id);
    const objects = new Map<string, Set<string>>();
    const collect = async (bucketId: string, mode: "owner" | "root" | "nested") => {
      const paths: string[] = [];
      const pageSize = 1000;
      for (let offset = 0; ; offset += pageSize) {
        let query = admin.schema("storage").from("objects").select("name").eq("bucket_id", bucketId);
        if (mode === "owner") query = query.eq("owner_id", userId);
        if (mode === "root") query = query.like("name", `${userId}/%`);
        if (mode === "nested") query = query.like("name", `%/${userId}/%`);
        const { data, error } = await query.range(offset, offset + pageSize - 1);
        if (error) throw new Error(`Could not enumerate ${bucketId} account media: ${error.message}`);
        const page = (data ?? []) as Array<{ name: string }>;
        paths.push(...page.map((row) => row.name));
        if (page.length < pageSize) break;
      }
      const set = objects.get(bucketId) ?? new Set<string>();
      for (const path of paths) set.add(path);
      objects.set(bucketId, set);
    };

    for (const bucketId of bucketIds) {
      await collect(bucketId, "owner");
      await collect(bucketId, "root");
      if (["group-media", "community-media", "connectly-media"].includes(bucketId)) {
        await collect(bucketId, "nested");
      }
    }

    for (const [bucketId, names] of objects.entries()) {
      const paths = [...names];
      for (let i = 0; i < paths.length; i += 100) {
        const { error } = await admin.storage.from(bucketId).remove(paths.slice(i, i + 100));
        if (error) throw new Error(`Could not remove all ${bucketId} files: ${error.message}. Your account remains active; retry after the storage issue is resolved.`);
      }
    }

    const { error: deleteError } = await admin.auth.admin.deleteUser(userId, false);
    if (deleteError) throw new Error(`Cloud media was removed but account deletion failed: ${deleteError.message}`);
    return json(200, { success: true, message: "Your Connectly account and owned cloud media, including adaptive video copies, have been deleted." });
  } catch (error) {
    return json(500, { error: error instanceof Error ? error.message : "Account deletion failed." });
  }
});
