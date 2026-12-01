import { redactSensitive } from "./crypto.js";

export const GRAPH_API_VERSION = "v27.0";
export const GRAPH_BASE = `https://graph.facebook.com/${GRAPH_API_VERSION}`;

/**
 * Exchange authorization code for SUAT.
 * For dialog/oauth redirects, Meta requires redirect_uri to match the Login dialog exactly
 * (OAuthException / subcode 36008 if missing or mismatched). Unified Login docs sometimes omit
 * it for JS SDK embedded flows; our desktop HTTPS callback uses the classic redirect grant.
 */
export async function exchangeCodeForSuat({ metaAppId, metaAppSecret, code, redirectUri }) {
  const url = new URL(`${GRAPH_BASE}/oauth/access_token`);
  url.searchParams.set("client_id", metaAppId);
  url.searchParams.set("client_secret", metaAppSecret);
  url.searchParams.set("code", code);
  if (redirectUri) {
    url.searchParams.set("redirect_uri", redirectUri);
  }

  const res = await fetch(url.toString(), { method: "GET" });
  const text = await res.text();
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    return { error: "invalid_meta_response", detail: "non_json", status: 502 };
  }
  if (!res.ok) {
    const errObj = data.error || {};
    const message = errObj.message || data.error_description || null;
    const type = errObj.type || (typeof data.error === "string" ? data.error : null) || "token_exchange_failed";
    const subcode = errObj.error_subcode != null ? String(errObj.error_subcode) : null;
    return {
      error: type,
      detail: redactSensitive(
        [message, subcode ? `subcode=${subcode}` : null].filter(Boolean).join(" | ")
      ),
      status: res.status,
    };
  }
  if (!data.access_token) {
    return { error: "missing_access_token", status: 502 };
  }
  return {
    access_token: data.access_token,
    token_type: data.token_type,
    expires_in: data.expires_in,
  };
}

export async function fetchClientBusinessId(suat) {
  const url = new URL(`${GRAPH_BASE}/me`);
  url.searchParams.set("fields", "client_business_id");
  url.searchParams.set("access_token", suat);
  const res = await fetch(url.toString());
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    return {
      error: "client_business_lookup_failed",
      detail: redactSensitive(data.error?.message),
      status: res.status,
    };
  }
  return {
    client_business_id: data.client_business_id != null ? String(data.client_business_id) : null,
    id: data.id != null ? String(data.id) : null,
  };
}

export async function fetchAssignedInstagramAccounts(suat) {
  const url = new URL(`${GRAPH_BASE}/me/assigned_instagram_accounts`);
  url.searchParams.set("fields", "id,username");
  url.searchParams.set("access_token", suat);
  const res = await fetch(url.toString());
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    return {
      error: "instagram_accounts_lookup_failed",
      detail: redactSensitive(data.error?.message),
      status: res.status,
    };
  }
  const accounts = Array.isArray(data.data)
    ? data.data.map((row) => ({
        id: String(row.id),
        username: row.username != null ? String(row.username) : null,
      }))
    : [];
  return { accounts };
}

const ACCOUNT_SUFFIXES = new Set(["media", "insights"]);
const BLOCKED_SUBSTRINGS = [
  "content_publishing",
  "messages",
  "conversations",
  "adaccounts",
  "ads_archive",
  "act_",
  "oauth",
  "access_token",
  "debug_token",
  "assigned_instagram_accounts",
];

/**
 * Restrict proxy paths to Instagram professional accounts bound to this credential.
 * Allows (read-only GET):
 *   {igId}
 *   {igId}/media
 *   {igId}/insights
 *   {mediaId}            (owner must be an assigned IG account)
 *   {mediaId}/insights   (owner must be an assigned IG account)
 */
export async function assertProxyPathAllowed({ suat, path, assignedAccountIds }) {
  const cleaned = String(path || "").replace(/^\/+/, "");
  if (!cleaned || cleaned.includes("..") || cleaned.includes("://") || cleaned.includes("?")) {
    return { ok: false, error: "invalid_path" };
  }
  const lower = cleaned.toLowerCase();
  if (BLOCKED_SUBSTRINGS.some((b) => lower.includes(b))) {
    return { ok: false, error: "capability_blocked" };
  }
  if (cleaned === "me" || cleaned.startsWith("me/")) {
    return { ok: false, error: "use_instagram_account_id" };
  }

  const allowed = new Set((assignedAccountIds || []).map(String).filter(Boolean));
  if (allowed.size === 0) {
    return { ok: false, error: "no_assigned_accounts" };
  }

  const parts = cleaned.split("/").filter(Boolean);
  if (parts.length === 0 || parts.length > 2) {
    return { ok: false, error: "path_not_allowlisted" };
  }

  const root = parts[0];
  if (allowed.has(root)) {
    if (parts.length === 1) return { ok: true, path: cleaned };
    if (parts.length === 2 && ACCOUNT_SUFFIXES.has(parts[1])) return { ok: true, path: cleaned };
    return { ok: false, error: "path_not_allowlisted" };
  }

  // Media object or media insights — verify owner is an assigned IG account (IDOR protection).
  if (parts.length === 1 || (parts.length === 2 && parts[1] === "insights")) {
    const owner = await fetchMediaOwnerId(suat, root);
    if (!owner.ok) {
      return { ok: false, error: owner.error || "media_owner_lookup_failed" };
    }
    if (!allowed.has(owner.ownerId)) {
      return { ok: false, error: "account_scope_violation" };
    }
    return { ok: true, path: cleaned };
  }

  return { ok: false, error: "account_scope_violation" };
}

async function fetchMediaOwnerId(suat, mediaId) {
  const url = new URL(`${GRAPH_BASE}/${encodeURIComponent(mediaId)}`);
  url.searchParams.set("fields", "id,owner");
  url.searchParams.set("access_token", suat);
  const res = await fetch(url.toString());
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    return { ok: false, error: "media_owner_lookup_failed" };
  }
  const ownerId = data.owner?.id != null ? String(data.owner.id) : null;
  if (!ownerId) {
    return { ok: false, error: "media_owner_missing" };
  }
  return { ok: true, ownerId };
}

/**
 * Proxy a read-only Graph request after path allowlisting.
 */
export async function proxyGraphRequest({ suat, method, path, query, assignedAccountIds }) {
  const verb = (method || "GET").toUpperCase();
  if (verb !== "GET") {
    return { status: 405, body: { error: "method_not_allowed", detail: "Only GET proxy is enabled in phase 1" } };
  }

  const allowed = await assertProxyPathAllowed({ suat, path, assignedAccountIds });
  if (!allowed.ok) {
    const status = allowed.error === "capability_blocked" ? 403 : 403;
    return { status, body: { error: allowed.error || "forbidden" } };
  }

  const url = new URL(`${GRAPH_BASE}/${allowed.path}`);
  if (query && typeof query === "object") {
    for (const [k, v] of Object.entries(query)) {
      if (k === "access_token") continue;
      if (v != null) url.searchParams.set(k, String(v));
    }
  }
  url.searchParams.set("access_token", suat);

  const res = await fetch(url.toString(), { method: "GET" });
  const text = await res.text();
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    body = { error: "invalid_meta_response", raw: redactSensitive(text.slice(0, 200)) };
  }
  if (body && typeof body === "object" && body.access_token) {
    body = { ...body, access_token: "[REDACTED]" };
  }
  return { status: res.status, body };
}
