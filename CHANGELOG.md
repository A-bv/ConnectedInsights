# Changelog

All notable changes to this project are documented here. This project adheres to
[Semantic Versioning](https://semver.org).

## [Unreleased]

## [5.1.0] - 2026-12-29

### Added
- `InstagramPost.id` exposes the media's Graph API id, requested in every call that returns posts, so
  an app has a stable identifier for a post in a list.

### Fixed
- A cancelled call now throws `CancellationError` instead of a network error, so a user-cancelled
  request is no longer reported as a connection failure. A genuine connection error stays a network
  error.
- Signing out reports the Keychain's own delete result instead of reading the values back, so a
  failed delete whose follow-up read also fails is no longer reported as a successful sign-out.

## [5.0.0] - 2026-12-28

### Changed
- `reset()` now returns `Bool` (`@discardableResult`): `true` when the credentials were cleared,
  `false` when a stored value survived (for example a refused Keychain delete). Existing `reset()`
  call sites keep compiling, but a type that conforms to `ConnectedInsightsGatewayProtocol` itself
  must update its `reset()` signature, so this is a major release.

### Fixed
- A network error no longer carries the failing URL, so the access token in its query can no longer
  leak through an error an app logs in full. The error keeps only its code.
- Data calls are refused while setup is incomplete, matching `accessState()`: a setup that failed
  partway, or a reset whose Keychain delete was refused, no longer keeps serving the stale account.

## [4.4.0] - 2026-12-26

### Added
- `InstagramGraphServiceError.metaError` decodes Meta's error object (`code`, `subcode`, `type`,
  `message`) from a `graphHTTPError` body, and `isExpiredToken` flags Meta code 190, so callers can
  react to an expired token without parsing strings. Both return `nil`/`false` when there is no
  readable error body.

### Changed
- `searchHashtag` trims the hashtag and drops a leading `#`, returning an empty result for a blank
  one without a request, and the profile media limit is kept within 1...100, so out-of-range input is
  handled before it reaches Meta.
- Account setup reads up to 100 Pages and routes a malformed response through the shared
  `decodingFailed` path, whose body now names the failing coding path, so an account linked beyond
  the default page size is found and a schema change is diagnosable.
- The default networking session now has no URL cache, so Graph responses are always fetched fresh
  and nothing with a token in the URL is written to a shared cache.
- Profile analytics no longer requests the posts' `comments` field, only `comments_count` and
  `is_comment_enabled`, so the package does not pull other people's comment text it never uses.
- When the host injects a token provider, that provider is now the only source of the token: a
  signed-out provider no longer falls back to a token this package stored earlier, and setup clears
  any previously stored token. The gateway and the credentials provider resolve the token in one
  shared place.

### Fixed
- A long Graph error response is no longer truncated before it is stored, so `isExpiredToken` and
  `metaError` still work when Meta's error object sits after a long message.

## [4.3.0] - 2026-12-22

### Fixed
- Setup no longer writes the Meta token into the Keychain when the host injects a token provider, so
  the bring-your-own-store option really keeps the token out of this package. Setup also reads the
  stored credentials back before reporting ready, so a rejected Keychain write surfaces as an error
  instead of a gateway that reports ready with nothing stored.
- The hashtag-id response is decoded inside a do/catch, so a schema change from Meta surfaces as
  `InstagramGraphServiceError.decodingFailed` naming the type and coding path, not a raw
  `DecodingError`.

### Added
- Public initializers on `Profile`, `InstagramPost` and the insight types, so a consumer can build
  them for fixtures and test doubles.
- `Equatable` and `Sendable` conformance on `ConnectedInsightsAccessState` and
  `ConnectedInsightsError`, so a caller can compare the state and pass it off the main actor.
- An Architecture section in the README, with a layered diagram (light and dark) under `docs/`.

### Changed
- Corrected the README and doc comments to match the code: `searchHashtag` returns `top_media`
  ranked by engagement (not recency), one page is read (pagination is not followed), and
  `Profile.insights` is always `nil` because account-level insights are not requested.

### Compatibility
- `ConnectedInsightsGatewayProtocol` gained requirements in 4.1.0 and 4.2.0. A type that conforms to
  it must add them, which is a source break for that narrow case. The protocol exists so a host can
  substitute the gateway in its own tests; depend on the concrete `ConnectedInsightsGateway` to
  avoid this.

## [4.2.0] - 2026-12-01

