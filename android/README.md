# Call Guard Android

This is the initial native Android project scaffold for the existing Call Guard web application.

## Current implementation
- Kotlin Android application shell.
- WebView loads the existing hosted Call Guard app.
- Android CallScreeningService is declared.
- User can request the Android call-screening role.
- Safe default: all calls are allowed. No caller is automatically blocked.

## Build
Open this `android/` directory in Android Studio with JDK 17 and Android SDK 35 installed. Allow Gradle sync, then build the debug APK.

## Important before Play release
- Replace the initial application ID `jp.callguard.app` if a different Play package ID has already been registered.
- Add automated tests and a release signing configuration.
- Verify the hosted web app's authentication and privacy behavior inside WebView.
- Implement a reviewed, server-backed caller reputation lookup in CallGuardScreeningService before displaying or silencing calls. Never block based on unverified or low-confidence reports.
- Test role onboarding, incoming calls, dual-SIM devices, offline behavior, and Android versions supported by the Play target.
- Complete Play Console declarations, privacy policy, data safety, account deletion and testing requirements.

This scaffold is source code, not a signed release APK/AAB and not yet Play-ready.
