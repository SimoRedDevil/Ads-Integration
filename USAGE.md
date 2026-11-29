# ads_integration

AdMob and AppLovin MAX for Flutter, built mainly for iOS (iPhone and iPad). A remote JSON file decides which network and which ad unit serves each ad format.

- App open, banner, interstitial, native and rewarded ads.
- Preloads ads while your existing splash screen is visible, with a 30 second timeout.
- Google UMP consent, then Apple's App Tracking Transparency (ATT) dialog.
- Remote config with caching and an optional bundled fallback.
- Waterfalls, retries with backoff, ad expiry, protection against overlapping ads, and a "remove ads" switch.

The package does **not** include a splash screen. The host app provides it.

---

## Instructions for AI coding agents

You are integrating this package into an existing Flutter app. Follow steps 1 to 8 in order.

### Rules

1. **Do not call `google_mobile_ads`, `applovin_max` or `app_tracking_transparency` directly.** Do not call `MobileAds.instance.initialize()`, `AppLovinMAX.initialize()`, or request ATT or UMP consent yourself. The package does all of this in the required order. A second AppLovin listener would replace the package's listener and break it.
2. **Do not hardcode ad unit IDs or the AppLovin SDK key** in Dart code. They come from the remote config. The only native exception is the AdMob **app ID** (step 2).
3. **Do not create a new splash screen.** Use the one the app already has. If you cannot find one, ask the user.
4. **Do not navigate away from the splash screen before `initialize` completes.** Do not add your own timeout or fixed delay around it.
5. **Do not edit this package** to fit the app. Use `AdsOptions`.
6. **Never invent IDs, URLs or SKAdNetwork identifiers.** Ask the user, or copy them from the vendor's official page.
7. Use `useTestAds: kDebugMode`. Clicking live ads during development can get the ad account suspended.
8. Remove any previous ad integration from the app first (old initialization code, ATT requests, consent code).

### Ask the user for these values before you start

| Value | Required | Example format |
|---|---|---|
| Remote config URL (`https`) | Yes | `https://raw.githubusercontent.com/<owner>/<repo>/main/<app>.json` |
| AdMob **iOS app ID** (contains `~`) | Yes, even if only AppLovin is used | `ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY` |
| AdMob Android app ID | Only if the app ships on Android | same format |
| Wording of the ATT permission message | Yes (suggest one) | see step 2 |
| Where interstitial, rewarded, banner and native ads should appear | Yes | "interstitial after each finished level" |
| Whether there is a "remove ads" purchase | Yes | how to read the purchase state |

> The AdMob app ID is needed even for an AppLovin-only config: consent uses Google UMP, and the Google SDK **crashes at launch** if the app ID is missing.

---

## Step 1: Add the dependency

Requirements: Flutter **3.44 or newer**, Dart **3.12 or newer**.

`pubspec.yaml`:

```yaml
dependencies:
  ads_integration:
    git:
      url: https://github.com/SimoRedDevil/Ads-Integration.git
      ref: main # Prefer a release tag, e.g. v1.0.0, so builds stay reproducible.
```

```sh
flutter pub get
```

If the app already depends directly on `google_mobile_ads`, `applovin_max` or `app_tracking_transparency`, remove those lines so versions cannot conflict.

---

## Step 2: Configure iOS

### 2.1 Minimum iOS version: 15.0

Xcode 27 refuses to build targets below iOS 15. Make all three changes. If the app already targets a higher version, keep the higher one.

**`ios/Podfile`**: set the platform and force the same target on every pod.

```ruby
platform :ios, '15.0'
```

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    # Add after the line above.
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end
end
```

**`ios/Runner.xcodeproj/project.pbxproj`**: set every `IPHONEOS_DEPLOYMENT_TARGET` to `15.0`.

If `ios/Podfile` does not exist yet, run `flutter build ios --config-only` to generate it. `applovin_max` is installed through CocoaPods. Flutter may warn that it does not support Swift Package Manager; the warning is expected.

### 2.2 `ios/Runner/Info.plist`

Add these keys inside the top-level `<dict>`:

```xml
<!-- The user's AdMob iOS APP ID (with "~"), not an ad unit ID. -->
<key>GADApplicationIdentifier</key>
<string>ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY</string>

