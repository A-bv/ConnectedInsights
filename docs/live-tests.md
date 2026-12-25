# Live tests

These tests run against the real Meta Graph API and the system Keychain. They are gated behind environment variables, so `swift test` on its own never runs them.

## Live Meta tests
Exercise the real Graph API. Requires a valid token from the [Meta Graph API Explorer](https://developers.facebook.com/tools/explorer/):

```sh
META_GRAPH_TOKEN="..." swift test --filter MetaLiveTests
# Target a specific hashtag (default: travel):
META_GRAPH_TOKEN="..." META_TEST_HASHTAG="cars" swift test --filter MetaLiveTests
# Target a business_discovery account (default: natgeo):
META_GRAPH_TOKEN="..." META_TEST_DISCOVERY_ACCOUNT="nike" swift test --filter MetaLiveTests
```

Meta limits hashtag search to 30 unique hashtags per 7 days. **Do not commit tokens or account secrets.**

## Live Keychain tests
Verify credential storage against the real system Keychain (gated separately because Keychain access can be unavailable in headless CI):

```sh
RUN_KEYCHAIN_LIVE=1 swift test --filter KeychainStoreLiveTests
```
