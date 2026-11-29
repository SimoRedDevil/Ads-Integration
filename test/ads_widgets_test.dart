import 'package:ads_integration/ads_integration.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';

void main() {
  late FakeAdapter adapter;
  late AdsManager manager;

  setUp(() {
    adapter = FakeAdapter(AdNetwork.admob);
    manager = AdsManager.forTesting(
      consent: FakeConsent(),
      cache: MemoryCache(),
      httpClientFactory: () =>
          MockClient((_) async => http.Response(configJson(), 200)),
      adapterFactory: (_, _, _) => adapter,
    );
  });

  Future<void> initialize(WidgetTester tester, Set<AdSlot> preload) async {
    await tester.runAsync(
      () => manager.initialize(
        AdsOptions(
          configUrl: 'https://example.com/config.json',
          preload: preload,
          enableLogging: false,
        ),
      ),
    );
  }

  /// Lets futures created inside `runAsync` deliver their results.
  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
  }

  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('AdsBanner uses the preloaded ad and disposes it', (
    tester,
  ) async {
    await initialize(tester, {AdSlot.banner});

    await tester.pumpWidget(app(AdsBanner(manager: manager)));
    await settle(tester);

    expect(find.text('fake ad'), findsOneWidget);
    expect(adapter.inlineAds, hasLength(1), reason: 'preload was reused');

    await tester.pumpWidget(app(const SizedBox()));
    await settle(tester);
    expect(adapter.inlineAds.single.disposed, isTrue);
    manager.dispose();
  });

  testWidgets('a preload taken during initialize still counts as ready', (
    tester,
  ) async {
    adapter.loadDelay = const Duration(milliseconds: 50);
    await tester.pumpWidget(app(AdsBanner(manager: manager)));

    AdsInitResult? result;
    await tester.runAsync(() async {
      final pending = manager.initialize(
        const AdsOptions(
          configUrl: 'https://example.com/config.json',
          preload: {AdSlot.banner},
          enableLogging: false,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(); // The mounted widget takes the pending preload.
      result = await pending;
    });
    await tester.pumpAndSettle();

    expect(result!.readySlots, {AdSlot.banner});
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpAndSettle();
    manager.dispose();
  });

  testWidgets('each widget gets its own ad', (tester) async {
    await initialize(tester, {AdSlot.native});

    await tester.pumpWidget(
      app(
        Column(
          children: [
            AdsNative(manager: manager),
            AdsNative(manager: manager),
          ],
        ),
      ),
    );
    await settle(tester);

    expect(find.text('fake ad'), findsNWidgets(2));
    expect(adapter.inlineAds, hasLength(2));
    await tester.pumpWidget(app(const SizedBox()));
    manager.dispose();
  });

  testWidgets('a banner appears late and collapses when ads are removed', (
    tester,
  ) async {
    await tester.pumpWidget(app(AdsBanner(manager: manager)));
    expect(find.text('fake ad'), findsNothing);

    await initialize(tester, {});
    await settle(tester);
    expect(find.text('fake ad'), findsOneWidget);

    await manager.setAdsRemoved(true);
    await settle(tester);
    expect(find.text('fake ad'), findsNothing);
    expect(adapter.inlineAds.single.disposed, isTrue);
    manager.dispose();
  });

  testWidgets('a native ad is sized from its width, unless overridden', (
    tester,
  ) async {
    adapter.inlineMaxWidth = 500;
    await initialize(tester, {});

    await tester.pumpWidget(
      app(ListView(children: [AdsNative(manager: manager)])),
    );
    await settle(tester);
    expect(
      tester.getSize(find.byType(KeyedSubtree).last),
      const Size(500, 250),
    );

    await tester.pumpWidget(
      app(ListView(children: [AdsNative(manager: manager, height: 99)])),
    );
    await settle(tester);
    expect(tester.getSize(find.byType(KeyedSubtree).last), const Size(500, 99));
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpAndSettle();
    manager.dispose();
  });

  testWidgets('a width change loads a new banner', (tester) async {
    await initialize(tester, {});
    Widget sized(double width) => app(
      Center(
        child: SizedBox(
          width: width,
          child: AdsBanner(manager: manager),
        ),
      ),
    );

    await tester.pumpWidget(sized(320));
    await settle(tester);
    await tester.pumpWidget(sized(600));
    await settle(tester);

    expect(adapter.inlineAds, hasLength(2));
    expect(adapter.inlineAds.first.disposed, isTrue);
    await tester.pumpWidget(app(const SizedBox()));
    manager.dispose();
  });
}