<!-- The text inside Apple's ATT dialog. -->
<key>NSUserTrackingUsageDescription</key>
<string>This identifier will be used to deliver personalized ads to you.</string>

<key>SKAdNetworkItems</key>
<array>
  <dict>
    <key>SKAdNetworkIdentifier</key>
    <string>cstr6suwn9.skadnetwork</string>
  </dict>
  <!-- Add the rest of the official lists. See below. -->
</array>
```

- **Without `NSUserTrackingUsageDescription` the app crashes** when ATT is requested, and App Review rejects it.
- `cstr6suwn9.skadnetwork` is Google's own ID and is **not** the complete list. Copy the current full list from [Google's iOS quick start](https://developers.google.com/admob/ios/quick-start#update_your_infoplist). If the app uses AppLovin, also merge in the list from the SKAdNetwork page of the [AppLovin MAX docs](https://support.axon.ai/en/max/flutter/overview/integration). Remove duplicates.
- If the app is localized, translate `NSUserTrackingUsageDescription` in each `InfoPlist.strings`.
- The ATT dialog itself is drawn by iOS. It has two buttons, **Allow** and **Ask App Not to Track**. Their labels cannot be changed.

---

## Step 3: Configure Android (skip for iOS-only apps)

`android/app/src/main/AndroidManifest.xml`:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>
    <application>
        <meta-data
            android:name="com.google.android.gms.ads.APPLICATION_ID"
            android:value="ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY"/>
    </application>
</manifest>
```

Set `minSdk` to at least 24. Ad unit IDs differ between iOS and Android, so use a separate config URL per platform:

```dart
final configUrl = defaultTargetPlatform == TargetPlatform.iOS
    ? 'https://example.com/myapp_ios.json'
    : 'https://example.com/myapp_android.json';
```

---

## Step 4: Consent messages in the AdMob console (done by the user)

An agent cannot do this. **Tell the user to do it.** In AdMob, open **Privacy & messaging**, then create and **publish** for this app:

1. **European regulations** (GDPR) message. Add AppLovin to the ad partners list if the app uses AppLovin.
2. **US state regulations** message.
3. Optional: **IDFA explainer** message. UMP shows it just before Apple's ATT dialog.

Without a published message, the consent update can fail with a "no form(s) configured" error. When consent has never been obtained, the package then requests no ads and `initialize` returns `consentDenied`.

The package runs this order automatically:

1. UMP refreshes the consent information.
2. UMP shows its form if one is required (EEA, UK, regulated US states, or the IDFA explainer).
3. iOS shows the ATT dialog, if its status is still undetermined.
4. The ad SDKs start only if UMP reports that ads may be requested.

AppLovin reads the consent string that UMP stores, so no extra code is needed. Do **not** enable AppLovin's own "Terms and Privacy Policy Flow".

---

## Step 5: The remote config file

Host a JSON file at an `https` URL. Full schema:

```json
{
  "ads": {
    "admob": {
      "openAdsIds": "ca-app-pub-XXXX/1111",
      "bannerIds": ["ca-app-pub-XXXX/2222"],
      "interIds": ["ca-app-pub-XXXX/3333"],
      "nativeIds": ["ca-app-pub-XXXX/4444"],
      "rewardIds": ["ca-app-pub-XXXX/5555"]
    },
    "applovin": {
      "sdk_key": "",
      "bannerId": "",
      "openAdsIds": "",
      "interId": "",
      "nativeId": "",
      "rewardId": ""
    },
    "settings": {
      "openads": "admob",
      "banners": "admob",
      "inters": "admob",
      "nativees": "admob",
      "rewards": "admob"
    }
  }
}
```

| `settings` key | Format | ID key (`admob` / `applovin`) |
|---|---|---|
| `openads` | App open | `openAdsIds` / `openAdsIds` |
| `banners` | Banner | `bannerIds` / `bannerId` |
| `inters` | Interstitial | `interIds` / `interId` |
| `nativees` (or `natives`) | Native | `nativeIds` / `nativeId` |
| `rewards` | Rewarded | `rewardIds` / `rewardId` |

Parsing rules:

