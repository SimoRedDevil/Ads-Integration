import 'package:ads_integration/ads_integration.dart';
import 'package:flutter/material.dart';

/// Pass your own file with:
/// `flutter run --dart-define=ADS_CONFIG_URL=https://.../config.json`
const adsConfigUrl = String.fromEnvironment(
  'ADS_CONFIG_URL',
  defaultValue: 'https://example.com/replace-with-your/config.json',
);

/// Lets the example run without a hosted config. `useTestAds` replaces these
/// placeholder IDs with Google's demo ad units.
const fallbackConfig = '''
{"ads": {
  "admob": {
    "openAdsIds": "placeholder",
    "bannerIds": ["placeholder"],
    "interIds": ["placeholder"],
    "nativeIds": ["placeholder"],
    "rewardIds": ["placeholder"]
  },
  "settings": {
    "openads": "admob", "banners": "admob", "inters": "admob",
    "nativees": "admob", "rewards": "admob"
  }
}}
''';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(home: SplashScreen());
}

/// Stands in for the splash screen your app already has.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // Consent dialogs need a rendered first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    await AdsManager.instance.initialize(
      const AdsOptions(
        configUrl: adsConfigUrl,
        fallbackConfigJson: fallbackConfig,
        useTestAds: true,
      ),
    );
    await AdsManager.instance.showAppOpenAd();
    if (!mounted) return;
    await Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ads = AdsManager.instance;
  int coins = 0;
  bool privacyOptionsRequired = false;

  @override
  void initState() {
    super.initState();
    ads.isPrivacyOptionsRequired().then((required) {
      if (mounted) setState(() => privacyOptionsRequired = required);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ads example')),
      body: ListenableBuilder(
        listenable: ads,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton(
              onPressed: ads.showInterstitialAd,
              child: Text('Interstitial (ready: ${ads.isInterstitialReady})'),
            ),
            FilledButton(
              onPressed: () => ads.showRewardedAd(
                waitForLoad: const Duration(seconds: 10),
                onReward: (reward) => setState(() => coins++),
              ),
              child: Text('Rewarded (coins: $coins)'),
            ),
            FilledButton(
              onPressed: ads.showAppOpenAd,
              child: Text('App open (ready: ${ads.isAppOpenAdReady})'),
            ),
            SwitchListTile(
              title: const Text('Ads removed'),
              value: ads.adsRemoved,
              onChanged: ads.setAdsRemoved,
            ),
            if (privacyOptionsRequired)
              TextButton(
                onPressed: ads.showPrivacyOptionsForm,
                child: const Text('Privacy settings'),
              ),
            const SizedBox(height: 16),
            const AdsNative(),
          ],
        ),
      ),
      bottomNavigationBar: const SafeArea(child: AdsBanner()),
    );
  }
}
