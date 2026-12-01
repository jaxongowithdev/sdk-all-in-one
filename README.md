# all_in_one_sdk

All-in-one Flutter SDK for dynamic Firebase, Facebook, TikTok, and Tenjin configuration.

## Important — Android setup

Required for Firebase Analytics on Android (API-driven config, no `google-services.json`).

Add **one line** in your Flutter host app `android/app/build.gradle.kts` inside `android { defaultConfig { ... } }`:

```kotlin
manifestPlaceholders["applicationName"] = "com.example.all_in_one_sdk.AllInOneSdkApplication"
```

This wires `AllInOneSdkApplication` so Firebase Measurement reads API `googleAppId` via `getResources()`. Without it, Analytics may not initialize correctly.

## Install

Add dependency to your app `pubspec.yaml`:

```yaml
dependencies:
  all_in_one_sdk:
    git:
      url: https://github.com/jaxongowithdev/sdk-all-in-one.git
```

## How It Works

- Flutter only sends config when your API returns new values.
- Native (Android/iOS) initializes SDKs immediately.
- Native caches config and auto-initializes on next launches.
- If a SDK block is missing or incomplete, that SDK is skipped (no throw).

## API Response Format

Your backend returns a JSON object. Flutter parses each block with `FirebaseDynamicConfig.fromApiMap`, `FacebookSdkConfig.fromApiMap`, `TikTokSdkConfig.fromApiMap`, and `TenjinSdkConfig.fromApiMap`, then calls `SdkBootstrap.apply`.

Each top-level key is optional — omit or set `null` to skip that SDK.

**Recommended example** (keys to return from your API — optional fields use SDK defaults):

```json
{
  "firebase": {
    "googleAppId": "1:85289965729:android:e76c03eea20fb281df78e0",
    "gcmSenderId": "85289965729",
    "apiKey": "AIzaSyA8j6sN0JJODjnRRm6JgMMuVUjfA4Ec5HU",
    "projectId": "cakhia66net",
    "storageBucket": "cakhia66net.firebasestorage.app"
  },
  "facebook": {
    "applicationId": "123456789012345",
    "clientToken": "your-client-token"
  },
  "tiktok": {
    "appId": "com.cakhiatv.orbit.app",
    "tiktokAppId": "YOUR_TIKTOK_APP_ID",
    "accessToken": "your-access-token"
  },
  "tenjin": {
    "sdkKey": "YOUR_TENJIN_SDK_KEY"
  }
}
```

| Block | Recommended keys | Omitted (SDK default) |
|-------|------------------|------------------------|
| `firebase` | `googleAppId`, `gcmSenderId`, `apiKey`, `projectId`, `storageBucket` | `isAnalyticsEnabled` → `true` · `bundleId` → host app bundle id (iOS) |
| `facebook` | `applicationId`, `clientToken` | `displayName`, `autoLogAppEventsEnabled`, `advertiserIdCollectionEnabled` |
| `tiktok` | `appId`, `tiktokAppId`, `accessToken` | `debugModeEnabled` → `false` · `autoTrackingEnabled` / `trackingEnabled` → `true` |
| `tenjin` | `sdkKey` | `debugLogs` → off |

**Full example (all keys):**

```json
{
  "firebase": {
    "googleAppId": "1:85289965729:android:e76c03eea20fb281df78e0",
    "gcmSenderId": "85289965729",
    "apiKey": "AIzaSyA8j6sN0JJODjnRRm6JgMMuVUjfA4Ec5HU",
    "projectId": "cakhia66net",
    "storageBucket": "cakhia66net.firebasestorage.app",
    "isAnalyticsEnabled": true,
    "bundleId": "com.cakhiatv.orbit.app"
  },
  "facebook": {
    "applicationId": "123456789012345",
    "clientToken": "your-client-token",
    "displayName": "My App",
    "autoLogAppEventsEnabled": true,
    "advertiserIdCollectionEnabled": true
  },
  "tiktok": {
    "appId": "com.cakhiatv.orbit.app",
    "tiktokAppId": "YOUR_TIKTOK_APP_ID",
    "accessToken": "your-access-token",
    "debugModeEnabled": false,
    "autoTrackingEnabled": true,
    "trackingEnabled": true
  },
  "tenjin": {
    "sdkKey": "YOUR_TENJIN_SDK_KEY",
    "debugLogs": true
  }
}
```

