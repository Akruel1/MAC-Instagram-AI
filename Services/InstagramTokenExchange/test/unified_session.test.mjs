/**
 * Node test harness for Unified Login session crypto / state machine (no deploy).
 * Run: node --test Services/InstagramTokenExchange/test/unified_session.test.mjs
 */

import { test } from "node:test";
import assert from "node:assert/strict";
import { randomHex, sha256Hex, timingSafeEqualHex, redactSensitive } from "../src/crypto.js";
import {
  createOAuthSession,
  loadSession,
  resolveSessionByState,
  assertClientProof,
  isExpired,
  publicSessionView,
  issueApiCredential,
  assertCredential,
  revokeCredential,
  SESSION_TTL_MS,
} from "../src/session.js";

class MemoryKV {
  constructor() {
    this.map = new Map();
  }
  async get(key) {
    return this.map.has(key) ? this.map.get(key) : null;
  }
  async put(key, value) {
    this.map.set(key, value);
  }
}

test("randomHex entropy length", () => {
  const a = randomHex(32);
  const b = randomHex(32);
  assert.equal(a.length, 64);
  assert.notEqual(a, b);
});

test("sha256 and timing-safe compare", async () => {
  const h1 = await sha256Hex("proof");
  const h2 = await sha256Hex("proof");
  const h3 = await sha256Hex("other");
  assert.equal(await timingSafeEqualHex(h1, h2), true);
  assert.equal(await timingSafeEqualHex(h1, h3), false);
});

test("redactSensitive hides tokens", () => {
  const raw = 'Bearer abc.def {"access_token":"SECRET","client_proof":"P"}';
  const red = redactSensitive(raw);
  assert.equal(red.includes("SECRET"), false);
  assert.equal(red.includes("Bearer [REDACTED]"), true);
});

test("createOAuthSession builds facebook dialog URL with config_id", async () => {
  const kv = new MemoryKV();
  const created = await createOAuthSession(kv, {
    configId: "1696582119148070",
    redirectUri: "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback",
    metaAppId: "29012597965101326",
  });
  assert.match(created.loginUrl, /facebook\.com\/dialog\/oauth/);
  assert.match(created.loginUrl, /config_id=1696582119148070/);
  assert.match(created.loginUrl, /client_id=29012597965101326/);
  assert.match(created.loginUrl, /response_type=code/);
  assert.match(created.loginUrl, /display=popup/);
  assert.match(created.loginUrl, /override_default_response_type=true/);
  assert.match(created.loginUrl, /state=/);
  assert.equal(created.loginUrl.includes("instagram.com/oauth/authorize"), false);

  const byState = await resolveSessionByState(kv, created.state);
  assert.ok(byState);
  assert.equal(byState.sessionId, created.sessionId);
  assert.equal(await assertClientProof(byState, created.clientProof), true);
  assert.equal(await assertClientProof(byState, "wrong"), false);

  const pub = publicSessionView(byState);
  assert.equal("suat" in pub, false);
  assert.equal(pub.session_id, created.sessionId);
});

test("expired session detection", () => {
  assert.equal(isExpired({ expiresAt: Date.now() - 1 }), true);
  assert.equal(isExpired({ expiresAt: Date.now() + SESSION_TTL_MS }), false);
});

test("credential issue, auth, revoke, isolation", async () => {
  const kv = new MemoryKV();
  const created = await createOAuthSession(kv, {
    configId: "1696582119148070",
    redirectUri: "https://example.com/oauth/callback",
    metaAppId: "29012597965101326",
  });
  const record = await loadSession(kv, created.sessionId);
  record.status = "authorized";
  record.suat = "SUAT_SECRET_VALUE";
  record.clientBusinessId = "biz1";
  record.instagramAccounts = [
    { id: "ig1", username: "one" },
    { id: "ig2", username: "two" },
  ];
  record.selectedInstagramAccountId = "ig1";

  const issued = await issueApiCredential(kv, record);
  assert.ok(issued.credentialId);
  assert.ok(issued.credentialSecret);
  assert.equal(record.suat, null, "SUAT must leave session record after promotion");

  const ok = await assertCredential(kv, issued.credentialId, issued.credentialSecret);
  assert.ok(ok);
  assert.equal(ok.suat, "SUAT_SECRET_VALUE");
  assert.equal(ok.selectedInstagramAccountId, "ig1");

  const bad = await assertCredential(kv, issued.credentialId, "nope");
  assert.equal(bad, null);

  await revokeCredential(kv, issued.credentialId);
  const revoked = await assertCredential(kv, issued.credentialId, issued.credentialSecret);
  assert.equal(revoked, null);
});
