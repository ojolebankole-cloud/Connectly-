const actionEncoder = new TextEncoder();
const actionB64 = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
const actionUnb64 = (value: string) => {
  const padded = value.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - value.length % 4) % 4);
  return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0));
};
export async function createCallActionToken(callId: string, userId: string, secret: string) {
  const exp = Math.floor(Date.now() / 1000) + 120;
  const payload = actionB64(actionEncoder.encode(JSON.stringify({
    v: 1, callId, userId, exp, nonce: crypto.randomUUID(),
  })));
  const key = await crypto.subtle.importKey(
    "raw", actionEncoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, actionEncoder.encode(payload));
  return `${payload}.${actionB64(new Uint8Array(signature))}`;
}
export async function verifyCallActionToken(token: string, secret: string) {
  const parts = token.split(".");
  if (parts.length !== 2) return null;
  const key = await crypto.subtle.importKey(
    "raw", actionEncoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"],
  );
  const valid = await crypto.subtle.verify("HMAC", key, actionUnb64(parts[1]), actionEncoder.encode(parts[0]));
  if (!valid) return null;
  const payload = JSON.parse(new TextDecoder().decode(actionUnb64(parts[0])));
  if (payload?.v !== 1 || typeof payload.callId !== "string" ||
      typeof payload.userId !== "string" || typeof payload.nonce !== "string" ||
      typeof payload.exp !== "number" || payload.exp < Math.floor(Date.now() / 1000)) return null;
  return payload as { v: number; callId: string; userId: string; exp: number; nonce: string };
}
