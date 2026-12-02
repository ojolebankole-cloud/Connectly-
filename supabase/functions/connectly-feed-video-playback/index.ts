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
    headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "private, no-store" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { error: "Method not allowed." });

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  if (!token || !url || !anonKey) return json(401, { error: "Authentication required." });

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return json(401, { error: "Your session is no longer valid." });
    const body = await req.json().catch(() => ({}));
    const mediaId = typeof body?.media_id === "string" ? body.media_id : "";
    const platform = typeof body?.platform === "string" ? body.platform : "other";
    if (!mediaId) return json(400, { error: "A feed media ID is required." });

    // The caller-scoped query deliberately uses the user's JWT and RLS. A
    // guessed media UUID cannot reveal a private post or obtain a playback URL.
    const { data: media, error: mediaError } = await userClient.from("post_media")
      .select("id,storage_path,media_type,transcode_status,playback_provider,provider_asset_id,posts!inner(id,author_id,visibility)")
      .eq("id", mediaId)
      .eq("media_type", "video")
      .maybeSingle();
    if (mediaError || !media) return json(404, { error: "This video is unavailable." });

    const accountId = Deno.env.get("CLOUDFLARE_ACCOUNT_ID") ?? "";
    const apiToken = Deno.env.get("CLOUDFLARE_STREAM_API_TOKEN") ?? "";
    const customerCode = Deno.env.get("CLOUDFLARE_STREAM_CUSTOMER_CODE") ?? "";
    const canUseHls = platform !== "windows" && platform !== "linux" && platform !== "other";
    let posterUrl: string | null = null;
    if (accountId && apiToken && customerCode && media.playback_provider === "cloudflare_stream" &&
        media.transcode_status === "ready" && typeof media.provider_asset_id === "string") {
      const expiry = Math.floor(Date.now() / 1000) + 3600;
      const response = await fetch(
        `https://api.cloudflare.com/client/v4/accounts/${accountId}/stream/${encodeURIComponent(media.provider_asset_id)}/token`,
        {
          method: "POST",
          headers: { Authorization: `Bearer ${apiToken}`, "Content-Type": "application/json" },
          body: JSON.stringify({ exp: expiry }),
        },
      );
      const payload = await response.json().catch(() => ({}));
      const playbackToken = payload?.result?.token;
      if (response.ok && payload?.success === true && typeof playbackToken === "string") {
        const base = `https://customer-${customerCode}.cloudflarestream.com/${playbackToken}`;
        posterUrl = `${base}/thumbnails/thumbnail.jpg`;
        if (canUseHls) {
          return json(200, {
            url: `${base}/manifest/video.m3u8`,
            poster_url: posterUrl,
            format: "hls",
            adaptive: true,
            expires_at: new Date(expiry * 1000).toISOString(),
          });
        }
      }
    }

    // Progressive MP4 remains the compatible fallback for Windows desktop,
    // provider setup gaps and videos still being processed.
    const { data: signed, error: signedError } = await userClient.storage
      .from("feed-media").createSignedUrl(media.storage_path, 3600);
    if (signedError || !signed?.signedUrl) return json(404, { error: "Video playback is unavailable." });
    return json(200, { url: signed.signedUrl, poster_url: posterUrl, format: "mp4", adaptive: false });
  } catch (_) {
    return json(500, { error: "Could not prepare secure video playback." });
  }
});