- A `settings` value is `"admob"` or `"applovin"` (case does not matter). **Anything else, such as `"none"`, an empty string or a missing key, disables that format.** This works as a remote kill switch.
- Every ID field accepts a string or an array. Singular and plural key names both work.
- An array is a **waterfall**: IDs are tried in order until one loads. AppLovin native uses only the first ID, so prefer one MAX ad unit per format and configure mediation in the MAX dashboard.
- A format is also disabled when the chosen network has no ID for it. AppLovin formats are disabled when `sdk_key` is empty. The package **never silently switches networks**.
- The document must contain `ads.settings`, otherwise it is rejected as invalid.

Loading order: **remote → last good copy cached on the device → `fallbackConfigJson` → no ads**. A config is read once per app launch, so remote changes apply on the next launch. Hosts may cache files too (GitHub raw: about 5 minutes).

The config is public. Never put secrets other than the client-side ad IDs and SDK key in it.

---

## Step 6: Integrate with the existing splash screen

Create one file in the app that holds the settings, so the URL is easy to change.

`lib/ads/ads_setup.dart`:

```dart
import 'package:ads_integration/ads_integration.dart';
import 'package:flutter/foundation.dart';

/// Change the remote config URL here, or override it at build time with
/// --dart-define=ADS_CONFIG_URL=https://...
const adsConfigUrl = String.fromEnvironment(
  'ADS_CONFIG_URL',
  defaultValue: 'https://REPLACE-WITH-THE-USERS-CONFIG-URL.json',
);

const adsOptions = AdsOptions(
  configUrl: adsConfigUrl,
  useTestAds: kDebugMode,
);
```

Then change the app's **existing** splash screen. Keep its UI. Only add the logic below, and move any existing startup work into the same method.

```dart
@override
void initState() {
  super.initState();
  // Consent dialogs need a rendered first frame.
  WidgetsBinding.instance.addPostFrameCallback((_) => _start());
}

Future<void> _start() async {
  await Future.wait<Object?>([
    AdsManager.instance.initialize(
      adsOptions,
      adsRemoved: false, // Pass the saved "remove ads" purchase state.
    ),
    // existingStartupWork(),  <- keep the app's other startup tasks here
  ]);

  // Returns after the ad is closed, or immediately if there is no ad.
  // Delete this line if the user does not want an ad at launch.
  await AdsManager.instance.showAppOpenAd();

  if (!mounted) return;
  // Use the app's own router (go_router: context.go('/home')).
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => const HomeScreen()),
  );
}
```

Requirements:

- Call `initialize` **after** `runApp`, from the splash widget. Do not `await` it in `main()`: the splash would not be visible and the consent dialogs could not appear.
- If the splash has a timer or animation that navigates on its own, remove that navigation. If the animation must finish, add it to the `Future.wait` list.
- If the app uses `flutter_native_splash` with `preserve()`, call `FlutterNativeSplash.remove()` **before** `initialize`, and keep a Flutter splash screen visible.
- If a router redirect or auth listener can leave the splash early, make it wait until `_start` has finished.
- Navigate whatever the result is. `initialize` never throws.

### How the 30 second timeout works

`initialize` completes as soon as every preload has **finished** (loaded or failed). It does not wait for retries. It waits at most `splashTimeout` (30 seconds).

By default, **time during which a consent form or the ATT dialog waits for the user is not counted**. Otherwise the app could open the home screen underneath a dialog the user is still reading. So the splash can stay longer than 30 seconds of real time while a dialog is open. For a strict wall-clock limit, set `pauseSplashTimeoutDuringConsent: false`.

After a timeout, loading continues in the background and banners and native ads appear when ready. If the timeout struck before consent was collected (very slow network), a consent dialog can appear on the next screen.

| `result.status` | Meaning |
|---|---|
| `completed` | All preloads finished. `result.readySlots` lists what loaded. |
| `timedOut` | 30 seconds passed. Loading continues. |
| `noConfig` | No remote, cached or fallback config. Retried when the app resumes. |
| `noAdsConfigured` | The config disables every format. No consent dialog is shown. |
| `consentDenied` | UMP does not allow ad requests. Retried on resume if it was caused by an error. |
| `adsRemoved` | `adsRemoved: true`. Nothing was requested and no dialog was shown. |
| `failed` | Unexpected error. Retried when the app resumes. |

