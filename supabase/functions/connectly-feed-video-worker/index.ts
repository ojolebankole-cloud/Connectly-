import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const url = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const accountId = Deno.env.get("CLOUDFLARE_ACCOUNT_ID") ?? "";
const apiToken = Deno.env.get("CLOUDFLARE_STREAM_API_TOKEN") ?? "";
const customerCode = Deno.env.get("CLOUDFLARE_STREAM_CUSTOMER_CODE") ?? "";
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

function json(status: number, body: Record<string, unknown>) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

async function cloudflareRequest(path: string, init: RequestInit = {}) {
  return await fetch(`https://api.cloudflare.com/client/v4/accounts/${accountId}/stream${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${apiToken}`, ...(init.headers ?? {}) },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405, { error: "Method not allowed." });
  if (!await validCronSecret(req.headers.get("x-connectly-cron-secret") ?? "")) {
    return json(401, { error: "Unauthorized." });
  }
  if (!url || !serviceKey) return json(503, { error: "Supabase worker configuration is incomplete." });
  if (!accountId || !apiToken || !customerCode) {
    return json(200, {
      success: true,
      configured: false,
      queued: true,
      message: "Cloudflare Stream account ID, API token and customer code are not all configured; video jobs remain queued and original MP4 playback remains available.",
    });
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: jobs, error: claimError } = await admin.rpc("connectly_claim_feed_video_jobs", { p_limit: 1 });
  if (claimError) return json(500, { error: "Could not claim a feed video job." });

  let ready = 0;
  let processing = 0;
  let failed = 0;
  for (const job of (jobs ?? []) as Array<Record<string, unknown>>) {
    const mediaId = String(job.media_id);
    const ownerId = String(job.owner_id);
    let newlyCreatedAssetId: string | null = null;
    try {
      const existingAssetId = typeof job.provider_asset_id === "string" ? job.provider_asset_id : null;
      if (existingAssetId) {
        const response = await cloudflareRequest(`/${encodeURIComponent(existingAssetId)}`);
        const payload = await response.json().catch(() => ({}));
        if (!response.ok || payload?.success !== true) {
          throw new Error(`Cloudflare status check failed (${response.status}).`);
        }
        const asset = payload.result ?? {};
        if (asset.readyToStream === true || asset?.status?.state === "ready") {
          const { error } = await admin.rpc("connectly_finish_feed_video_job", {
            p_media_id: mediaId, p_status: "ready", p_provider_asset_id: existingAssetId,
            p_error: null, p_owner_id: ownerId,
          });
          if (error) throw new Error("Could not persist the completed video rendition.");
          ready++;
        } else if (asset?.status?.state === "error") {
          const reason = String(asset?.status?.errorReasonText ?? asset?.status?.errorReasonCode ?? "unknown processing error");
          const { error } = await admin.rpc("connectly_finish_feed_video_job", {
            p_media_id: mediaId, p_status: "failed", p_provider_asset_id: existingAssetId,
            p_error: "Cloudflare could not process this video: " + reason, p_owner_id: ownerId,
          });
          if (error) throw new Error("Could not record the video processing failure.");
          failed++;
        } else {
          const { error } = await admin.rpc("connectly_finish_feed_video_job", {
            p_media_id: mediaId, p_status: "processing", p_provider_asset_id: existingAssetId,
            p_error: null, p_owner_id: ownerId,
          });
          if (error) throw new Error("Could not schedule the next processing check.");
          processing++;
        }
        continue;
      }

      const { data: signed, error: signError } = await admin.storage
        .from("feed-media").createSignedUrl(String(job.storage_path), 900);
      if (signError || !signed?.signedUrl) throw new Error("Could not create a temporary source-video URL.");
      const source = await fetch(signed.signedUrl);
      if (!source.ok) throw new Error(`Could not read the source video (${source.status}).`);
      const videoBytes = await source.arrayBuffer();
      if (videoBytes.byteLength < 1 || videoBytes.byteLength > 52_428_800) {
        throw new Error("The source video is outside the supported 50 MB processing limit.");
      }

      const mimeType = String(job.mime_type ?? "video/mp4");
      const extension = mimeType === "video/quicktime" ? "mov" : mimeType === "video/webm" ? "webm" : "mp4";
      const meta = { application: "Connectly", media_id: mediaId, post_id: String(job.post_id), owner_id: ownerId };
      const durationMs = Number(job.duration_ms);
      const maxDurationSeconds = Number.isFinite(durationMs) && durationMs > 0
        ? Math.min(36_000, Math.max(1, Math.ceil(durationMs / 1000) + 2))
        : -1;
      const directUpload = await cloudflareRequest("/direct_upload", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          maxDurationSeconds,
          expiry: new Date(Date.now() + 15 * 60 * 1000).toISOString(),
          creator: ownerId,
          meta,
          requireSignedURLs: true,
          thumbnailTimestampPct: 0.01,
        }),
      });
      const directPayload = await directUpload.json().catch(() => ({}));
      const uploadUrl = directPayload?.result?.uploadURL;
      newlyCreatedAssetId = typeof directPayload?.result?.uid === "string" ? directPayload.result.uid : null;
      if (!directUpload.ok || directPayload?.success !== true || typeof uploadUrl !== "string" || !newlyCreatedAssetId) {
        throw new Error(`Could not create a private Cloudflare upload URL (${directUpload.status}).`);
      }

      const form = new FormData();
      form.append("file", new Blob([videoBytes], { type: mimeType }), `connectly-${mediaId}.${extension}`);
      const uploaded = await fetch(uploadUrl, { method: "POST", body: form });
      if (!uploaded.ok) throw new Error(`Cloudflare rejected the uploaded video (${uploaded.status}).`);

      const { error } = await admin.rpc("connectly_finish_feed_video_job", {
        p_media_id: mediaId, p_status: "processing", p_provider_asset_id: newlyCreatedAssetId,
        p_error: null, p_owner_id: ownerId,
      });
      if (error) throw new Error("The provider asset was created but its ID could not be saved.");
      processing++;
    } catch (error) {
      // A one-time upload URL may already have created a provider asset. Try to
      // delete it immediately; if that fails, the SQL failure path durably
      // queues the provider UID for cleanup and prevents a blind re-upload.
      if (newlyCreatedAssetId) {
        const cleanup = await cloudflareRequest(`/${encodeURIComponent(newlyCreatedAssetId)}`, { method: "DELETE" });
        if (!cleanup.ok && cleanup.status !== 404) {
          await admin.rpc("connectly_finish_feed_video_job", {
            p_media_id: mediaId, p_status: "failed", p_provider_asset_id: newlyCreatedAssetId,
            p_error: "Cloudflare could not process this video: upload cleanup failed", p_owner_id: ownerId,
          });
          failed++;
          continue;
        }
      }
      await admin.rpc("connectly_finish_feed_video_job", {
        p_media_id: mediaId, p_status: "failed",
        p_provider_asset_id: typeof job.provider_asset_id === "string" ? job.provider_asset_id : null,
        p_error: error instanceof Error ? error.message : "Video processing failed.",
        p_owner_id: ownerId,
      });
      failed++;
    }
  }
  return json(200, { success: failed === 0, configured: true, claimed: (jobs ?? []).length, ready, processing, failed });
});
