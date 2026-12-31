import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:revoked_app/core/models/link.dart';
import 'package:revoked_app/core/models/record.dart' as models;
import 'package:revoked_app/core/models/user.dart';
import 'package:revoked_app/core/router/app_router.dart';
import 'package:revoked_app/core/stores.dart';
import 'package:revoked_app/core/theme/app_theme.dart';
import 'package:revoked_app/core/widgets/app_switch.dart';
import 'package:revoked_app/features/shares/view/share_detail_screen.dart';
import 'package:revoked_app/features/shares/view/shares_screen.dart';
import 'package:revoked_app/features/vault/view/record_access_tile.dart';
import 'package:revoked_app/features/vault/view/record_detail_screen.dart';
import 'package:revoked_app/features/vault/view/vault_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Getting about on a phone and a tablet: the ways back each platform has,
/// and the record page's switch that pauses a link.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const phone = Size(390, 844);
  final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  Link link(String id, String label, String status) => Link.fromJson({
    'id': id,
    'slug': 's-$id',
    'label': label,
    'status': status,
    'records': ['r1'],
    'user': 'u1',
    'workspace': 'w1',
  });

  Future<GoRouter> signedIn(
    WidgetTester tester, {
    Size size = phone,
    http.Client? client,
    bool reducedMotion = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (reducedMotion) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Stores.init(
      httpClient: client ?? MockClient((_) async => http.Response('{}', 404)),
    );
    runInAction(() => Stores.auth.currentUser = null);
    final router = AppRouter.create(Stores.auth);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.build(Brightness.light),
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    runInAction(
      () => Stores.auth.currentUser = User.fromJson({
        'id': 'u1',
        'email': 'ada@example.com',
        'activeWorkspace': 'w1',
      }),
    );
    await tester.pumpAndSettle();
    return router;
  }

  void seed() => runInAction(() {
    Stores.vault.records
      ..clear()
      ..add(
        models.Record.fromJson({
          'id': 'r1',
          'key': 'salary_iban',
          'label': 'Salary account',
          'value': 'DE89370400440532013000',
          'type': 'text',
          'format': 'hidden',
          'user': 'u1',
          'workspace': 'w1',
        }),
      );
    Stores.shares.shares = ObservableList.of([
      link('a', 'Landlord', 'active'),
      link('b', 'Tax adviser', 'paused'),
      link('c', 'Old gym', 'revoked'),
    ]);
  });

  String path(GoRouter router) =>
      router.routerDelegate.currentConfiguration.uri.path;

  Future<GoRouter> onRecord(
    WidgetTester tester, {
    Size size = phone,
    http.Client? client,
    bool reducedMotion = false,
  }) async {
    final router = await signedIn(
      tester,
      size: size,
      client: client,
      reducedMotion: reducedMotion,
    );
    router.go(AppRoutes.vault);
    await tester.pumpAndSettle();
    seed();
    router.go(AppRoutes.recordDetailFor('r1'));
    await tester.pumpAndSettle();
    seed();
    await tester.pumpAndSettle();
    return router;
  }

  Finder tile(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byType(RecordAccessTile),
  );

  testWidgets('a record is pulled back to the vault from the edge', (
    tester,
  ) async {
    final router = await onRecord(tester);
    expect(find.byType(RecordDetailScreen), findsOneWidget);
    await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(path(router), AppRoutes.vault);
    expect(find.byType(RecordDetailScreen), findsNothing);
    expect(find.byType(VaultScreen), findsOneWidget);
  }, variant: iOS);

  testWidgets('a link is pulled back to the list, or springs back', (
    tester,
  ) async {
    final router = await signedIn(tester);
    router.go(AppRoutes.shared);
    await tester.pumpAndSettle();
    seed();
    router.go(AppRoutes.shareDetailFor('a'));
    await tester.pumpAndSettle();
    expect(find.byType(ShareDetailScreen), findsOneWidget);
    expect(find.byType(SharesScreen), findsNothing);

    // A short, slow pull is not meant.
    await tester.timedDragFrom(
      const Offset(4, 400),
      const Offset(90, 0),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();
    expect(path(router), AppRoutes.shareDetailFor('a'));
    expect(find.byType(SharesScreen), findsNothing);

    await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(path(router), AppRoutes.shared);
    expect(find.byType(SharesScreen), findsOneWidget);
    expect(find.byType(ShareDetailScreen), findsNothing);
  }, variant: iOS);

  testWidgets('Android\'s back leads up a level, then Home, then out', (
    tester,
  ) async {
    final router = await signedIn(tester);
    router.go(AppRoutes.shareDetailFor('a'));
    await tester.pumpAndSettle();

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await back();
    expect(path(router), AppRoutes.shared);
    await back();
    expect(path(router), AppRoutes.overview);

    router.go(AppRoutes.recordDetailFor('r1'));
    await tester.pumpAndSettle();
    await back();
    expect(path(router), AppRoutes.vault);
  }, variant: android);

  testWidgets('a page on its way out does not hold the top bar', (
    tester,
  ) async {
    final router = await onRecord(tester);
    expect(find.byTooltip('Back'), findsOneWidget);
    router.go(AppRoutes.vault);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byTooltip('Back'), findsNothing);
    await tester.pumpAndSettle();
  }, variant: iOS);

  testWidgets('with reduced motion a page is there at once', (tester) async {
    final router = await onRecord(tester, reducedMotion: true);
    router.go(AppRoutes.contacts);
    await tester.pump();
    await tester.pump();
    final fades = tester.widgetList<FadeTransition>(
      find.byType(FadeTransition),
    );
    expect(fades.where((f) => f.opacity.value < 1), isEmpty);
    await tester.pumpAndSettle();
  });

  group('the record page', () {
    for (final size in [phone, const Size(834, 1112), const Size(1360, 900)]) {
      testWidgets('${size.width.toInt()} px: closed links come bare', (
        tester,
      ) async {
        await onRecord(tester, size: size);
        expect(tester.takeException(), isNull);
        expect(find.byType(RecordAccessTile), findsNWidgets(3));
        final paused = find.descendant(
          of: tile('Tax adviser'),
          matching: find.byType(AppSwitch),
        );
        expect(tester.widget<AppSwitch>(paused).value, isFalse);
        expect(
          find.descendant(
            of: tile('Old gym'),
            matching: find.byType(AppSwitch),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: tile('Old gym'), matching: find.text('Revoke')),
          findsNothing,
        );
      });
    }

    testWidgets('its switch pauses the link and leaves the tile in place', (
      tester,
    ) async {
      final sent = <Map<String, dynamic>>[];
      await onRecord(
        tester,
        client: MockClient((request) async {
          if (request.method != 'PATCH') return http.Response('{}', 404);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sent.add(body);
          return http.Response(
            jsonEncode({
              'id': 'a',
              'slug': 's-a',
              'label': 'Landlord',
              'status': body['status'],
              'records': ['r1'],
              'user': 'u1',
              'workspace': 'w1',
            }),
            200,
          );
        }),
      );
      final toggle = find.descendant(
        of: tile('Landlord'),
        matching: find.byType(Switch),
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(tile('Landlord'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(sent, [
        {'status': 'paused'},
      ]);
      expect(
        find.descendant(of: tile('Landlord'), matching: find.text('Paused')),
        findsOneWidget,
      );
      expect(tester.getTopLeft(tile('Landlord')), before);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('its value stays hidden until it is asked for', (tester) async {
      await onRecord(tester);
      expect(find.text('DE89370400440532013000'), findsNothing);
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();
      expect(find.text('DE89370400440532013000'), findsOneWidget);
    });
  });
}