---

## Step 7: Show ads

### Banner

```dart
Scaffold(
  body: content,
  bottomNavigationBar: const SafeArea(child: AdsBanner()),
)
```

`AdsBanner` is adaptive. It takes **no space** until an ad is available and reloads when its width changes (rotation, iPad Split View). To reserve space while loading, pass `placeholder: const SizedBox(height: 60)`. If the screen already has a `bottomNavigationBar`, put both in a `Column(mainAxisSize: MainAxisSize.min, ...)`.

### Native

```dart
const AdsNative()                                  // AdsOptions.nativeLayout (medium)
const AdsNative(layout: AdsNativeLayout.small)     // compact row
```

- It needs a bounded width. It works inside a `ListView`.
- Only the layout set in `AdsOptions.nativeLayout` is preloaded.
- **Use `medium` (the default) unless space really requires `small`.** On the iOS simulator, AdMob's native ad validator reported no issues for `medium`. It flagged one issue for `small`, which also happens with the plugin's template used without this package; the likely reason is that its image is below AdMob's 120 x 120 media minimum. For a compact AdMob layout that passes validation, register a custom `NativeAdFactory` in native code and set `nativeFactoryId`.
- Do not set `height` on the `medium` layout, and do not put it in a shorter parent. On iOS the package computes the height from the width (`width * 9/16 + 210`) and limits the width to 500, centered, on iPad. A smaller height clips the button, which breaks AdMob's native ad policy.
- On iOS the `small` AdMob card is limited to 400 wide, because a wider one pushes its image outside the ad view. It is 120 high by default; keep it at 110 or more.
- Colors come from `AdsOptions.nativeStyle`. For dark apps, pass dark colors.
- **AppLovin native ads cannot be preloaded** (the MAX plugin has no API for it). They load when the widget appears.
- In long lists, show one native ad every several items, not one per item. Each widget loads its own ad.

### Interstitial

```dart
await AdsManager.instance.showInterstitialAd();
if (!context.mounted) return;
Navigator.of(context).push(nextRoute);
```

Always continue afterwards, whatever the result. The call returns immediately when no ad is ready. Show interstitials only at natural breaks, never on app exit or in response to unrelated taps. Limit the frequency with `minInterstitialInterval`.

### Rewarded

```dart
final result = await AdsManager.instance.showRewardedAd(
  // Optional: wait for a load if no ad is ready. Show a spinner meanwhile.
  waitForLoad: const Duration(seconds: 10),
  onReward: (reward) => wallet.addCoins(50),
);
if (result.status == AdShowStatus.notReady) {
  showMessage('No ad is available right now. Try again later.');
}
```

**Grant the reward only in `onReward`** (or when `result.earnedReward` is true). `AdShowStatus.shown` does not mean the user earned it. Grant it in one of the two places, not both.

To enable or disable a button, listen to the manager:

```dart
ListenableBuilder(
  listenable: AdsManager.instance,
  builder: (context, _) => FilledButton(
    onPressed: AdsManager.instance.isRewardedAdReady ? _watchAd : null,
    child: const Text('Watch an ad'),
  ),
)
```

A button that is disabled until an ad is ready can stay disabled: once all retries have failed, a new load starts only on app resume or on a `show` call. Prefer an always-enabled button that uses `waitForLoad`.

### App open

At launch, use the splash code from step 6. On later returns to the foreground the package shows app open ads automatically. It skips the ad after a short absence, after an ad click, and while another full-screen ad is up.

Suppress it around flows that leave the app and come back, such as purchases, sign-in, the camera, file pickers and share sheets:

```dart
AdsManager.instance.suppressAppOpenAdOnResume = true;
try {
  await purchase();
} finally {
  // The app may still be resuming when the call returns.
  Future.delayed(const Duration(seconds: 1), () {
    AdsManager.instance.suppressAppOpenAdOnResume = false;
  });
}
```

Set `showAppOpenAdOnResume: false` to turn the behavior off.

### Results of `show*Ad`

