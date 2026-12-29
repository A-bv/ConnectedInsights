# ConnectedInsights

**A Swift package that gets Instagram profiles, statistics and top hashtag posts from Meta's API.**

[![CI](https://github.com/A-bv/ConnectedInsights/actions/workflows/ci.yml/badge.svg)](https://github.com/A-bv/ConnectedInsights/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![iOS 15+ | macOS 12+](https://img.shields.io/badge/platform-iOS%2015%2B%20%7C%20macOS%2012%2B-007AFF?logo=apple&logoColor=white)
![SPM](https://img.shields.io/badge/SPM-compatible-success)
![Meta Graph API v27.0](https://img.shields.io/badge/Meta%20Graph%20API-v27.0-0866FF?logo=meta&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE)

Your app signs the user in and gives the package their Meta token. The package sends the requests and returns plain Swift values.

## Install
In Xcode, **File ▸ Add Package Dependencies…** and paste:

```
https://github.com/A-bv/ConnectedInsights
```

## Usage
Create one gateway, and set it up once after the user signs in:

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

To sign the user out, call `reset()`. It returns `false` if the saved credentials couldn't be deleted.

**What Meta asks for:**

- **Account:** an Instagram Business or Creator account, linked to a Facebook Page. If there are several Pages, the package uses the first one with an Instagram account.
- **Permissions of the token:** `instagram_basic`, `instagram_manage_insights` and `pages_show_list`.
- **Expired token:** Meta's long-lived tokens last about 60 days. When an error's `isExpiredToken` is true, sign the user in again and call `setup` with the new token. If you use your own `tokenProvider`, make it return the new token instead.

**The three calls:**

| Call | Returns | Posts per call |
| --- | --- | --- |
| `loadProfileForAnalytics` | the user's own profile and recent posts | 1 to 100 |
| `searchHashtag` | the top public posts of a hashtag | 1 to 50, or 25 by default |
| `businessDiscovery` | the profile and recent posts of another account | 12 |

- **One page:** each call reads one page of results, not the next ones.
- **Hashtag limit:** Meta lets each account search 30 different hashtags in any 7 days.
- **Popular hashtags:** Meta can refuse a high number of posts, so ask for fewer.
- **Other accounts:** the user needs a Business account. The other account can be Business or Creator.

## Returned types
Each call fills different fields of a post:

| Field | searchHashtag | loadProfileForAnalytics | businessDiscovery |
| --- | :---: | :---: | :---: |
| id, media type, caption, timestamp, media URL, comment count, like count | ✓ | ✓ | ✓ |
| username | | ✓ | ✓ |
| comments enabled | | ✓ | |
| per-post insights (reach, views, interactions) | | ✓ | |

You can create these values yourself in your tests.

## Error handling
Each call throws an `InstagramGraphServiceError`, which says what went wrong. If the setup isn't complete, a data call throws a `ConnectedInsightsError` instead:

```swift
do {
    let profile = try await gateway.loadProfileForAnalytics()
} catch let error as InstagramGraphServiceError {
    if error.isExpiredToken {
        // Ask the user to sign in again.
    } else if let metaError = error.metaError {
        print(metaError.message ?? "")        // what Meta answered
    } else {
        print(error.localizedDescription)     // e.g. no connection
    }
} catch let error as ConnectedInsightsError {
    print(error.localizedDescription)         // says what is missing
}
```

A cancelled call throws `CancellationError`.

## Credentials & security
- **Storage:** the token and the account id stay in the device's Keychain, so `setup` runs only once. On iOS, they are never copied to another device.
- **Your own storage:** to keep the token yourself, pass a `tokenProvider` to `ConnectedInsightsGateway`. The package then never saves it.
- **Logs:** tokens are hidden.
- **macOS:** the package uses the login keychain, so check the storage in your own Mac app.

## Accessibility

**Not graded.** This package has no screen.

## Architecture

<p align="center">
  <a href="docs/architecture-dark.png">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/architecture-dark.png">
      <img src="docs/architecture-light.png" width="100%" alt="Layered architecture diagram: the Host app calls the Gateway. The Gateway saves and reads the Settings, finds the account through the Client, and routes each data call to a Repository. Repositories read the Settings and fetch through the Client. The Client calls the Web API over HTTPS.">
    </picture>
  </a>
  <br>
  <sub>Full size: <a href="docs/architecture-light.png">light</a> · <a href="docs/architecture-dark.png">dark</a></sub>
</p>

Your app talks only to the **Gateway**. Behind it, the three main layers are **Logic** (the work behind each data call), **Persistence** (what is saved on the device) and **Networking** (talking to the server). The **Settings** keep the token between launches. If you pass a `tokenProvider`, your app keeps it instead.

- **Fresh data:** each data call asks Meta again. The package keeps no answers and does nothing in the background.
- **Tests:** your app's tests can replace the Gateway with a fake one, thanks to `ConnectedInsightsGatewayProtocol`.
- **No third-party package:** the code uses only Apple's frameworks.

## Tests

```sh
swift test
```

The tests run offline, with a fake Keychain and a fake network. Tests against the real API run only [on request](docs/live-tests.md).

## License
MIT. See [LICENSE](LICENSE).
