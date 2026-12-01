import {
  createOAuthSession,
  loadSession,
  saveSession,
  resolveSessionByState,
  assertClientProof,
  isExpired,
  publicSessionView,
  issueApiCredential,
  assertCredential,
  revokeCredential,
  SESSION_TTL_MS,
  CREDENTIAL_TTL_MS,
} from "./session.js";
import {
  exchangeCodeForSuat,
  fetchClientBusinessId,
  fetchAssignedInstagramAccounts,
  proxyGraphRequest,
} from "./graph.js";
import { tryClaim, claimSessionStatus } from "./kv_claim.js";

export const DEFAULT_CONFIG_ID = "1696582119148070";
export const DEFAULT_HTTPS_REDIRECT =
  "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback";

function requireKv(env) {
  if (!env.OAUTH_SESSIONS) {
    return { status: 500, body: { error: "kv_unavailable", detail: "Bind OAUTH_SESSIONS KV namespace before Unified Login deploy" } };
  }
  return null;
}

export async function handleCreateSession(request, env) {
  const kvErr = requireKv(env);
  if (kvErr) return kvErr;

  const metaAppId = env.INSTAGRAM_APP_ID || env.META_APP_ID || "29012597965101326";
  const configId = env.UNIFIED_CONFIG_ID || DEFAULT_CONFIG_ID;
  const redirectUri = env.UNIFIED_REDIRECT_URI || DEFAULT_HTTPS_REDIRECT;

  const created = await createOAuthSession(env.OAUTH_SESSIONS, {
    configId,
    redirectUri,
    metaAppId,
  });

  return {
    status: 200,
    body: {
      session_id: created.sessionId,
      state: created.state,
      client_proof: created.clientProof,
      login_url: created.loginUrl,
      redirect_uri: redirectUri,
      config_id: configId,
      expires_at: created.expiresAt,
    },
  };
}

export async function handleGetSession(request, env, sessionId) {
  const kvErr = requireKv(env);
  if (kvErr) return kvErr;

  const proof = request.headers.get("x-client-proof") || "";
  const record = await loadSession(env.OAUTH_SESSIONS, sessionId);
  if (!record) {
    return { status: 404, body: { error: "session_not_found" } };
  }
  if (!(await assertClientProof(record, proof))) {
    return { status: 401, body: { error: "unauthorized" } };
  }
  if (record.status === "pending" && isExpired(record)) {
    record.status = "expired";
    record.error = "oauth_session_expired";
    await saveSession(env.OAUTH_SESSIONS, record, 300);
  }
  return { status: 200, body: publicSessionView(record) };
}

/**
 * Complete handshake after browser callback succeeded.
 * Issues API credential (not SUAT) once when status becomes authorized.
 */
export async function handleCompleteSession(request, env, sessionId) {
  const kvErr = requireKv(env);
  if (kvErr) return kvErr;

  let body = {};
  try {
    body = await request.json();
  } catch {
    body = {};
  }
  const proof = body.client_proof || request.headers.get("x-client-proof") || "";
  const selectedId = typeof body.selected_instagram_account_id === "string"
    ? body.selected_instagram_account_id
    : null;

  const record = await loadSession(env.OAUTH_SESSIONS, sessionId);
  if (!record) return { status: 404, body: { error: "session_not_found" } };
  if (!(await assertClientProof(record, proof))) {
    return { status: 401, body: { error: "unauthorized" } };
  }
  if (record.status === "pending" && isExpired(record)) {
    return { status: 410, body: { error: "oauth_session_expired" } };
  }
  if (record.status === "failed" || record.status === "denied") {
    return { status: 400, body: { error: record.status, detail: record.error } };
  }
  if (record.status !== "authorized" && record.status !== "credential_issued") {
    return { status: 409, body: { error: "not_ready", status: record.status } };
  }

  if (selectedId) {
    const allowed = (record.instagramAccounts || []).some((a) => a.id === selectedId);
    if (!allowed) {
      return { status: 400, body: { error: "instagram_account_not_shared" } };
    }
    record.selectedInstagramAccountId = selectedId;
  } else if (!record.selectedInstagramAccountId && (record.instagramAccounts || []).length === 1) {
    record.selectedInstagramAccountId = record.instagramAccounts[0].id;
  }

  if ((record.instagramAccounts || []).length === 0) {
    return { status: 400, body: { error: "missing_instagram_account" } };
  }
  if ((record.instagramAccounts || []).length > 1 && !record.selectedInstagramAccountId) {
    return {
      status: 409,
      body: {
        error: "multiple_instagram_accounts",
        instagram_accounts: record.instagramAccounts,
      },
    };
  }

  if (record.status === "credential_issued" && record.credentialId) {
    // Replay-safe: do not re-issue secrets. Client must disconnect and reconnect.
    return {
      status: 200,
      body: {
        ...publicSessionView(record),
        credential_reissued: false,
        note: "Credential already issued for this session; reconnect to obtain a new one.",
      },
    };
  }

  // Persist account selection before claim so concurrent completes share the same selection.
  if (record.status === "authorized") {
    await saveSession(env.OAUTH_SESSIONS, record, Math.ceil(SESSION_TTL_MS / 1000));
  }

  // SUAT still on record until promotion.
  if (!record.suat) {
    return { status: 500, body: { error: "suat_missing" } };
  }

  // Single-flight issuance: authorized → issuing (losers get 409).
  const claimed = await claimSessionStatus(
    env.OAUTH_SESSIONS,
    sessionId,
    "authorized",
    "issuing",
    saveSession,
    loadSession,
    Math.ceil(SESSION_TTL_MS / 1000)
  );
  if (!claimed) {
    const latest = await loadSession(env.OAUTH_SESSIONS, sessionId);
    if (latest?.status === "credential_issued") {
      return {
        status: 200,
        body: {
          ...publicSessionView(latest),
          credential_reissued: false,
          note: "Credential already issued for this session; reconnect to obtain a new one.",
        },
      };
    }
    return { status: 409, body: { error: "credential_issue_in_progress" } };
  }

  if (!claimed.suat) {
    claimed.status = "authorized";
    claimed.statusClaim = null;
    await saveSession(env.OAUTH_SESSIONS, claimed, Math.ceil(SESSION_TTL_MS / 1000));
    return { status: 500, body: { error: "suat_missing" } };
  }

  // Ensure selection survived the claim reload.
  if (selectedId) {
    claimed.selectedInstagramAccountId = selectedId;
  } else if (!claimed.selectedInstagramAccountId && (claimed.instagramAccounts || []).length === 1) {
    claimed.selectedInstagramAccountId = claimed.instagramAccounts[0].id;
  }

  const issued = await issueApiCredential(env.OAUTH_SESSIONS, claimed);
  claimed.status = "credential_issued";
  claimed.statusClaim = null;
  await saveSession(env.OAUTH_SESSIONS, claimed, Math.ceil(CREDENTIAL_TTL_MS / 1000));

  return {
    status: 200,
    body: {
      ...publicSessionView(claimed),
      credential_id: issued.credentialId,
      credential_secret: issued.credentialSecret,
      // SUAT intentionally omitted.
    },
  };
}

