# ConnectedInsights

[![CI](https://github.com/A-bv/ConnectedInsights/actions/workflows/ci.yml/badge.svg)](https://github.com/A-bv/ConnectedInsights/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![iOS 15+ | macOS 12+](https://img.shields.io/badge/platform-iOS%2015%2B%20%7C%20macOS%2012%2B-007AFF?logo=apple&logoColor=white)
![SPM](https://img.shields.io/badge/SPM-compatible-F05138?logo=swift&logoColor=white)
![Meta Graph API v27.0](https://img.shields.io/badge/Meta%20Graph%20API-v27.0-0866FF?logo=meta&logoColor=white)
![License MIT](https://img.shields.io/badge/license-MIT-informational)

**The implementation layer between Meta's Instagram Graph API and your app's data.** A small Swift package for Apple apps (iOS/macOS): hand it a valid Meta token and get typed hashtag media and Instagram profile analytics back — skipping the Graph API request-building, pagination fields, and JSON decoding in between.

- **Three calls, one entry point.** `searchHashtag(searchedHashtag:)`, `loadProfileForAnalytics(mediaLimit:)`, and `businessDiscovery(account:)` on a single `ConnectedInsightsGateway`.
- **Typed results.** `Profile`, `InstagramPost`, and insight metrics, with public initializers so you can build them in your own tests.
- **Keychain-backed credentials.** The token and account id are stored with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (on iOS, not synced to iCloud and not in device backups), or kept entirely in your own store if you inject a token provider.
- **Diagnostic errors.** Meta HTTP failures and schema drift surface as a typed `InstagramGraphServiceError` that names the failing type and coding path.

> **ConnectedInsights does not perform Facebook Login.** Your app supplies the Meta token — obtain it with [Facebook Login for iOS](https://developers.facebook.com/docs/facebook-login/ios), or generate one manually for testing via [Live Meta Tests](#live-meta-tests).

## Contents
- [Requirements](#requirements)
- [Install](#install)
- [Usage](#usage)
- [Returned types](#returned-types)
- [Error handling](#error-handling)
- [Credentials & security](#credentials--security)
- [Architecture](#architecture)
- [Tests](#tests)
- [License](#license)

## Requirements
iOS 15 · macOS 12 · Swift 6 (Xcode 16+) · Targets **Meta Graph API v27.0**

The token must carry the `instagram_basic`, `instagram_manage_insights`, and `pages_show_list` permissions, and the account must be an Instagram Business or Creator account linked to a Facebook Page.

## Install
Add the package in Xcode (*File ▸ Add Package Dependencies…*) or in your `Package.swift`:

```swift
.package(url: "https://github.com/A-bv/ConnectedInsights", from: "4.3.0")
```

Then add `"ConnectedInsights"` to your target's dependencies.

## Usage
Create one gateway, call `setup` once after the user authenticates, then check `accessState()` before each data call. `ConnectedInsightsGateway` is `@MainActor`, so create it and call it from the main actor (for example a SwiftUI view model marked `@MainActor`, or inside `Task { @MainActor in … }`).

```swift
import ConnectedInsights

let gateway = ConnectedInsightsGateway()

// Call once after the user logs in with Facebook. Credentials are persisted,
// so you do not need to call setup again on the next launch.
try await gateway.setup(facebookToken: metaToken)

switch gateway.accessState() {
case .ready:
    let profile = try await gateway.loadProfileForAnalytics(mediaLimit: 12)
    let posts = try await gateway.searchHashtag(searchedHashtag: "travel")
    let competitor = try await gateway.businessDiscovery(account: "natgeo")

case .needsSetup(let error):
    // Setup is incomplete or credentials are missing; error explains why.
    print(error.localizedDescription)
}
```

`loadProfileForAnalytics(mediaLimit:)` caps how many recent media items are requested; pass `nil` (or use the no-argument `loadProfileForAnalytics()` overload) to request the media edge without an explicit limit. One page is read either way — pagination cursors are not followed. `searchHashtag(searchedHashtag:)` takes a hashtag **without** the `#` prefix and returns the hashtag's top public posts (Meta's `top_media`, ranked by engagement, not by time); it fetches 25 posts by default, and `searchHashtag(searchedHashtag:mediaLimit:)` lets you request between 1 and 50. Limits near 50 can be rejected with a `graphHTTPError` on very high-volume hashtags, where Meta asks you to reduce the page size.

`businessDiscovery(account:)` returns another public account's `Profile` and recent media (e.g. to compare against a competitor). The handle is accepted with or without a leading `@`; it's validated before use, so a malformed handle throws `InstagramGraphServiceError.invalidAccountUsername` rather than hitting the network. Note Meta's constraint: the queried account must be a Business/Creator account, and **your** connected account must be a **Business** account — `business_discovery` is unavailable to Creator accounts.

If the token's user administers several Facebook Pages, `setup` uses the first Page that has a connected Instagram Business or Creator account (it reads up to 100 Pages). Call `reset()` to clear stored credentials and force a fresh `setup`.

## Returned types
All models are `public`, `Decodable`, `Hashable`, and `Sendable`, and each has a public initializer so you can build it in your own tests. Optional fields reflect that Meta may omit them depending on the account and requested permissions.

| Type | Key fields |
| --- | --- |
| `Profile` | `username`, `name`, `biography`, `followersCount`, `followsCount`, `mediaCount`, `profilePictureUrl`, `website`, `insights: ProfileInsights?`, `media: Media?` |
| `InstagramPost` | `mediaType`, `caption`, `timestamp`, `mediaUrl`, `likeCount`, `commentsCount`, `isCommentEnabled`, `username`, `insights: PostInsights?` |
| `InstagramMediaType` | `.image` · `.video` · `.carouselAlbum` · `.unknown(String)` — the `.unknown` case keeps decoding forward-compatible when Meta adds a new media type |
| `Media` / `ProfileInsights` / `PostInsights` | `data: [...]` wrappers around posts and `InsightMetric` values |
| `InsightMetric` | `name`, `period`, `values: [InsightValue]` (each `InsightValue` has `value` and `endTime`) |

`loadProfileForAnalytics` returns a `Profile` whose `media.data` holds the recent `InstagramPost`s; `searchHashtag` returns `[InstagramPost]` directly.

Per-post insights (reach, views, total interactions on `InstagramPost.insights`) are requested **only** by `loadProfileForAnalytics`; `searchHashtag` and `businessDiscovery` leave `insights` as `nil`. Account-level insights are not requested at all, so `Profile.insights` is always `nil` (the `ProfileInsights` type is reserved for a future release).

Which `InstagramPost` fields each call fills:

| Field | `searchHashtag` | `loadProfileForAnalytics` | `businessDiscovery` |
| --- | :---: | :---: | :---: |
| `mediaType`, `caption`, `timestamp`, `mediaUrl`, `commentsCount`, `likeCount` | ✓ | ✓ | ✓ |
| `username` | — | ✓ | ✓ |
| `isCommentEnabled` | — | ✓ | — |
| `insights` | — | ✓ | — |

## Error handling
`setup` and the three data calls are `async throws`. Failures surface as a typed `InstagramGraphServiceError`, so you can branch on the cause instead of parsing strings:

```swift
do {
    let profile = try await gateway.loadProfileForAnalytics()
} catch let error as InstagramGraphServiceError {
    switch error {
    case .graphHTTPError(let statusCode, let body):
        // Non-2xx from Meta (e.g. an expired token). Any access_token=... in the body is redacted.
        print("Graph error \(statusCode): \(body)")
    case .decodingFailed(let type, let body):
        // Meta changed the response schema; `body` names the failing coding path.
        print("Could not decode \(type): \(body)")
    case .instagramAccountNotFound:
        print("No Instagram Business/Creator account is linked to a Facebook Page for this token.")
    case .invalidAccountUsername(let handle):
        // A malformed handle passed to businessDiscovery(account:); rejected before any request.
        print("Not a valid Instagram username: \(handle)")
    case .networkError, .emptyResponse, .invalidURL, .missingCredentials:
        print(error.localizedDescription)
    }
}
```

For a `graphHTTPError`, read Meta's structured error without parsing strings: `error.metaError` returns a `MetaGraphError` (`code`, `subcode`, `type`, `message`) decoded from the body, or `nil` when the body is not Meta's error shape. `error.isExpiredToken` is a shortcut for Meta code 190, so you can prompt the user to sign in again:

```swift
if error.isExpiredToken {
    // Token expired or was revoked; ask the user to re-authenticate.
}
```

## Credentials & security
`setup(facebookToken:)` stores the resolved Instagram business-account id in the **Keychain**, and the Meta token too unless you inject a token provider (see below). Keychain items are accessible only after first unlock (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`); on iOS this also keeps them off iCloud and out of device backups. They survive app restarts, so `setup` only needs to run once after login.

- **Migration.** Credentials persisted in `UserDefaults` by versions ≤ 3.0.3 are moved into the Keychain automatically on first use. The plaintext copy is removed only after the Keychain write is confirmed by read-back, so a failed write never destroys the credential — migration retries on the next launch.
- **Bring your own store.** To keep the token entirely in your own storage, inject an `InstagramGraphAccessTokenProviding` via `ConnectedInsightsGateway(tokenProvider:)`; the package then never persists the token itself.
- **Logging.** Requests are logged via `OSLog` with `access_token` values redacted.
- **macOS note.** The iOS backup and iCloud guarantees above do not map directly to macOS: a macOS app needs the Keychain Sharing entitlement and code signing to use the Keychain, and the macOS Keychain's own backup and sync behavior differs. Verify credential persistence and privacy in a signed macOS build before shipping.

## Architecture
ConnectedInsights is a layered package with one public entry point. Its models, its errors, its configuration and the token-provider protocol are public too. The layers behind the entry point are internal and dependency-injected, so each part is tested with a fake of the layer below. The code has four layers:

- **Entry** is the one public door: the Gateway runs setup, reports `accessState()`, and routes each data call to the part that handles it. The **Host** app, outside the package, signs the user in and calls the Gateway.
  - e.g. `ConnectedInsightsGateway`, which is `@MainActor`.
- **Logic** is the work behind each data call: the Repositories, one per capability (hashtag search, profile analytics, business discovery), turn a request into a Graph API call and decode the reply into the typed models.
  - e.g. the endpoint builder assembles each data-call URL with `URLComponents` and strict percent-encoding of user input.
- **Persistence** saves data on the device: the Settings keep the account id in the Keychain, and the token too when the host gives no token provider.
  - e.g. with a token provider, that provider is the one source of the token, and setup stores none.
- **Networking** talks to the server: the Client performs the HTTP request over a `URLSession` seam, and maps HTTP and transport failures to a typed `InstagramGraphServiceError`. The Web API is the **Server**, outside the package.

Setup does not go through a Repository: the Gateway asks an account resolver, which builds its own `/me/accounts` URL, calls the Client and finds the Instagram business account linked to a Facebook Page.

The Settings also keep the `isCorrectSetup` flag in `UserDefaults`, and migrate credentials left in `UserDefaults` by older versions.

What it does not do: there is no Facebook Login (the host supplies the token), no background refresh, and no paging (one page is read per call). Account-level insights are not requested, so `Profile.insights` is always `nil`.

<p align="center">
  <a href="docs/architecture-dark.png">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/architecture-dark.png">
      <img src="docs/architecture-light.png" width="100%" alt="Architecture diagram: the Host app calls the Gateway. The Gateway routes each data call to a Repository, and saves and reads the Settings. Repositories read the Settings and fetch through the Client. The Client calls the Web API over HTTPS.">
    </picture>
  </a>
  <br>
  <sub>Full size: <a href="docs/architecture-light.png">light</a> · <a href="docs/architecture-dark.png">dark</a></sub>
</p>

No third-party dependencies: the package is built on Foundation, Security (Keychain) and OSLog.

<details>
<summary><b>Architecture alternatives</b></summary>

Why not another shape:

- **One client object** that builds URLs, performs requests and decodes. Here they are split so each is tested alone and neither the Keychain nor `URLSession` leaks into the repositories.
- **A generic Graph query layer.** Here the surface is three capabilities, so three small repositories read more plainly than a generic query builder.
- **A protocol per model for mocking.** Here the models are value types with public initializers, so a test builds one directly instead of behind a protocol.

</details>

### Workflow
1. **Authenticate.** The host performs Facebook Login and hands the token to the *Gateway*.
   - e.g. `gateway.setup(facebookToken:)`.
2. **Resolve.** Setup asks the account resolver for the Instagram business account linked to a Page; the resolver fetches it through the *Client*. The *Gateway* stores the id (and the token, unless a provider owns it) through *Settings*.
   - e.g. `InstagramGraphAccountResolver`, `KeychainConnectedInsightsSettings`.
3. **Check (recommended).** The host reads `accessState()`, which confirms the credentials are present. It is not enforced: a data call made without it still throws `missingCredentials` from the repository when credentials are absent.
4. **Build.** A data call goes to its *Repository*, which asks the credentials provider for the token and account id and the endpoint builder for the URL.
   - e.g. `InstagramHashtagRepository`, `InstagramGraphEndpointBuilder`.
5. **Fetch.** The *Client* performs the request and returns the bytes, or a typed error.
   - e.g. `InstagramGraphClient` over `URLSession`.
6. **Decode.** The repository decodes the bytes into the typed models and returns them to the caller.
   - e.g. `Profile`, `[InstagramPost]`.

## Tests
Unit tests run offline against an in-memory Keychain fake and a stubbed URL session:

```sh
swift test
```

### Live Meta tests
Exercise the real Graph API. Requires a valid token from the [Meta Graph API Explorer](https://developers.facebook.com/tools/explorer/):

```sh
META_GRAPH_TOKEN="..." swift test --filter MetaLiveTests
# Target a specific hashtag (default: travel):
META_GRAPH_TOKEN="..." META_TEST_HASHTAG="cars" swift test --filter MetaLiveTests
# Target a business_discovery account (default: natgeo):
META_GRAPH_TOKEN="..." META_TEST_DISCOVERY_ACCOUNT="nike" swift test --filter MetaLiveTests
```

Meta limits hashtag search to 30 unique hashtags per 7 days. **Do not commit tokens or account secrets.**

### Live Keychain tests
Verify credential storage against the real system Keychain (gated separately because Keychain access can be unavailable in headless CI):

```sh
RUN_KEYCHAIN_LIVE=1 swift test --filter KeychainStoreLiveTests
```

## License
Released under the [MIT License](LICENSE).
