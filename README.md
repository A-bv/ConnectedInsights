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
`setup` saves the Instagram account id in the Keychain, and the Meta token too unless you provide your own token provider. Keychain items are read only after the device is first unlocked, and on iOS they are not synced through iCloud Keychain and cannot be restored onto another device. They persist across launches, so `setup` runs once.

- **Your own token provider.** Inject an `InstagramGraphAccessTokenProviding` through `ConnectedInsightsGateway(tokenProvider:)` and the package never saves the token.
- **Migration.** Credentials saved in user defaults by versions 3.0.3 and earlier move into the Keychain on first use, and the old copy is removed only after the Keychain write is confirmed.
- **Logging.** Requests are logged through the system log (`OSLog`) with access tokens redacted.
- **macOS.** On macOS the package uses the login keychain, which needs no entitlement or code signing, so the iOS iCloud and backup behavior above does not apply. Check credential storage in your own macOS build.

## Architecture

The package follows a layered architecture behind a facade:

- **Layer:** a part of the code with one job, which calls the layers below it and never a layer above.
- **Facade:** the object the caller talks to, which hides the layers and passes each call to the layer that handles it.
  - e.g. `ConnectedInsightsGateway` passes a hashtag search to `InstagramHashtagRepository`, a type the caller cannot see.

On the diagram, the Gateway is the facade.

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

<details>
<summary><b>Built with</b></summary>

No third-party dependencies.

| Role | Kind | Name |
| --- | --- | --- |
| Settings | `LIBRARY` | [Security](https://developer.apple.com/documentation/security), for the Keychain |
| Web API | `EXTERNAL` | Meta's Instagram Graph API, at `graph.facebook.com` |

</details>
<details>
<summary><b>Architecture alternatives</b></summary>

- **One client object** builds the URLs, sends the requests and decodes the answers. Here the endpoint builder, the Client and the Repositories split that work, so the Repositories do not depend on `URLSession`.
- **A generic query layer** builds any Graph API request from a description. Here the package makes three data calls, so each has its own small Repository and no generic layer is needed.

</details>

### Workflow

- **Setup:** the Host app hands its token to the Gateway. The Gateway gets the Instagram account id from the account resolver, not from a Repository, and saves it in the Settings.
  - e.g. `InstagramGraphAccountResolver` reads `/me/accounts` through the Client.
- **Data call:** the Gateway passes the call to a Repository, which gets the credentials, builds the URL, fetches through the Client and decodes the answer.
  - e.g. `InstagramHashtagRepository` sends two requests: one finds the hashtag's id, the other gets its top posts.

### Entry

- **Access control:** the Gateway, the models, the errors, the configuration and the token-provider protocol are public. The layers behind the Gateway are internal.
- **Concurrency (Swift 6):** the layers behind the Gateway are `Sendable`, safe to use from any thread.
- **Access check:** asking the Gateway for the access state is optional. A data call made without credentials throws an error.
  - e.g. `missingCredentials`.
- **On demand:** a request starts when the Host app calls the Gateway. The package has no background refresh.

### Logic

- **Repositories:** one per data call.
  - e.g. `InstagramProfileRepository` for `loadProfileForAnalytics`.
- **Endpoint builder:** builds each data call's URL with `URLComponents`, and percent-encodes the hashtag so it cannot add a parameter to the request.
  - e.g. `InstagramGraphEndpointBuilder`.
- **`Decodable`:** a Repository decodes the JSON into the models the Host app receives.
- **Dependency injection:** the Repositories, the Settings, the Client, `URLSession` and the Keychain are each behind a protocol, so a fake can replace each one.

### Networking

- **Errors:** the Client reports a network failure, a bad status or an empty answer, and a Repository reports JSON it cannot decode, each as a case of the error type in [Error handling](#error-handling).

### Persistence

- **Keychain:** keeps the credentials, as [Credentials & security](#credentials--security) describes.
- **`UserDefaults`:** keeps the flag that says setup succeeded.
- **Token provider:** when the Host app gives one, the token comes from it and never from the Keychain, so a token saved earlier cannot be used after the user signs out.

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