export async function handleOAuthCallback(request, env) {
  const kvErr = requireKv(env);
  if (kvErr) {
    return htmlResponse(500, "Server misconfigured (KV).");
  }

  const url = new URL(request.url);
  const state = url.searchParams.get("state") || "";
  const code = (url.searchParams.get("code") || "").replace(/#_$/, "");
  const error = url.searchParams.get("error");
  const errorDescription = url.searchParams.get("error_description");

  const record = await resolveSessionByState(env.OAUTH_SESSIONS, state);
  if (!record) {
    return htmlResponse(400, "Invalid or unknown OAuth state.");
  }
  if (isExpired(record)) {
    record.status = "expired";
    record.error = "oauth_session_expired";
    await saveSession(env.OAUTH_SESSIONS, record, 300);
    return htmlResponse(410, "OAuth session expired. Return to the app and try again.");
  }
  if (record.consumedAt || record.status !== "pending") {
    return htmlResponse(409, "OAuth code already used (replay blocked).");
  }

  // Bind redirect URI exactly as session created.
  const expectedRedirect = record.redirectUri || DEFAULT_HTTPS_REDIRECT;
  if (`${url.origin}${url.pathname}` !== new URL(expectedRedirect).origin + new URL(expectedRedirect).pathname) {
    // Same worker path is required; reject unexpected hosts.
    record.status = "failed";
    record.error = "redirect_mismatch";
    await saveSession(env.OAUTH_SESSIONS, record, 300);
    return htmlResponse(400, "Redirect URI mismatch.");
  }

  // Single-flight consume lock (KV best-effort) before touching the authorization code.
  const consumeClaim = await tryClaim(
    env.OAUTH_SESSIONS,
    `lock:consume:${state}`,
    Math.ceil(SESSION_TTL_MS / 1000)
  );
  if (!consumeClaim) {
    return htmlResponse(409, "OAuth callback already in progress or completed.");
  }

  // Re-load after claim to reduce TOCTOU window.
  const locked = await loadSession(env.OAUTH_SESSIONS, record.sessionId);
  if (!locked || locked.consumedAt || locked.status !== "pending") {
    return htmlResponse(409, "OAuth code already used (replay blocked).");
  }

  if (error) {
    locked.status = error === "access_denied" ? "denied" : "failed";
    locked.error = errorDescription || error;
    locked.consumedAt = Date.now();
    await saveSession(env.OAUTH_SESSIONS, locked, 600);
    return htmlResponse(200, "Authorization cancelled or failed. You can close this window and return to Instagram AI Studio.");
  }

  if (!code) {
    locked.status = "failed";
    locked.error = "missing_code";
    locked.consumedAt = Date.now();
    await saveSession(env.OAUTH_SESSIONS, locked, 600);
    return htmlResponse(400, "Missing authorization code.");
  }

  // Mark consumed before exchange to reduce replay window.
  locked.consumedAt = Date.now();
  locked.status = "exchanging";
  await saveSession(env.OAUTH_SESSIONS, locked, Math.ceil(SESSION_TTL_MS / 1000));

  const metaAppId = env.INSTAGRAM_APP_ID || env.META_APP_ID || "29012597965101326";
  // Unified Login requires Meta App Secret. Existing Wrangler secret name is reused;
  // value must be the Meta App Secret (do not change secret remotely in this phase).
  const metaAppSecret = env.INSTAGRAM_APP_SECRET;
  if (!metaAppSecret) {
    locked.status = "failed";
    locked.error = "server_misconfigured";
    await saveSession(env.OAUTH_SESSIONS, locked, 600);
    return htmlResponse(500, "Server misconfigured.");
  }

  const exchanged = await exchangeCodeForSuat({
    metaAppId,
    metaAppSecret,
    code,
    redirectUri: locked.redirectUri || expectedRedirect,
  });
  if (exchanged.error) {
    locked.status = "failed";
    locked.error = exchanged.detail
      ? `${exchanged.error}: ${exchanged.detail}`
      : exchanged.error;
    await saveSession(env.OAUTH_SESSIONS, locked, 600);
    return htmlResponse(
      400,
      "Token exchange failed. Return to the app and try Connect again. If this persists, confirm the Meta App Secret matches the App Dashboard."
    );
  }

  const business = await fetchClientBusinessId(exchanged.access_token);
  if (business.error) {
    locked.status = "failed";
    locked.error = business.error;
    await saveSession(env.OAUTH_SESSIONS, locked, 600);
    return htmlResponse(400, "Could not resolve client business ID.");
  }

  const accounts = await fetchAssignedInstagramAccounts(exchanged.access_token);
  if (accounts.error) {
    locked.status = "failed";
    locked.error = accounts.error;
    await saveSession(env.OAUTH_SESSIONS, locked, 600);
    return htmlResponse(400, "Could not list Instagram accounts.");
  }

  locked.suat = exchanged.access_token;
  locked.clientBusinessId = business.client_business_id;
  locked.instagramAccounts = accounts.accounts || [];
  if (locked.instagramAccounts.length === 1) {
    locked.selectedInstagramAccountId = locked.instagramAccounts[0].id;
  }
  locked.status = locked.instagramAccounts.length === 0 ? "failed" : "authorized";
  if (locked.instagramAccounts.length === 0) {
    locked.error = "missing_instagram_account";
    locked.suat = null;
  }
  locked.expiresAt = Date.now() + SESSION_TTL_MS;
  await saveSession(env.OAUTH_SESSIONS, locked, Math.ceil(SESSION_TTL_MS / 1000));

  const msg = locked.status === "authorized"
    ? "Authorization complete. Return to Instagram AI Studio — you can close this window."
    : "No Instagram professional account was shared. Return to the app and try again.";
  return htmlResponse(200, msg);
}

export async function handleProxy(request, env) {
  const kvErr = requireKv(env);
  if (kvErr) return kvErr;

  const credentialId = request.headers.get("x-credential-id") || "";
  const credentialSecret = request.headers.get("x-credential-secret") || "";
  const cred = await assertCredential(env.OAUTH_SESSIONS, credentialId, credentialSecret);
  if (!cred || !cred.suat) {
    return { status: 401, body: { error: "unauthorized_or_revoked" } };
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return { status: 400, body: { error: "invalid_json" } };
  }
  const path = typeof body.path === "string" ? body.path : "";
  const query = body.query && typeof body.query === "object" ? body.query : {};
  const method = typeof body.method === "string" ? body.method : "GET";

  const assignedAccountIds = (cred.instagramAccounts || []).map((a) => a.id);
  const result = await proxyGraphRequest({
    suat: cred.suat,
    method,
    path,
    query,
    assignedAccountIds,
  });
  return result;
}

export async function handleDisconnect(request, env) {
  const kvErr = requireKv(env);
  if (kvErr) return kvErr;
  let body = {};
  try {
    body = await request.json();
  } catch {
    body = {};
  }
  const credentialId = body.credential_id || request.headers.get("x-credential-id") || "";
  const credentialSecret = body.credential_secret || request.headers.get("x-credential-secret") || "";
  const cred = await assertCredential(env.OAUTH_SESSIONS, credentialId, credentialSecret);
  if (!cred) {
    return { status: 401, body: { error: "unauthorized_or_revoked" } };
  }
  await revokeCredential(env.OAUTH_SESSIONS, credentialId);
  return { status: 200, body: { revoked: true } };
}

function htmlResponse(status, message) {
  const html = `<!doctype html><html><head><meta charset="utf-8"><title>Instagram AI Studio</title></head>
<body style="font-family:-apple-system,BlinkMacSystemFont,sans-serif;padding:40px;max-width:520px">
<h2>Instagram AI Studio</h2>
<p>${escapeHtml(message)}</p>
</body></html>`;
  return new Response(html, {
    status,
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function escapeHtml(s) {
  return String(s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}