| `AdShowStatus` | Meaning |
|---|---|
| `shown` | The ad was shown and closed. |
| `notReady` | Nothing loaded. A new load has started. |
| `disabled` | Disabled by config, ads removed, no consent, or not initialized. |
| `busy` | Another full-screen ad is on screen. |
| `frequencyCapped` | Blocked by `minInterstitialInterval`. |
| `failed` | The SDK could not present the ad. |

---

## Step 8: Privacy settings and "remove ads"

### Privacy settings entry (required by Google when applicable)

In the app's settings screen, show this entry only when required:

```dart
final required = await AdsManager.instance.isPrivacyOptionsRequired();

// In the tile's onTap:
final error = await AdsManager.instance.showPrivacyOptionsForm();
```

The package reloads ads after the user changes their choice.

### Remove ads

```dart
// At launch:
AdsManager.instance.initialize(adsOptions, adsRemoved: isPremium);

// After a purchase, restore or refund:
await AdsManager.instance.setAdsRemoved(true); // or false
```

Banners and native ads collapse immediately. The package does **not** save this state: the app stores it and passes it on each launch.

---

## `AdsOptions` reference

| Option | Default | Description |
|---|---|---|
| `configUrl` | required | Remote JSON URL. **Change this to point at another file.** |
| `fallbackConfigJson` | `null` | Config used on a first launch without network. |
| `configRequestTimeout` | 8 s | Timeout per config request. |
| `configRequestAttempts` | 2 | Config request attempts. |
| `splashTimeout` | 30 s | Longest wait in `initialize`. |
| `pauseSplashTimeoutDuringConsent` | `true` | Do not count time spent on consent dialogs. |
| `preload` | all five | Formats fetched during `initialize`. Remove formats the app never shows. Full-screen formats left out load on the first `show` call (use `waitForLoad`). |
| `adLoadTimeout` | 20 s | Timeout per ad load attempt. |
| `maxLoadRetries` | 5 | Background retries for full-screen ads. |
| `retryBaseDelay` | 4 s | First retry delay. Doubles each time, up to 2 minutes. |
| `showAppOpenAdOnResume` | `true` | App open ad on return to the foreground. |
| `minBackgroundDurationForAppOpenAd` | 3 s | Minimum absence before that ad. |
| `minInterstitialInterval` | zero | Minimum time between interstitials. |
| `requestTrackingAuthorization` | `true` | Show the iOS ATT dialog. |
| `tagForUnderAgeOfConsent` | `null` | Passed to UMP. |
| `consentDebugGeography` | `null` | Simulate a region. Ignored in release builds. |
| `testDeviceIds` | `[]` | AdMob and UMP test devices. |
| `useTestAds` | `false` | Use Google's demo ad units. **AdMob only.** |
| `appLovinTestDeviceAdvertisingIds` | `[]` | IDFAs that get AppLovin test ads. |
| `appLovinHasUserConsent` | `null` | Only for consent collected outside UMP. |
| `appLovinDoNotSell` | `null` | US "do not sell or share" flag for AppLovin. |
| `nativeLayout` | `medium` | Preloaded and default native layout. |
| `nativeStyle` | light | Native ad colors and corner radius. |
| `nativeFactoryId` | `null` | AdMob only: custom native factory registered in native code. |
| `onEvent` | `null` | All ad events, including revenue. |
| `enableLogging` | debug builds | Prints `[ads_integration]` messages. |

The only value you must set is `configUrl`.

## Analytics and revenue

```dart
AdsOptions(
  configUrl: adsConfigUrl,
  onEvent: (event) {
    final revenue = event.revenue;
    if (event.type == AdsEventType.revenuePaid && revenue != null) {
      analytics.logAdRevenue(
        value: revenue.value,
        currency: revenue.currencyCode,
        network: event.network.name,
        format: event.slot.name,
      );
    }
  },
)
```

`analytics.logAdRevenue` is a placeholder for the app's analytics code. With `onEvent`, `AdsOptions` can no longer be `const` if the callback is a closure.

## Other `AdsManager` members

`isInitialized`, `adsRemoved`, `isShowingFullScreenAd`, `config`, `consent` (includes the ATT status), `isAppOpenAdReady`, `isInterstitialReady`, `isRewardedAdReady`, `isSlotEnabled(AdSlot)`, `resetConsent()` (testing only).

