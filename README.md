# Daymark iOS release package

Native SwiftUI app for iPhone (iOS 17+). The shared Xcode scheme, app icon, privacy manifest, store copy, privacy-policy draft, and Codemagic cloud-build workflow are included.

## Build and upload from Windows

1. Enroll in the Apple Developer Program and create an App Store Connect app record. The bundle identifier in this project is `com.samuelwebster.daymark`; change it in the project and `codemagic.yaml` if unavailable or if you want another identifier.
2. Put the contents of this folder in a GitHub repository. Do not commit signing keys or API key files.
3. In Codemagic, add the GitHub repository. Add an App Store Connect integration named `daymark_app_store_connect` with an API key that has the required App Manager permission. Codemagic uses that integration for signing and TestFlight upload.
4. Start the `Daymark iOS` workflow. It builds the shared `Daymark` scheme, signs the app, and uploads to TestFlight. It does not automatically release the app publicly.
5. Install the TestFlight build on a real iPhone. Check age-based and date-based setup, notification permission granted and denied, changing the date/name/time, and reminders after the app has been closed. Fix any issues from the cloud build before App Review.
6. In App Store Connect, upload at least one genuine screenshot from the built app for a supported iPhone size. Add the public HTTPS privacy-policy URL after hosting `AppStore/privacy-policy.html`, confirm the support URL, and fill in app privacy, age rating, export compliance, pricing, and availability.
7. Choose the processed build in App Store Connect, submit it for review, and release it after approval.

## Notification behavior

The app uses local notifications; there is no account, analytics, advertising, or app server. It schedules a rolling window of up to 60 individual reminders so each notification can contain the right day count. When Daymark opens, it refreshes the queue. If the app is not opened for more than 60 days, reminders pause until the app is opened again.

## Privacy

The app stores its display name and retirement date in app-local preferences. When the user chooses a retirement age, the birth date is only used on-device to calculate the target date and is not saved. No entered information is transmitted. `PrivacyInfo.xcprivacy` declares the UserDefaults required-reason API used by SwiftUI AppStorage.

## Release limitations

This workspace has no Xcode/macOS environment, so this project has not been compiled or run in an iOS simulator. The cloud workflow is included to do that from Windows, but a successful build and physical-device test are still required before submission. App Store Connect still requires your Apple account, signing setup, public policy/support URLs, and genuine screenshots. Apple makes the final review decision.
