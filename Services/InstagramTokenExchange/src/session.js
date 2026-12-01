import { randomHex, sha256Hex, timingSafeEqualHex } from "./crypto.js";

export const SESSION_TTL_MS = 10 * 60 * 1000; // 10 minutes for OAuth handshake
export const CREDENTIAL_TTL_MS = 60 * 24 * 60 * 60 * 1000; // 60 days for authorized sessions

export function sessionKey(sessionId) {
  return `oauth:${sessionId}`;
}

export function stateKey(state) {
  return `state:${state}`;
}

export function credentialKey(credentialId) {
  return `cred:${credentialId}`;
}

/**
 * Create a pending Unified Login OAuth session.
 * Returns plaintext client_proof once — never store plaintext proof.
 */
export async function createOAuthSession(kv, {
  configId,
  redirectUri,
  metaAppId,
  loginBase = "https://www.facebook.com/dialog/oauth",
}) {
  if (!kv) throw new Error("kv_unavailable");
  const sessionId = randomHex(16);
  const state = randomHex(24);
  const clientProof = randomHex(32);
  const proofHash = await sha256Hex(clientProof);
  const now = Date.now();
  const record = {
    sessionId,
    state,
    proofHash,
    status: "pending",
    configId,
    redirectUri,
    metaAppId,
    createdAt: now,
    expiresAt: now + SESSION_TTL_MS,
    consumedAt: null,
    error: null,
    // Populated after callback — SUAT never returned to clients.
    suat: null,
    clientBusinessId: null,
    instagramAccounts: [],
    selectedInstagramAccountId: null,
    credentialId: null,
  };

  await kv.put(sessionKey(sessionId), JSON.stringify(record), {
    expirationTtl: Math.ceil(SESSION_TTL_MS / 1000) + 60,
  });
  await kv.put(stateKey(state), sessionId, {
    expirationTtl: Math.ceil(SESSION_TTL_MS / 1000) + 60,
  });

  const loginUrl = buildUnifiedLoginURL({
    metaAppId,
    configId,
    redirectUri,
    state,
    loginBase,
  });

  return {
    sessionId,
    state,
    clientProof,
    loginUrl,
    expiresAt: record.expiresAt,
  };
}

/**
 * Build the official Meta Unified Login dialog URL.
 * Template (Meta Dashboard):
 *   https://www.facebook.com/dialog/oauth
 *     ?client_id=<META_APP_ID>
 *     &config_id=<CONFIG_ID>
 *     &display=popup
 *     &override_default_response_type=true
 *     &redirect_uri=<HTTPS_CALLBACK>
 *     &response_type=code
 *     &state=<DYNAMIC_STATE>
 *     &prompt=login
 */
export function buildUnifiedLoginURL({
  metaAppId,
  configId,
  redirectUri,
  state,
  loginBase = "https://www.facebook.com/dialog/oauth",
}) {
  if (!metaAppId || !configId || !redirectUri || !state) {
    throw new Error("missing_oauth_url_parameters");
  }
  // Preserve Meta Dashboard parameter order for easier audit diffs.
  const params = new URLSearchParams([
    ["client_id", metaAppId],
    ["config_id", configId],
    ["display", "popup"],
    ["override_default_response_type", "true"],
    ["redirect_uri", redirectUri],
    ["response_type", "code"],
    ["state", state],
    ["prompt", "login"],
  ]);
  return `${loginBase}?${params.toString()}`;
}

export async function loadSession(kv, sessionId) {
  if (!kv || !sessionId) return null;
  const raw = await kv.get(sessionKey(sessionId));
  if (!raw) return null;
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

export async function saveSession(kv, record, ttlSeconds) {
  await kv.put(sessionKey(record.sessionId), JSON.stringify(record), {
    expirationTtl: ttlSeconds,
  });
}

export async function resolveSessionByState(kv, state) {
  if (!kv || !state) return null;
  const sessionId = await kv.get(stateKey(state));
  if (!sessionId) return null;
  return loadSession(kv, sessionId);
}

export async function assertClientProof(record, clientProof) {
  if (!record?.proofHash || !clientProof) return false;
  const hash = await sha256Hex(clientProof);
  return timingSafeEqualHex(hash, record.proofHash);
}

export function isExpired(record, now = Date.now()) {
  return !record || typeof record.expiresAt !== "number" || now >= record.expiresAt;
}

export function publicSessionView(record) {
  if (!record) return null;
  return {
    session_id: record.sessionId,
    status: record.status,
    expires_at: record.expiresAt,
    config_id: record.configId,
    client_business_id: record.clientBusinessId,
    instagram_accounts: record.instagramAccounts || [],
    selected_instagram_account_id: record.selectedInstagramAccountId,
    authorization_status: record.status === "authorized" ? "authorized" : record.status,
    error: record.error,
    // Never include suat, proofHash, or client_proof.
  };
}

/**
 * Promote authorized OAuth session into a long-lived API credential (not SUAT).
 */
export async function issueApiCredential(kv, record) {
  const credentialId = randomHex(16);
  const credentialSecret = randomHex(32);
  const secretHash = await sha256Hex(credentialSecret);
  const now = Date.now();
  const cred = {
    credentialId,
    secretHash,
    sessionId: record.sessionId,
    suat: record.suat,
    clientBusinessId: record.clientBusinessId,
    instagramAccounts: record.instagramAccounts,
    selectedInstagramAccountId: record.selectedInstagramAccountId,
    configId: record.configId,
    createdAt: now,
    expiresAt: now + CREDENTIAL_TTL_MS,
    revoked: false,
  };
  await kv.put(credentialKey(credentialId), JSON.stringify(cred), {
    expirationTtl: Math.ceil(CREDENTIAL_TTL_MS / 1000),
  });
  record.credentialId = credentialId;
  record.suat = null; // SUAT lives only on credential record after promotion
  await saveSession(kv, record, Math.ceil(CREDENTIAL_TTL_MS / 1000));
  return { credentialId, credentialSecret };
}

export async function loadCredential(kv, credentialId) {
  if (!kv || !credentialId) return null;
  const raw = await kv.get(credentialKey(credentialId));
  if (!raw) return null;
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

export async function assertCredential(kv, credentialId, credentialSecret) {
  const cred = await loadCredential(kv, credentialId);
  if (!cred || cred.revoked) return null;
  if (isExpired(cred)) return null;
  const hash = await sha256Hex(credentialSecret);
  if (!(await timingSafeEqualHex(hash, cred.secretHash))) return null;
  return cred;
}

export async function revokeCredential(kv, credentialId) {
  const cred = await loadCredential(kv, credentialId);
  if (!cred) return false;
  cred.revoked = true;
  cred.suat = null;
  await kv.put(credentialKey(credentialId), JSON.stringify(cred), { expirationTtl: 3600 });
  return true;
}
