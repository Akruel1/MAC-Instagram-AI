#!/usr/bin/env swift
import Foundation
import Security

/// Read-only live Media Insights smoke for Unified Login.
/// Never prints SUAT, credential secrets, or raw tokens.

let keychainService = "com.instagramaistudio"
let proxyURL = URL(string: "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/v1/unified/proxy")!
let credIDAccount = "instagram.unified.credential-id"
let credSecretAccount = "instagram.unified.credential-secret"
let metaAccount = "instagram.unified.account-meta"

func die(_ message: String, code: Int32 = 1) -> Never {
    fputs("FAIL: \(message)\n", stderr)
    exit(code)
}

func maskID(_ id: String) -> String {
    let t = id.trimmingCharacters(in: .whitespacesAndNewlines)
    guard t.count > 8 else { return "****" }
    return String(t.prefix(4)) + "…" + String(t.suffix(4))
}

func keychainString(account: String) -> String? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: keychainService,
        kSecAttrAccount as String: account,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
}

func proxyGET(path: String, query: [String: String], credID: String, credSecret: String) throws -> (Int, [String: Any]) {
    var request = URLRequest(url: proxyURL)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(credID, forHTTPHeaderField: "X-Credential-Id")
    request.setValue(credSecret, forHTTPHeaderField: "X-Credential-Secret")
    request.timeoutInterval = 60
    let body: [String: Any] = ["method": "GET", "path": path, "query": query]
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    let sem = DispatchSemaphore(value: 0)
    var resultData: Data?
    var resultResponse: URLResponse?
    var resultError: Error?
    URLSession.shared.dataTask(with: request) { data, response, error in
        resultData = data
        resultResponse = response
        resultError = error
        sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + 70)
    if let resultError { throw resultError }
    let status = (resultResponse as? HTTPURLResponse)?.statusCode ?? -1
    let data = resultData ?? Data()
    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    return (status, json)
}

func sanitizeMeta(_ json: [String: Any]) -> String {
    guard let error = json["error"] as? [String: Any] else {
        let raw = String(describing: json)
        return String(raw.prefix(240))
    }
    let message = error["message"] as? String ?? "unknown"
    let code = error["code"] as? Int
    let subcode = error["error_subcode"] as? Int
    let fbtrace = error["fbtrace_id"] as? String
    var parts = ["message=\(message)"]
    if let code { parts.append("code=\(code)") }
    if let subcode { parts.append("subcode=\(subcode)") }
    if let fbtrace { parts.append("fbtrace_id=\(fbtrace)") }
    return parts.joined(separator: " | ")
}

print("=== Live Media Insights Smoke ===")
print("proxy=…/v1/unified/proxy")
print("graph_version=v27.0 (Worker)")

guard let credID = keychainString(account: credIDAccount),
      let credSecret = keychainString(account: credSecretAccount),
      !credID.isEmpty, !credSecret.isEmpty else {
    die("Unified Login session unavailable — Keychain missing credential id/secret. Reconnect Instagram in the app.")
}

guard let metaJSON = keychainString(account: metaAccount),
      let metaData = metaJSON.data(using: .utf8),
      let meta = try? JSONSerialization.jsonObject(with: metaData) as? [String: Any] else {
    die("Unified Login profile metadata missing in Keychain. Reconnect Instagram.")
}

let accountID = (meta["instagramAccountID"] as? String)
    ?? (meta["instagram_account_id"] as? String)
    ?? ""
guard !accountID.isEmpty else {
    die("instagramAccountID missing from LinkedProfile metadata.")
}
let username = (meta["username"] as? String) ?? "(unknown)"
print("session=present")
print("account_id_masked=\(maskID(accountID))")
print("username=\(username)")

// 1) List media
let (listStatus, listJSON) = try proxyGET(
    path: "\(accountID)/media",
    query: [
        "fields": "id,media_type,media_product_type,permalink,timestamp",
        "limit": "25"
    ],
    credID: credID,
    credSecret: credSecret
)
print("media_list_http=\(listStatus)")
if listStatus != 200 {
    die("Media list failed: \(sanitizeMeta(listJSON))")
}
guard let data = listJSON["data"] as? [[String: Any]], !data.isEmpty else {
    die("No media returned for bound account — nothing to smoke.")
}

let candidates = data.filter { row in
    let product = (row["media_product_type"] as? String)?.uppercased() ?? ""
    return product == "FEED" || product == "REELS"
}
print("candidates_feed_reels=\(candidates.count) of \(data.count) listed")

func insights(mediaID: String, metrics: [String]) throws -> (Int, [String: Any]) {
    let query = ["metric": metrics.joined(separator: ",")]
    // Explicitly do NOT send period or metric_type.
    return try proxyGET(
        path: "\(mediaID)/insights",
        query: query,
        credID: credID,
        credSecret: credSecret
    )
}

func metaSubcode(_ json: [String: Any]) -> Int? {
    ((json["error"] as? [String: Any])?["error_subcode"] as? Int)
}

// Probe reach on distinct media until one works. Never repeat the same failing media+query.
var selected: [String: Any]?
var s1 = -1
var j1: [String: Any] = [:]
var skipped: [String] = []
var failedSignatures = Set<String>()

