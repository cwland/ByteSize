# ByteSize for iPhone

SwiftUI app (iOS 17+). All logic is in the `ByteSizeKit` Swift package; the `ByteSize` target is views only.

Step-by-step build instructions (what you need, signing, running on your iPhone, Apple Health, passkeys and
TestFlight) are in the main README: [Build the iPhone app](../README.md#build-the-iphone-app). Quick reference:

```
cd ios
cp Local.xcconfig.example Local.xcconfig     # once: your team id and server address
xcodegen generate                            # makes ByteSize.xcodeproj (not committed)
(cd ByteSizeKit && swift test)               # fast logic tests
xcodebuild test -scheme ByteSize -destination 'platform=iOS Simulator,name=iPhone 17'
open ByteSize.xcodeproj                      # run on your iPhone from Xcode
```

Theme colors are generated from the web app: `cd frontend && npx tsx ../scripts/gen-ios-theme.ts`.

Passkeys on the phone need your server's address in `Local.xcconfig` (`PASSKEY_DOMAIN`), and the server
needs `IOS_APP_ID` set (see the main README). Without them the app still signs in with a password.

## TestFlight releases

Pushing a tag like `ios-v0.10.0` runs `.github/workflows/ios-testflight.yml` on GitHub's Xcode 27 runner: it makes the
project, archives a Release build signed automatically with an App Store Connect API key, and uploads it to TestFlight.
The tag sets the version; the run number sets the build number. Pushes that touch `ios/` run `ios-test.yml` (tests and
an unsigned simulator build) instead.

Set these once under the repository's Settings › Secrets and variables › Actions (nothing personal goes in the repo):

| Name | Kind | What |
|---|---|---|
| `APPLE_TEAM_ID` | secret | your Apple developer Team ID |
| `ASC_KEY_ID` | secret | App Store Connect API key ID (Admin role) |
| `ASC_ISSUER_ID` | secret | App Store Connect issuer ID |
| `ASC_KEY_P8_BASE64` | secret | `base64 -i AuthKey_<id>.p8` |
| `DIST_CERT_P12_BASE64` | secret | your Apple Development and Apple Distribution certificates with their private keys: in Keychain Access › My Certificates, select both ("Apple Development: …" and "Apple Distribution: …"), right-click › Export 2 items, save as a `.p12` with a password, then `base64 -i <file>.p12` |
| `DIST_CERT_PASSWORD` | secret | the password you gave that `.p12` |

The build archives with that Development certificate and uploads with that Distribution certificate, so runs don't ask Apple for a new certificate each time (Apple allows only a few per account).
| `PASSKEY_DOMAIN` | variable | your ByteSize server's host name |

```
git tag ios-v0.10.0
git push origin ios-v0.10.0
```
