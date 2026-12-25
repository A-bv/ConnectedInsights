# ConnectedInsights

**A Swift package that fetches Instagram hashtag posts and profile analytics from Meta's Instagram Graph API and returns them as typed Swift values.**

[![CI](https://github.com/A-bv/ConnectedInsights/actions/workflows/ci.yml/badge.svg)](https://github.com/A-bv/ConnectedInsights/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![iOS 15+ | macOS 12+](https://img.shields.io/badge/platform-iOS%2015%2B%20%7C%20macOS%2012%2B-007AFF?logo=apple&logoColor=white)
![SPM](https://img.shields.io/badge/SPM-compatible-F05138?logo=swift&logoColor=white)
![Meta Graph API v27.0](https://img.shields.io/badge/Meta%20Graph%20API-v27.0-0866FF?logo=meta&logoColor=white)
![License MIT](https://img.shields.io/badge/license-MIT-informational)

Your app gets the Meta access token (ConnectedInsights does not sign the user in). Hand the token to one gateway and it builds the requests, reads one page of results, and decodes the reply into Swift types. For iOS and macOS apps.

## Install
In Xcode, open *File ▸ Add Package Dependencies…* and enter the repository URL:

```
https://github.com/A-bv/ConnectedInsights
```

Then add `ConnectedInsights` to your app target.

## Usage
Create one gateway, call `setup` once after the user signs in, then check `accessState()` before each call. The gateway runs on the main actor, so create and call it from there.

```swift
import ConnectedInsights

let gateway = ConnectedInsightsGateway()

// Call once after the user signs in with Facebook. Credentials are saved,
// so you do not need to call setup again on the next launch.
try await gateway.setup(facebookToken: metaToken)

switch gateway.accessState() {
case .ready:
    let profile = try await gateway.loadProfileForAnalytics(mediaLimit: 12)
    let posts = try await gateway.searchHashtag(searchedHashtag: "travel")
    let competitor = try await gateway.businessDiscovery(account: "natgeo")

case .needsSetup(let error):
    // Setup is incomplete or credentials are missing; error says why.
    print(error.localizedDescription)
}
```

The token must carry the `instagram_basic`, `instagram_manage_insights` and `pages_show_list` permissions, and it must belong to an Instagram Business or Creator account linked to a Facebook Page. If the token administers several Pages, `setup` uses the first Page with a linked Instagram account (it reads up to 100 Pages). Call `reset()` to clear saved credentials.

Each call reads one page of results and does not follow pagination:

- `loadProfileForAnalytics(mediaLimit:)` returns your own profile and recent posts. The limit is kept within 1 to 100; pass `nil` for no explicit limit.
- `searchHashtag(searchedHashtag:)` returns a hashtag's top public posts, ranked by engagement. The hashtag is accepted with or without a leading `#`. It fetches 25 by default; `searchHashtag(searchedHashtag:mediaLimit:)` accepts 1 to 50. On very popular hashtags a high limit can be rejected, and Meta asks for a smaller page.
- `businessDiscovery(account:)` returns another public account's profile and recent posts, for example a competitor's. Your own account must be a Business account (not Creator), and the queried account must be a Business or Creator account; a malformed handle is rejected before any request.

## Returned types
`loadProfileForAnalytics` returns a `Profile` with recent posts; `searchHashtag` and `businessDiscovery` return posts. All are value types with public initializers, so you can build them in your own tests.

Each call fills a different set of post fields:

| Field | searchHashtag | loadProfileForAnalytics | businessDiscovery |
| --- | :---: | :---: | :---: |
| media type, caption, timestamp, media URL, comment count, like count | ✓ | ✓ | ✓ |
| username | | ✓ | ✓ |
| comments enabled | | ✓ | |
| per-post insights (reach, views, interactions) | | ✓ | |

Only `loadProfileForAnalytics` requests per-post insights; the other calls leave them empty. Account-level profile insights are not requested in this release.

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

For a `graphHTTPError`, read Meta's structured error: `error.metaError` returns a `MetaGraphError` (`code`, `subcode`, `type`, `message`) decoded from the body, or `nil` when the body is not Meta's error shape. `error.isExpiredToken` is a shortcut for Meta code 190, so you can prompt the user to sign in again:

```swift
if error.isExpiredToken {
    // Token expired or was revoked; ask the user to re-authenticate.
}
```

## Credentials & security
`setup` saves the Instagram account id in the Keychain, and the Meta token too unless you provide your own token store. Keychain items are read only after the device is first unlocked, and on iOS they are not synced through iCloud Keychain and cannot be restored onto another device. They persist across launches, so `setup` runs once.

- **Your own token store.** Inject an `InstagramGraphAccessTokenProviding` through `ConnectedInsightsGateway(tokenProvider:)` and the package never saves the token.
- **Migration.** Credentials saved in user defaults by versions 3.0.3 and earlier move into the Keychain on first use, and the old copy is removed only after the Keychain write is confirmed.
- **Logging.** Requests are logged through the system log (`OSLog`) with access tokens redacted.
- **macOS.** On macOS the package uses the login keychain, which needs no entitlement or code signing, so the iOS iCloud and backup behavior above does not apply. Check credential storage in your own macOS build.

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
MIT. See [LICENSE](LICENSE).