---

## Edge cases handled by the package

| Situation | Behavior |
|---|---|
| No network at first launch | Uses the cached config or fallback. Retries setup when the app resumes. |
| Server returns HTML, bad JSON or an error | Rejected. The cached copy is kept and used. |
| No fill | The next ID in the waterfall is tried, then full-screen ads retry with backoff. |
| An SDK never answers | Load timeouts and the splash timeout apply. |
| One network fails to start | The other network keeps working. |
| Old cached ad | App open ads expire after 4 hours, other full-screen ads after 1 hour. |
| Double tap on a show button | The second call returns `busy`. |
| SDK reports nothing after `show` | The call returns `failed` after 8 seconds and later ads still work. |
| App not active when ATT is requested | Waits until the app is active, then requests (and retries once). |
| `initialize` called twice | The first result is returned. Options of later calls are ignored. |
| Widget disposed while loading | The late ad is disposed. |

---

## Testing checklist

Agents: run what you can, and report which items still need the user.

- [ ] `flutter analyze` passes.
- [ ] The app builds and launches on an iPhone **and** an iPad.
- [ ] A fresh install shows consent and then the ATT dialog on the splash screen.
- [ ] The home screen appears only after `initialize` completes.
- [ ] Airplane mode on a fresh install: the app still reaches the home screen.
- [ ] Every ad format used by the app appears with test ads.
- [ ] A rewarded ad closed early grants **no** reward.
- [ ] "Remove ads" hides all ads, including after a restart.
- [ ] Changing a `settings` value to `none` disables that format after a restart.

**Seeing the dialogs again:** delete the app and reinstall it. On a simulator: `xcrun simctl uninstall booted <bundle id>`. On a device, ATT also needs **Settings → Privacy & Security → Tracking → Allow Apps to Request to Track** switched on.

**Testing GDPR outside Europe:**

```dart
AdsOptions(
  configUrl: adsConfigUrl,
  consentDebugGeography: DebugGeography.debugGeographyEea,
  testDeviceIds: ['ID-PRINTED-IN-THE-XCODE-LOG'], // physical devices
)
```

**AppLovin:** `useTestAds` does not affect it. Register your IDFA in `appLovinTestDeviceAdvertisingIds` or in the MAX dashboard.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Crash right at launch | `GADApplicationIdentifier` is missing or is an ad unit ID. |
| Build error about `IPHONEOS_DEPLOYMENT_TARGET` | Step 2.1 is incomplete. |
| `consentDenied` with a "no form(s) configured" log | Step 4: publish the consent messages in AdMob. |
| No ATT dialog | Already answered (reinstall), tracking disabled in iOS Settings, or UMP does not allow it for this user. |
| `noConfig` | Wrong URL, not `https`, or the JSON lacks `ads.settings`. |
| `disabled` result | The `settings` value, ID or `sdk_key` is missing, or `initialize` was not called. |
| AdMob error 3 (no fill) with live IDs | Normal for new ad units. Check the AdMob account and `app-ads.txt`. |
| AppLovin ads never load | Wrong SDK key, or the MAX ad unit belongs to another bundle ID. |
| Remote changes not visible | Restart the app. The host may cache the file. |

## Before release (user tasks)

- Check that `useTestAds` is false in release builds (`kDebugMode` does this).
- Complete App Store Connect **App Privacy** answers, including tracking.
- Publish `app-ads.txt` on the developer website.
- Child-directed apps: AppLovin's terms restrict use with children. Review both networks' policies before shipping.
- Mediation adapters are not included. Add them to the host app (CocoaPods and Gradle) following each vendor's documentation.

---

## Developing this package

```sh
flutter pub get
flutter analyze
flutter test
cd example && flutter run   # uses Google's test ads
```

`AdsManager.forTesting` accepts fake consent, cache, HTTP client and network adapters.

```
lib/
  ads_integration.dart     Public API
  src/ads_manager.dart     Splash pipeline, showing ads, app lifecycle
  src/config/              Parsing, fetching, caching
  src/consent/             UMP and ATT
  src/networks/            AdMob and AppLovin adapters
  src/core/                Options, results, full-screen controller, timeout
  src/widgets/             AdsBanner, AdsNative
```