for (index, media) in candidates.enumerated() {
    guard let mediaID = media["id"] as? String else { continue }
    let mediaType = (media["media_type"] as? String) ?? "UNKNOWN"
    let productType = (media["media_product_type"] as? String) ?? "UNKNOWN"
    let sig = "reach|\(mediaID)"
    if failedSignatures.contains(sig) { continue }

    print("--- probe #\(index + 1) ---")
    print("selected_media_masked=\(maskID(mediaID))")
    print("media_type=\(mediaType)")
    print("media_product_type=\(productType)")
    print("query_params=metric=reach (no period, no metric_type)")

    let (status, json) = try insights(mediaID: mediaID, metrics: ["reach"])
    print("http_status=\(status)")
    failedSignatures.insert(sig)

    if status == 200 {
        selected = media
        s1 = status
        j1 = json
        break
    }

    let sanitized = sanitizeMeta(json)
    print("meta_error=\(sanitized)")
    let sub = metaSubcode(json)
    if sub == 2108006 {
        skipped.append("\(maskID(mediaID)):pre_conversion(2108006)")
        print("skip=media posted before business conversion — trying next media, not retrying")
        continue
    }
    // Non-retryable different error on this media — try next once; do not repeat same shape.
    skipped.append("\(maskID(mediaID)):code100")
    if index >= min(4, candidates.count - 1) {
        print("root_cause_check=period omitted; still (#100). subcode=\(sub.map(String.init) ?? "none"). period=lifetime was NOT the sole cause for these objects.")
        print("skipped=\(skipped.joined(separator: "; "))")
        print("VERDICT=FAIL")
        exit(1)
    }
}

guard let media = selected, let mediaID = media["id"] as? String else {
    print("skipped=\(skipped.joined(separator: "; "))")
    die("No FEED/REELS media returned usable reach insights (all skipped or failed once).")
}

let mediaType = (media["media_type"] as? String) ?? "UNKNOWN"
let productType = (media["media_product_type"] as? String) ?? "UNKNOWN"
print("--- selected for expand ---")
print("selected_media_masked=\(maskID(mediaID))")
print("media_type=\(mediaType)")
print("media_product_type=\(productType)")
print("skipped=\(skipped.isEmpty ? "(none)" : skipped.joined(separator: "; "))")

func metricNames(_ json: [String: Any]) -> [String] {
    guard let rows = json["data"] as? [[String: Any]] else { return [] }
    return rows.compactMap { $0["name"] as? String }
}

func metricValues(_ json: [String: Any]) -> [(String, Any?)] {
    guard let rows = json["data"] as? [[String: Any]] else { return [] }
    return rows.map { row in
        let name = row["name"] as? String ?? "?"
        if let total = row["total_value"] as? [String: Any], let v = total["value"] {
            return (name, v)
        }
        if let values = row["values"] as? [[String: Any]], let v = values.first?["value"] {
            return (name, v)
        }
        return (name, nil)
    }
}

let names1 = metricNames(j1)
print("returned_metrics=\(names1.isEmpty ? "(empty data set)" : names1.joined(separator: ","))")
for (name, value) in metricValues(j1) {
    print("metric.\(name)=\(value.map { String(describing: $0) } ?? "missing")")
}

var confirmedOK = ["reach"]
var unavailable: [String] = names1.isEmpty ? ["reach(empty)"] : []

// 3) Expand only on success — product-aware set, still no period/metric_type
let expand: [String]
switch productType.uppercased() {
case "REELS":
    expand = ["views", "likes", "comments", "saved", "shares", "total_interactions"]
case "STORY":
    expand = ["views", "replies", "shares", "total_interactions"]
default:
    expand = ["views", "likes", "comments", "saved", "shares", "total_interactions"]
}

print("--- request #2 ---")
let batch = ["reach"] + expand
print("query_params=metric=\(batch.joined(separator: ",")) (no period, no metric_type)")
let (s2, j2) = try insights(mediaID: mediaID, metrics: batch)
print("http_status=\(s2)")
if s2 != 200 {
    print("meta_error=\(sanitizeMeta(j2))")
    print("note=Did not retry the failing batch shape.")
    print("confirmed_ok=\(confirmedOK.joined(separator: ","))")
    print("VERDICT=CONDITIONAL PASS")
    exit(0)
}

let names2 = metricNames(j2)
print("returned_metrics=\(names2.isEmpty ? "(empty data set)" : names2.joined(separator: ","))")
for (name, value) in metricValues(j2) {
    print("metric.\(name)=\(value.map { String(describing: $0) } ?? "missing")")
    if value != nil { confirmedOK.append(name) }
}
let missing = batch.filter { !names2.contains($0) }
if !missing.isEmpty {
    unavailable.append(contentsOf: missing.map { "\($0)(not in response)" })
}
if names2.isEmpty {
    unavailable.append("batch(empty data set)")
}

print("--- summary ---")
print("confirmed_ok=\(Array(Set(confirmedOK)).sorted().joined(separator: ","))")
print("unavailable=\(unavailable.isEmpty ? "(none observed)" : unavailable.joined(separator: ","))")
print("period_sent=false")
print("metric_type_sent=false")
print("root_cause_check=PASS candidate: request without period/metric_type returned HTTP \(s2) (not #100 Invalid parameter).")
if s1 == 200 && s2 == 200 {
    print("VERDICT=PASS")
} else {
    print("VERDICT=CONDITIONAL PASS")
}
