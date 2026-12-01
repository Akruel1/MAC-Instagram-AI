/**
 * Pre-deployment security audit tests (no live Meta / no deploy).
 * Run: node --test Services/InstagramTokenExchange/test/*.test.mjs
 */

import { test } from "node:test";
import assert from "node:assert/strict";
import { assertProxyPathAllowed } from "../src/graph.js";
import { tryClaim, claimSessionStatus } from "../src/kv_claim.js";
import {
  createOAuthSession,
  buildUnifiedLoginURL,
  loadSession,
  saveSession,
  publicSessionView,
  issueApiCredential,
  assertCredential,
  revokeCredential,
  SESSION_TTL_MS,
} from "../src/session.js";
import { handleLegacyExchange } from "../src/legacy.js";
import { DEFAULT_HTTPS_REDIRECT } from "../src/unified.js";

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

test("proxy allowlist: assigned account paths only", async () => {
  const assigned = ["111", "222"];
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "111", assignedAccountIds: assigned })).ok, true);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "111/media", assignedAccountIds: assigned })).ok, true);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "111/insights", assignedAccountIds: assigned })).ok, true);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "999/media", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "me", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "me/assigned_instagram_accounts", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "111/messages", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "act_1/insights", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "https://evil.com/x", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "oauth/access_token", assignedAccountIds: assigned })).ok, false);
  assert.equal((await assertProxyPathAllowed({ suat: "t", path: "111/media/extra", assignedAccountIds: assigned })).ok, false);
});

test("proxy allowlist: media object requires owner in assigned accounts", async () => {
  const assigned = ["111"];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (url) => {
    const u = String(url);
    if (u.includes("/mediaA?")) {
      return {
        ok: true,
        async json() {
          return { id: "mediaA", owner: { id: "111" } };
        },
      };
    }
    if (u.includes("/mediaB?")) {
      return {
        ok: true,
        async json() {
          return { id: "mediaB", owner: { id: "999" } };
        },
      };
    }
    return { ok: false, async json() { return {}; } };
  };
  try {
    assert.equal(
      (await assertProxyPathAllowed({ suat: "t", path: "mediaA", assignedAccountIds: assigned })).ok,
      true
    );
    assert.equal(
      (await assertProxyPathAllowed({ suat: "t", path: "mediaA/insights", assignedAccountIds: assigned })).ok,
      true
    );
    assert.equal(
      (await assertProxyPathAllowed({ suat: "t", path: "mediaB", assignedAccountIds: assigned })).ok,
      false
    );
    assert.equal(
      (await assertProxyPathAllowed({ suat: "t", path: "mediaB/insights", assignedAccountIds: assigned })).error,
      "account_scope_violation"
    );
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("tryClaim is single-flight", async () => {
  const kv = new MemoryKV();
  const a = await tryClaim(kv, "lock:test", 60);
  const b = await tryClaim(kv, "lock:test", 60);
  assert.ok(a);
  assert.equal(b, null);
});

test("claimSessionStatus prevents double credential promotion", async () => {
  const kv = new MemoryKV();
  const created = await createOAuthSession(kv, {
    configId: "1696582119148070",
    redirectUri: "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback",
    metaAppId: "29012597965101326",
  });
  const record = await loadSession(kv, created.sessionId);
  record.status = "authorized";
  record.suat = "SUAT";
  record.instagramAccounts = [{ id: "ig1", username: "u" }];
  record.selectedInstagramAccountId = "ig1";
  await saveSession(kv, record, 600);

  const first = await claimSessionStatus(
    kv,
    created.sessionId,
    "authorized",
    "issuing",
    saveSession,
    loadSession,
    600
  );
  const second = await claimSessionStatus(
    kv,
    created.sessionId,
    "authorized",
    "issuing",
    saveSession,
    loadSession,
    600
  );
  assert.ok(first);
  assert.equal(first.status, "issuing");
  assert.equal(second, null);

  const issued = await issueApiCredential(kv, first);
  first.status = "credential_issued";
  await saveSession(kv, first, 600);
  const replay = await assertCredential(kv, issued.credentialId, issued.credentialSecret);
  assert.ok(replay);
  assert.equal(publicSessionView(first).suat, undefined);
  assert.equal("suat" in publicSessionView(first), false);
});

test("credential revoke blocks assertCredential", async () => {
  const kv = new MemoryKV();
  const created = await createOAuthSession(kv, {
    configId: "1",
    redirectUri: "https://example.com/oauth/callback",
    metaAppId: "1",
  });
  const record = await loadSession(kv, created.sessionId);
  record.suat = "SUAT";
  record.instagramAccounts = [{ id: "ig1", username: "u" }];
  const issued = await issueApiCredential(kv, record);
  await revokeCredential(kv, issued.credentialId);
  assert.equal(await assertCredential(kv, issued.credentialId, issued.credentialSecret), null);
});

test("login URL matches Meta Unified Login shape", async () => {
  const kv = new MemoryKV();
  const created = await createOAuthSession(kv, {
    configId: "1696582119148070",
    redirectUri: DEFAULT_HTTPS_REDIRECT,
    metaAppId: "29012597965101326",
  });
  const u = new URL(created.loginUrl);
  assert.equal(u.hostname, "www.facebook.com");
  assert.equal(u.pathname, "/dialog/oauth");
  assert.equal(u.searchParams.get("client_id"), "29012597965101326");
  assert.equal(u.searchParams.get("config_id"), "1696582119148070");
  assert.equal(u.searchParams.get("display"), "popup");
  assert.equal(u.searchParams.get("override_default_response_type"), "true");
  assert.equal(u.searchParams.get("response_type"), "code");
  assert.equal(u.searchParams.get("redirect_uri"), DEFAULT_HTTPS_REDIRECT);
  assert.ok(u.searchParams.get("state"));
  assert.notEqual(u.searchParams.get("state"), "<STATE>");
  assert.equal(u.searchParams.get("prompt"), "login");
});

test("buildUnifiedLoginURL matches official Meta Dashboard template", () => {
  const officialTemplate = new URL(
    "https://www.facebook.com/dialog/oauth?client_id=29012597965101326&config_id=1696582119148070&display=popup&override_default_response_type=true&redirect_uri=https%3A%2F%2Finstagram-ai-studio-token-exchange.tecca5864.workers.dev%2Foauth%2Fcallback&response_type=code&state=%3CSTATE%3E&prompt=login"
  );
  const built = new URL(
    buildUnifiedLoginURL({
      metaAppId: "29012597965101326",
      configId: "1696582119148070",
      redirectUri: "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback",
      state: "DYNAMIC_TEST_STATE",
    })
  );

  assert.equal(built.origin + built.pathname, officialTemplate.origin + officialTemplate.pathname);
  for (const key of [
    "client_id",
    "config_id",
    "display",
    "override_default_response_type",
    "redirect_uri",
    "response_type",
    "prompt",
  ]) {
    assert.equal(built.searchParams.get(key), officialTemplate.searchParams.get(key), key);
  }
  assert.equal(built.searchParams.get("state"), "DYNAMIC_TEST_STATE");
  assert.notEqual(built.searchParams.get("state"), officialTemplate.searchParams.get("state"));
});

test("legacy exchange rejects wrong redirect and missing code", async () => {
  const env = { INSTAGRAM_APP_SECRET: "secret", INSTAGRAM_APP_ID: "29012597965101326" };
  const badRedirect = new Request("https://example.com/v1/instagram/exchange", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      code: "abc",
      redirect_uri: "https://evil.example/callback",
      client_id: "29012597965101326",
    }),
  });
  const r1 = await handleLegacyExchange(badRedirect, env);
  assert.equal(r1.status, 400);
  assert.equal(r1.body.error, "redirect_uri_not_allowed");

  const missing = new Request("https://example.com/v1/instagram/exchange", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      code: "",
      redirect_uri: "http://127.0.0.1:8765/oauth/callback",
    }),
  });
  const r2 = await handleLegacyExchange(missing, env);
  assert.equal(r2.status, 400);
  assert.equal(r2.body.error, "missing_parameters");
});

