# Manual Media Insights smoke (no Claude Messages)

Use after rebuilding the macOS app with a connected Unified Login session.
Do **not** paste SUAT, credential secrets, or OAuth codes into chat logs.

## Live result (2026-11-18, account tessaandrei)

Automated smoke (`Scripts/live_media_insights_smoke.swift`) found:

- Unified session: present
- 17/17 listed FEED media returned `(#100) Invalid parameter` **subcode=2108006**
  (Meta: media posted before business account conversion)
- A/B on one media: **same subcode with and without `period=lifetime`**
- Therefore `period=lifetime` is **not confirmed** as the cause for this account’s failures

### Next manual step

1. Publish **one new** FEED or REELS post **after** the account became a professional/business account.
2. Re-run: `swift Scripts/live_media_insights_smoke.swift`
3. Expect HTTP 200 for `metric=reach` without `period` / `metric_type`, or a different non-2108006 error.

## Safe diagnostic request (via Worker proxy)

Body shape the app sends (period omitted on purpose):

```json
{
  "method": "GET",
  "path": "<IG_MEDIA_ID>/insights",
  "query": {
    "metric": "reach,likes,comments"
  }
}
```

Legacy/incorrect shape that previously triggered `(#100) Invalid parameter` risk:

```json
{
  "method": "GET",
  "path": "<IG_MEDIA_ID>/insights",
  "query": {
    "metric": "reach,views,likes,comments,saved,shares,total_interactions",
    "period": "lifetime"
  }
}
```

## Expected

- HTTP 200 with `data[]` metric rows, **or** empty `data` (unavailable ≠ 0).
- Must **not** return `(#100) Invalid parameter` solely due to `period=lifetime`.
- Mask media IDs in any shared diagnostics (`1799…0123`).

## App-side check

In Assistant chat (after rebuild), ask for insights on 2–3 posts. Confirm tool payload includes:

- `coveragePercent`
- `failureReasons` (if any)
- no 10× duplicate raw Meta JSON errors
- `querySignature` without `period=lifetime` / `metric_type`