> **Note:** `firebase.googleAppId` is per-platform — use the Android `mobilesdk_app_id` on Android, iOS `GOOGLE_APP_ID` on iOS. Other Firebase keys are usually the same across platforms.

Generate Android `firebase` block from `google-services.json`:

```bash
./convertSDK-Android.sh
```

### Firebase

| Key | Required | Source | Notes |
|-----|----------|--------|-------|
| `googleAppId` | Yes | Android: `client[].client_info.mobilesdk_app_id` · iOS: plist `GOOGLE_APP_ID` | Per-platform value, same key name |
| `gcmSenderId` | Yes | `project_info.project_number` | FCM sender id |
| `apiKey` | Yes | `client[].api_key[0].current_key` | |
| `projectId` | Yes | `project_info.project_id` | |
| `storageBucket` | No | `project_info.storage_bucket` | Recommended |
| `isAnalyticsEnabled` | No | — | Default `true` in SDK; send `false` to disable |
| `bundleId` | No | plist `BUNDLE_ID` | Default: host app bundle id (iOS only) |

No `google-services.json` / `GoogleService-Info.plist` in the host app — config comes from API only.

### Facebook

Same keys on Android and iOS. `SdkBootstrap.apply` writes `applicationId`,
`clientToken`, and `displayName` into the Facebook SDK at runtime, and turns on
SKAdNetwork reporting.

Do not add `NSUserTrackingUsageDescription` or `SKAdNetworkItems` to the host
`Info.plist`. The plugin does not write those keys. Facebook, TikTok, and
Tenjin still configure from `sdk.json`. Without the tracking string the plugin
does not call `requestTrackingAuthorization`, so the app does not crash, and
advertiser ID collection stays off. Without `SKAdNetworkItems`, SKAdNetwork
postbacks stay off and Facebook sets `isSKAdNetworkReportEnabled` to false.
App events, TikTok events, and Tenjin `connect` still run.

| Key | Required | Aliases | Notes |
|-----|----------|---------|-------|
| `applicationId` | Yes | `appId`, `facebookAppId` | Facebook App ID |
| `clientToken` | No | — | Strongly recommended on both platforms |
| `displayName` | No | — | Shown in Facebook login / settings |
| `autoLogAppEventsEnabled` | No | — | Omit = SDK default unchanged |
| `advertiserIdCollectionEnabled` | No | — | Omit = SDK default unchanged |

### Facebook App Events

After a valid Facebook config is applied, the native SDK now sends and flushes
the custom probe event `all_in_one_sdk_ready`. This gives you a deterministic
event to check in **Meta Events Manager → Test Events**; it does not depend on
automatic app-activation logging.

Send standard or custom conversion events after configuration:

```dart
await FacebookSdk.trackEvent(
  'Purchase',
  parameters: {
    '_valueToSum': 9.99,
    'fb_currency': 'USD',
  },
);
```

Only string, number, and boolean parameter values are passed to Meta. Each
event is flushed immediately. A successful method call means the native SDK
accepted and queued the event; network delivery and event eligibility still
depend on the Meta app's Android package/signing-key hash or iOS bundle ID,
network access, consent settings, and the app ID/client token being valid.

### TikTok

**iOS only.** Android accepts the call as a no-op (no error).

| Key | Required | Aliases | Notes |
|-----|----------|---------|-------|
| `appId` | Yes | `applicationId`, `bundleId` | Host app id / bundle id |
| `tiktokAppId` | Yes | `ttAppId` | From TikTok Events Manager |
| `accessToken` | No | — | Strongly recommended; without it iOS uses deprecated init |
| `debugModeEnabled` | No | — | Default `false` |
| `autoTrackingEnabled` | No | — | Default `true`; set `false` to disable auto events |
| `trackingEnabled` | No | — | Default `true`; set `false` to stop all events |

