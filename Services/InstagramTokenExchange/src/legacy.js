/**
 * Legacy Instagram Login code exchange (graph.instagram.com / api.instagram.com).
 * Kept intact for backward compatibility during Unified Login migration.
 */

const LEGACY_ALLOWED_REDIRECT = "http://127.0.0.1:8765/oauth/callback";

export async function handleLegacyExchange(request, env) {
  const appSecret = env.INSTAGRAM_APP_SECRET;
  const appId = env.INSTAGRAM_APP_ID || "29012597965101326";
  if (!appSecret) {
    return { status: 500, body: { error: "server_misconfigured" } };
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return { status: 400, body: { error: "invalid_json" } };
  }

  const code = typeof body.code === "string" ? body.code.replace(/#_$/, "") : "";
  const redirectUri = typeof body.redirect_uri === "string" ? body.redirect_uri : "";
  const clientId = typeof body.client_id === "string" ? body.client_id : "";

  if (!code || !redirectUri) {
    return { status: 400, body: { error: "missing_parameters" } };
  }
  if (redirectUri !== LEGACY_ALLOWED_REDIRECT) {
    return { status: 400, body: { error: "redirect_uri_not_allowed" } };
  }
  if (clientId && clientId !== appId) {
    return { status: 400, body: { error: "client_id_mismatch" } };
  }

  const shortLived = await exchangeShortLived({ appId, appSecret, code, redirectUri });
  if (shortLived.error) {
    return {
      status: shortLived.status || 400,
      body: { error: shortLived.error, detail: shortLived.detail },
    };
  }

  const longLived = await exchangeLongLived({
    appSecret,
    accessToken: shortLived.access_token,
  });

  return {
    status: 200,
    body: {
      access_token: longLived.access_token || shortLived.access_token,
      user_id: shortLived.user_id,
      permissions: shortLived.permissions || [],
      expires_in: longLived.expires_in || shortLived.expires_in || null,
      token_type: longLived.token_type || "bearer",
      flow: "instagram_login_legacy",
    },
  };
}

async function exchangeShortLived({ appId, appSecret, code, redirectUri }) {
  const form = new FormData();
  form.set("client_id", appId);
  form.set("client_secret", appSecret);
  form.set("grant_type", "authorization_code");
  form.set("redirect_uri", redirectUri);
  form.set("code", code);

  const res = await fetch("https://api.instagram.com/oauth/access_token", {
    method: "POST",
    body: form,
  });
  const text = await res.text();
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    return { error: "invalid_meta_response", detail: "non_json", status: 502 };
  }

  if (!res.ok) {
    return {
      error: data.error_type || data.error || "token_exchange_failed",
      detail: data.error_message || data.error_description || null,
      status: res.status,
    };
  }

  const row = Array.isArray(data.data) ? data.data[0] : data;
  if (!row?.access_token) {
    return { error: "missing_access_token", status: 502 };
  }

  let permissions = [];
  if (typeof row.permissions === "string") {
    permissions = row.permissions.split(",").map((s) => s.trim()).filter(Boolean);
  } else if (Array.isArray(row.permissions)) {
    permissions = row.permissions;
  }

  return {
    access_token: row.access_token,
    user_id: row.user_id != null ? String(row.user_id) : undefined,
    permissions,
    expires_in: row.expires_in,
  };
}

async function exchangeLongLived({ appSecret, accessToken }) {
  const url = new URL("https://graph.instagram.com/access_token");
  url.searchParams.set("grant_type", "ig_exchange_token");
  url.searchParams.set("client_secret", appSecret);
  url.searchParams.set("access_token", accessToken);
  const res = await fetch(url.toString());
  if (!res.ok) return {};
  try {
    return await res.json();
  } catch {
    return {};
  }
}
