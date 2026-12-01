# Instagram Token Exchange (Cloudflare Worker)

Secure server-side OAuth for:

1. **Legacy** Instagram Login code exchange (`POST /v1/instagram/exchange`)
2. **Unified Login** HTTPS callback + session APIs (`/oauth/callback`, `/v1/unified/*`)

The Meta App Secret and Business Integration System User Access Token (**SUAT**) must **never** ship inside the macOS `.app` / `.dmg`. SUAT stays in Workers KV; the macOS client receives only opaque API credentials.

## Free-plan storage

Unified Login uses **Workers KV** binding `OAUTH_SESSIONS` (Free plan: 100k reads / 1k writes per day — enough for admin testing).

```bash
cd Services/InstagramTokenExchange
npx wrangler kv namespace create OAUTH_SESSIONS
# paste id into wrangler.toml [[kv_namespaces]]
```

## Deploy (manual — not run in migration prep)

Run from **`Services/InstagramTokenExchange`** only:

```bash
npx wrangler deploy
# Secret already configured — do not rotate unless required:
# npx wrangler secret put INSTAGRAM_APP_SECRET
```

Worker base: `https://instagram-ai-studio-token-exchange.tecca5864.workers.dev`

## Meta Dashboard (Unified Login)

1. Use case → API setup with Unified login
2. Configuration ID = `1696582119148070`
3. **Redirect URI (exact):**
   `https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback`
4. Permissions in configuration should include at least `instagram_basic` + `instagram_manage_insights` for analytics
5. Development mode: test with app admins / Instagram Tester invites

## Unified API

| Method | Path | Purpose |
|--------|------|---------|
| `POST` | `/v1/unified/session` | Create OAuth session + Login URL |
| `GET` | `/v1/unified/session/:id` | Poll status (`X-Client-Proof`) |
| `POST` | `/v1/unified/session/:id/complete` | Issue API credential (not SUAT) |
| `GET` | `/oauth/callback` | Meta HTTPS redirect |
| `POST` | `/v1/unified/proxy` | Read-only `graph.facebook.com` proxy |
| `POST` | `/v1/unified/disconnect` | Revoke credential |
| `POST` | `/v1/instagram/exchange` | Legacy Instagram Login exchange |

## Local Worker unit tests

```bash
node --test Services/InstagramTokenExchange/test/unified_session.test.mjs
```