### Tenjin

**iOS only.** Android accepts `configureTenjinSdk` and does nothing, so `SdkBootstrap.apply(tenjin: ...)` does not throw there.

Put the SDK key from the Tenjin dashboard in the remote JSON. Do not hardcode it in the host app. On iOS the plugin calls `TenjinSDK.initialize` then `connect`, caches the map, and applies it again on the next launch.

Xcode shows the result on both Debug and Release:

- `[AllInOneSdk] Tenjin connect OK attribution=...`
- `[AllInOneSdk] Tenjin connect FAILED domain=... code=...`

Set `debugLogs` to `true` to also forward Tenjin's own logs as `[Tenjin] ...`. The plugin does not call `requestTrackingAuthorization`. If `NSUserTrackingUsageDescription` is missing, connect still runs and tracking stays off.

| Key | Required | Aliases | Notes |
|-----|----------|---------|-------|
| `sdkKey` | Yes | `apiKey`, `apiToken` | Tenjin dashboard SDK key |
| `debugLogs` | No | — | Default off. `true` enables Tenjin verbose logs |

## Usage

```dart
import 'package:all_in_one_sdk/all_in_one_sdk.dart';

Future<void> initFromApi(Map<String, dynamic> api) async {
  await SdkBootstrap.apply(
    firebase: FirebaseDynamicConfig.tryFromApiMap(api['firebase']),
    facebook: FacebookSdkConfig.tryFromApiMap(api['facebook']),
    tiktok: TikTokSdkConfig.tryFromApiMap(api['tiktok']),
    tenjin: TenjinSdkConfig.tryFromApiMap(api['tenjin']),
  );
}
```

Or pass the full API map directly:

```dart
await SdkBootstrap.apply(
  firebase: FirebaseDynamicConfig.fromApiMap({
    'googleAppId': '1:85289965729:android:e76c03eea20fb281df78e0',
    'gcmSenderId': '85289965729',
    'apiKey': 'AIzaSyA8j6sN0JJODjnRRm6JgMMuVUjfA4Ec5HU',
    'projectId': 'cakhia66net',
    'storageBucket': 'cakhia66net.firebasestorage.app',
    'isAnalyticsEnabled': true,
    'bundleId': 'com.cakhiatv.orbit.app',
  }),
  facebook: FacebookSdkConfig.fromApiMap({
    'applicationId': '123456789012345',
    'clientToken': 'your-client-token',
    'displayName': 'My App',
    'autoLogAppEventsEnabled': true,
    'advertiserIdCollectionEnabled': true,
  }),
  tiktok: TikTokSdkConfig.fromApiMap({
    'appId': 'com.cakhiatv.orbit.app',
    'tiktokAppId': 'YOUR_TIKTOK_APP_ID',
    'accessToken': 'your-access-token',
    'debugModeEnabled': false,
    'autoTrackingEnabled': true,
    'trackingEnabled': true,
  }),
  tenjin: TenjinSdkConfig.fromApiMap({
    'sdkKey': 'YOUR_TENJIN_SDK_KEY',
    'debugLogs': true,
  }),
);
```

## Optional Config

- `firebase: null` → skip Firebase init
- `facebook: null` → skip Facebook init
- `tiktok: null` → skip TikTok init (Android always no-op)
- `tenjin: null` → skip Tenjin init (Android always no-op)
- all `null` → SDK init is skipped completely

## Android vs iOS (no `google-services.json`)

| | iOS | Android |
|---|-----|---------|
| Config | `FIROptions` from API | `FirebaseOptions` from API |
| Analytics | Works with options only | Also needs `R.string.google_app_id` |
| TikTok | Native SDK initialized | Ignored (no-op) |
| Tenjin | `initialize` + `connect` from `sdkKey` | Ignored (no-op) |

This plugin handles Android **without** `google-services.json` (config from API only, like iOS):

- `FirebaseBootstrapProvider` — restore cached Firebase strings before Flutter starts
- `AllInOneSdkApplication` — see [Important — Android setup](#important--android-setup) above