### Changed
- Target Graph API v27 (was v23); the production configuration default is now `v27.0`. Validated
  live against v27: profile analytics, hashtag search, business discovery, and account resolution
  all decode unchanged.
- The default page size for `searchHashtag(searchedHashtag:)` increased from 5 to 25, so an
  unchanged call now returns up to 25 top posts instead of 5.

### Added
- A `mediaLimit` parameter on `searchHashtag`, threaded through the hashtag repository and the
  `top_media` endpoint builder, so callers can fetch more than the previous fixed five top posts.
  The `searchHashtag(searchedHashtag:)` convenience overload now defaults to 25 posts, and the new
  `searchHashtag(searchedHashtag:mediaLimit:)` accepts 1 to 50.

### Notes
- The limit is kept within the Graph API's 1 to 50 range. The default of 25 was validated live
  against v27 as safe up to and including high-volume hashtags such as `travel`. Limits near 50 can
  still be rejected with a `graphHTTPError` on very high-volume hashtags, where Meta asks for a
  smaller page size.
- Removed the `testExpensiveCaptionProbeAgainstMeta` live probe. It reproduced a v23 `top_media`
  500 at limit 10 with `caption`; on v27 that no longer occurs (25 posts with the full field set
  succeed even for high-volume hashtags), so the probe documented behavior that no longer exists.

## [4.1.0] - 2026-07-10

### Added
- `ConnectedInsightsGateway.businessDiscovery(account:)` — fetches another public account's
  `Profile` and recent media via Meta's `business_discovery` field (e.g. for competitor analysis).
  The handle is accepted with or without a leading `@` and is strictly validated before use, so a
  malformed handle throws `InstagramGraphServiceError.invalidAccountUsername` without a network
  round-trip. The queried account must be a Business/Creator account, and the caller's own account
  must be a Business account (a Meta constraint on `business_discovery`).
- `InstagramGraphServiceError.invalidAccountUsername(_:)` for handles that are empty, too long, or
  contain characters outside the permitted set. **Note:** consumers that switch exhaustively over
  `InstagramGraphServiceError` will need to handle the new case.

## [4.0.0] - 2026-07-10

### Changed
- **Renamed the package and module from `InstagramGraph` to `ConnectedInsights`.** "Instagram" is a
  Meta trademark; the library now uses it only descriptively (it is a client *for* the Instagram
  Graph API) rather than as the product name. **Breaking:** update your dependency URL to
  `.../ConnectedInsights` and change `import InstagramGraph` to `import ConnectedInsights`. The
  public API (types, methods, `InstagramGraphServiceError`) is otherwise unchanged; GitHub redirects
  the old repository URL so existing Swift Package Manager references keep resolving.
- **Adopted the Swift 6 language mode** (`swift-tools-version: 6.0`, `swiftLanguageModes: [.v6]`).
  Builds clean under complete strict concurrency. Deployment targets are unchanged (iOS 15 / macOS
  12); consuming the package now requires the Swift 6 compiler (Xcode 16+).
- The public response models (`Profile`, `InstagramPost`, `InstagramMediaType`, and the insight
  types) and internal configuration/value types now conform to `Sendable`, so results cross the
  `@MainActor` gateway's isolation boundary cleanly under strict concurrency.

## [3.1.0] - 2026-06-29

### Security
- Credentials (the Meta token and resolved Instagram business-account id) are now stored in the
  **Keychain** instead of `UserDefaults`, using `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
  so they are not synced to iCloud or included in device backups.
- Credentials persisted in `UserDefaults` by versions ≤ 3.0.3 are migrated into the Keychain
  automatically on first use. The plaintext copy is removed only after the Keychain write is
  confirmed by read-back, so a failed write never destroys the credential — migration is retried
  on the next launch.
- User-supplied values (hashtag search terms) are strictly percent-encoded when building Graph
  API URLs, closing a query-injection vector where characters such as `&`, `=`, and `+` could
  break out of the `q` parameter.

### Changed
- Graph API URLs are now assembled with `URLComponents` for consistent, correct encoding.
- Decoding failures now surface the failing coding path / type (not just a body preview), making
  Graph API schema changes easier to diagnose.

### Notes
- **macOS integrators:** Keychain access requires the app to be signed with the appropriate
  data-protection / Keychain Sharing entitlement. Validate credential persistence in a signed
  build before shipping.

## [3.0.3]

### Changed
- An unmatched hashtag search now returns an empty array instead of throwing, so a caller can show a
  "no results" state distinct from a network or server failure that warrants a retry.

## [3.0.2]
- Previous releases. See git history.
