/**
 * Best-effort single-flight claims on Workers KV (Free plan).
 *
 * KV is eventually consistent and has no native CAS. Pattern:
 * 1) write claim key with a random nonce
 * 2) re-read and require exact nonce match
 * Concurrent losers fail the verify step (last-write-wins).
 *
 * For single-admin Development Mode this is sufficient; multi-region
 * adversarial races remain a residual Free-plan limitation without Durable Objects.
 */

import { randomHex } from "./crypto.js";

export async function tryClaim(kv, claimKey, ttlSeconds = 120) {
  if (!kv || !claimKey) return null;
  const nonce = randomHex(16);
  const existing = await kv.get(claimKey);
  if (existing) {
    return null;
  }
  await kv.put(claimKey, nonce, { expirationTtl: ttlSeconds });
  const again = await kv.get(claimKey);
  if (again !== nonce) {
    return null;
  }
  return nonce;
}

export async function releaseClaim(kv, claimKey, nonce) {
  if (!kv || !claimKey || !nonce) return;
  const current = await kv.get(claimKey);
  if (current === nonce) {
    await kv.put(claimKey, "released", { expirationTtl: 5 });
  }
}

/**
 * Transition session.status only if current status matches `fromStatus`.
 * Returns updated record or null if lost the race.
 */
export async function claimSessionStatus(kv, sessionId, fromStatus, toStatus, saveSession, loadSession, ttlSeconds) {
  const record = await loadSession(kv, sessionId);
  if (!record || record.status !== fromStatus) {
    return null;
  }
  const nonce = randomHex(12);
  record.status = toStatus;
  record.statusClaim = nonce;
  await saveSession(kv, record, ttlSeconds);
  const again = await loadSession(kv, sessionId);
  if (!again || again.status !== toStatus || again.statusClaim !== nonce) {
    return null;
  }
  return again;
}
