import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const accountId = Deno.env.get("CLOUDFLARE_ACCOUNT_ID") ?? "";
const streamToken = Deno.env.get("CLOUDFLARE_STREAM_API_TOKEN") ?? "";
const expectedSecretHash = "a887395e539da46b0001850618cad1fb4083408444c39ef2383253da23d164b6";

async function validCronSecret(value: string): Promise<boolean> {
  if (!value) return false;
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  const actual = Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
  let mismatch = actual.length ^ expectedSecretHash.length;
  for (let i = 0; i < Math.min(actual.length, expectedSecretHash.length); i++) {
    mismatch |= actual.charCodeAt(i) ^ expectedSecretHash.charCodeAt(i);
  }
  return mismatch === 0;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return Response.json({ error: "Method not allowed." }, { status: 405 });
  if (!await validCronSecret(req.headers.get("x-connectly-cron-secret") ?? "")) {
    return Response.json({ error: "Unauthorized." }, { status: 401 });
  }
  if (!url || !serviceKey) return Response.json({ error: "Cleanup configuration is incomplete." }, { status: 503 });

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const providerConfigured = Boolean(accountId && streamToken);
  const { data: jobs, error: claimError } = await admin.rpc("connectly_claim_media_deletion_jobs", {
    p_limit: 200,
    p_include_provider_assets: providerConfigured,
  });
  if (claimError) return Response.json({ error: "Could not claim media deletion jobs." }, { status: 500 });

  let queuedRemoved = 0;
  let queuedFailed = 0;
  for (const job of (jobs ?? []) as Array<Record<string, unknown>>) {
    const id = Number(job.id);
    try {
      if (typeof job.provider_asset_id === "string" && job.provider_asset_id.length > 0) {
        const response = await fetch(
          `https://api.cloudflare.com/client/v4/accounts/${accountId}/stream/${encodeURIComponent(job.provider_asset_id)}`,
          { method: "DELETE", headers: { Authorization: `Bearer ${streamToken}` } },
        );
        if (!response.ok && response.status !== 404) throw new Error(`Cloudflare asset deletion failed (${response.status}).`);
      } else if (typeof job.bucket_id === "string" && typeof job.object_path === "string") {
        const { error } = await admin.storage.from(job.bucket_id).remove([job.object_path]);
        if (error) throw new Error(error.message);
      }
      const { error: finishError } = await admin.rpc("connectly_finish_media_deletion_job", {
        p_id: id, p_success: true, p_error: null,
      });
      if (finishError) throw new Error("Could not acknowledge the media deletion job.");
      queuedRemoved++;
    } catch (error) {
      await admin.rpc("connectly_finish_media_deletion_job", {
        p_id: id, p_success: false,
        p_error: error instanceof Error ? error.message : "Media deletion failed.",
      });
      queuedFailed++;
    }
  }

  const { data: items, error: orphanError } = await admin.rpc("connectly_claim_media_cleanup_candidates", { p_limit: 200 });
  if (orphanError) return Response.json({ error: "Could not enumerate orphaned media." }, { status: 500 });
  const byBucket = new Map<string, string[]>();
  for (const row of (items ?? []) as Array<{ bucket_id: string; name: string }>) {
    if (!row.bucket_id || !row.name) continue;
    const paths = byBucket.get(row.bucket_id) ?? [];
    paths.push(row.name);
    byBucket.set(row.bucket_id, paths);
  }
  let orphanRemoved = 0;
  const failures: string[] = [];
  for (const [bucket, paths] of byBucket) {
    for (let i = 0; i < paths.length; i += 100) {
      const batch = paths.slice(i, i + 100);
      const { error } = await admin.storage.from(bucket).remove(batch);
      if (error) failures.push(`${bucket}: ${error.message}`);
      else orphanRemoved += batch.length;
    }
  }

  return Response.json({
    success: queuedFailed === 0 && failures.length === 0,
    providerConfigured,
    queuedJobsClaimed: (jobs ?? []).length,
    queuedRemoved,
    queuedFailed,
    orphanCandidates: (items ?? []).length,
    orphanRemoved,
    failedBuckets: failures.length,
    failures,
  });
});