test("legacy exchange still accepts loopback redirect URI contract", async () => {
  // Do not call Meta — only validate gatekeeping before network.
  const env = { INSTAGRAM_APP_ID: "29012597965101326" }; // missing secret
  const req = new Request("https://example.com/v1/instagram/exchange", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      code: "abc",
      redirect_uri: "http://127.0.0.1:8765/oauth/callback",
      client_id: "29012597965101326",
    }),
  });
  const r = await handleLegacyExchange(req, env);
  assert.equal(r.status, 500);
  assert.equal(r.body.error, "server_misconfigured");
});

test("session TTL constant fits Free-plan short-lived OAuth", () => {
  assert.ok(SESSION_TTL_MS <= 15 * 60 * 1000);
  assert.ok(SESSION_TTL_MS >= 5 * 60 * 1000);
});

test("exchangeCodeForSuat includes matching redirect_uri", async () => {
  const { exchangeCodeForSuat } = await import("../src/graph.js");
  const calls = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (input) => {
    calls.push(String(input));
    return new Response(
      JSON.stringify({
        error: {
          message: "Error validating verification code",
          type: "OAuthException",
          code: 100,
          error_subcode: 36008,
        },
      }),
      { status: 400, headers: { "Content-Type": "application/json" } }
    );
  };
  try {
    const redirect =
      "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback";
    const result = await exchangeCodeForSuat({
      metaAppId: "29012597965101326",
      metaAppSecret: "test-secret",
      code: "abc",
      redirectUri: redirect,
    });
    assert.equal(result.error, "OAuthException");
    assert.match(result.detail || "", /subcode=36008/);
    assert.equal(calls.length, 1);
    const u = new URL(calls[0]);
    assert.equal(u.searchParams.get("redirect_uri"), redirect);
    assert.equal(u.searchParams.get("client_id"), "29012597965101326");
    assert.equal(u.searchParams.get("code"), "abc");
    assert.ok(u.searchParams.get("client_secret"));
  } finally {
    globalThis.fetch = originalFetch;
  }
});
