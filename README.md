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

To sign the user out, call `reset()`.

**What Meta asks for:**

- **Account:** an Instagram Business or Creator account, linked to a Facebook Page. If there are several Pages, the package uses the first one with an Instagram account.
- **Permissions of the token:** `instagram_basic`, `instagram_manage_insights` and `pages_show_list`.

**The three calls:**

| Call | Returns | Posts per call |
| --- | --- | --- |
| `loadProfileForAnalytics` | the user's own profile and recent posts | 1 to 100 |
| `searchHashtag` | the top public posts of a hashtag | 1 to 50, or 25 by default |
| `businessDiscovery` | the profile and recent posts of another account | 12 |

- **One page:** each call reads one page of results, not the next ones.
- **Popular hashtags:** Meta can refuse a high number of posts, so ask for fewer.
- **Other accounts:** the user needs a Business account. The other account can be Business or Creator.

## Returned types
Each call fills different fields of a post:

| Field | searchHashtag | loadProfileForAnalytics | businessDiscovery |
| --- | :---: | :---: | :---: |
| media type, caption, timestamp, media URL, comment count, like count | ✓ | ✓ | ✓ |
| username | | ✓ | ✓ |
| comments enabled | | ✓ | |
| per-post insights (reach, views, interactions) | | ✓ | |

You can create these values yourself in your tests.

## Error handling
Each call throws an `InstagramGraphServiceError`, which says what went wrong:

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
}
```

## Credentials & security
- **Storage:** the token and the account id stay in the device's Keychain, so `setup` runs only once. On iOS, they are never copied to another device.
- **Your own storage:** to keep the token yourself, pass a `tokenProvider` to `ConnectedInsightsGateway`. The package then never saves it.
- **Logs:** tokens are hidden.
- **macOS:** the package uses the login keychain, so check the storage in your own Mac app.

## Accessibility

**Not graded.** This package has no screen.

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

```sh
swift test
```

The tests run offline, with a fake Keychain and a fake network. Tests against the real API run only [on request](docs/live-tests.md).

## License
MIT. See [LICENSE](LICENSE).
