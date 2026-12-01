/**
 * Instagram AI Studio — Token exchange + Unified Login OAuth.
 *
 * Secrets (Wrangler — do not change in Phase 1 local prep):
 *   INSTAGRAM_APP_SECRET — Meta App Secret for Unified Login exchange
 *                          (also used by legacy Instagram Login exchange)
 *
 * Vars:
 *   INSTAGRAM_APP_ID / META_APP_ID
 *   UNIFIED_CONFIG_ID
 *   UNIFIED_REDIRECT_URI
 *
 * Bindings:
 *   OAUTH_SESSIONS — Workers KV (Free plan) for OAuth sessions + API credentials
 *
 * Legacy endpoint preserved:
 *   POST /v1/instagram/exchange
 */

import { handleLegacyExchange } from "./legacy.js";
import {
  handleCreateSession,
  handleGetSession,
  handleCompleteSession,
  handleOAuthCallback,
  handleProxy,
  handleDisconnect,
} from "./unified.js";
import { redactSensitive } from "./crypto.js";

export default {
  async fetch(request, env) {
    try {
      if (request.method === "OPTIONS") {
        return new Response(null, { status: 204, headers: corsHeaders() });
      }

      const url = new URL(request.url);
      const path = url.pathname.replace(/\/+$/, "") || "/";

      // HTTPS OAuth callback (Unified Login) — browser GET from Meta.
      if (request.method === "GET" && (path === "/oauth/callback")) {
        return await handleOAuthCallback(request, env);
      }

      // Health
      if (request.method === "GET" && path === "/health") {
        return json({
          ok: true,
          service: "instagram-ai-studio-token-exchange",
          unified: true,
          legacy_exchange: true,
          kv: Boolean(env.OAUTH_SESSIONS),
        });
      }

      // --- Unified Login API ---
      if (request.method === "POST" && path === "/v1/unified/session") {
        return asJson(await handleCreateSession(request, env));
      }

      const sessionMatch = path.match(/^\/v1\/unified\/session\/([^/]+)$/);
      if (sessionMatch) {
        const sessionId = decodeURIComponent(sessionMatch[1]);
        if (request.method === "GET") {
          return asJson(await handleGetSession(request, env, sessionId));
        }
        if (request.method === "POST" && url.searchParams.get("action") === "complete") {
          return asJson(await handleCompleteSession(request, env, sessionId));
        }
        if (request.method === "POST" && path.endsWith("/complete")) {
          return asJson(await handleCompleteSession(request, env, sessionId));
        }
      }

      const completeMatch = path.match(/^\/v1\/unified\/session\/([^/]+)\/complete$/);
      if (request.method === "POST" && completeMatch) {
        return asJson(await handleCompleteSession(request, env, decodeURIComponent(completeMatch[1])));
      }

      if (request.method === "POST" && path === "/v1/unified/proxy") {
        return asJson(await handleProxy(request, env));
      }

      if (request.method === "POST" && path === "/v1/unified/disconnect") {
        return asJson(await handleDisconnect(request, env));
      }

      // --- Legacy Instagram Login exchange (unchanged contract) ---
      if (request.method === "POST" && (path === "/" || path === "/v1/instagram/exchange")) {
        return asJson(await handleLegacyExchange(request, env));
      }

      return json({ error: "not_found" }, 404);
    } catch (err) {
      const message = redactSensitive(err?.message || "internal_error");
      return json({ error: "internal_error", detail: message }, 500);
    }
  },
};

function asJson(result) {
  if (result instanceof Response) return result;
  return json(result.body, result.status || 200);
}

function corsHeaders() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, X-Client-Proof, X-Credential-Id, X-Credential-Secret",
  };
}

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      "Content-Type": "application/json",
      ...corsHeaders(),
      "Cache-Control": "no-store",
    },
  });
}
