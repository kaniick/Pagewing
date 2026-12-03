# TestFlight

`.github/workflows/testflight.yml` archives Pagewing on a macOS runner, signs it with Apple's
cloud-managed certificates through an App Store Connect API key, and uploads it to TestFlight.
It runs when started by hand (Actions › TestFlight › Run workflow) or on a `v*` tag. Without the
secrets it skips the upload and passes.

The four repository secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` base64, `APPLE_TEAM_ID`)
are the same Admin API key used for Thryve and are already set on this repository.

## Before the first build

1. **Bundle ID.** `com.innovativeholdings.pagewing` is registered under Certificates, Identifiers
   & Profiles › Identifiers. No extra capabilities are needed (speech recognition and the
   microphone don't need entitlements). The test bundle ID isn't uploaded and needs nothing.
2. **App record.** App Store Connect › Apps › **+** › New App:
   - Platform: iOS
   - Name: Pagewing (must be unique on the App Store; if taken try "Pagewing Reading" — the
     name under the icon stays "Pagewing")
   - Primary language: English (U.S.)
   - Bundle ID: `com.innovativeholdings.pagewing`
   - SKU: `pagewing-ios`
   - User access: Full Access
3. Run **Actions › TestFlight › Run workflow** on `main`.
4. When the build finishes processing, add it to an **Internal Testing** group with your Apple ID.
   Internal testing needs no Beta App Review. The app declares no non-exempt encryption.

Kids' devices: install TestFlight on the iPad signed in with an Apple ID that is an internal
tester, or add the kids' Apple IDs as internal testers (they must be App Store Connect users),
or use an external group (requires Beta App Review, about a day).
