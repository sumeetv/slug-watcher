import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slug_watcher/controllers/slug_watcher_controller.dart';
import 'package:slug_watcher/main.dart';
import 'package:slug_watcher/models/tracked_source.dart';
import 'package:slug_watcher/services/in_memory_source_repository.dart';
import 'package:slug_watcher/services/sync_service.dart';

import 'test_helpers/fake_auth_service.dart';

void main() {
  testWidgets('renders app shell, auth action, sync setup, and theme menu',
      (WidgetTester tester) async {
    final FakeAuthService authService = FakeAuthService();
    final SlugWatcherController controller = SlugWatcherController(
      repository: InMemorySourceRepository(),
      authService: authService,
      syncService: StubDriveSyncService(),
    );

    await tester.pumpWidget(SlugWatcherApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Slug Watcher'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.text('Add source'), findsOneWidget);
    expect(find.text('Tracked sources'), findsOneWidget);
    expect(find.text('Set up sync'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);

    MaterialApp app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);

    await tester.tap(find.byTooltip('Theme options'));
    await tester.pumpAndSettle();

    expect(find.text('System default'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);

    await tester.tap(find.byTooltip('Theme options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.light);

    await tester.tap(find.byTooltip('Theme options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('System default'));
    await tester.pumpAndSettle();

    app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Signed in as Reader'), findsWidgets);
    expect(authService.signInCallCount, 1);

    await tester.tap(find.text('Set up sync'));
    await tester.pumpAndSettle();

    expect(find.text('Multi-device sync'), findsOneWidget);
    expect(find.text('GitHub Gist'), findsOneWidget);
    expect(find.text('Google Drive'), findsOneWidget);
    expect(find.text('Copy backup JSON'), findsOneWidget);
    expect(find.text('Import backup JSON'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('renders responsive iPad layout with multiple source cards',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final SlugWatcherController controller = SlugWatcherController(
      repository: InMemorySourceRepository(
        initialSources: <TrackedSource>[
          TrackedSource(
            id: '1',
            name: 'First Story',
            url: 'https://example.com/1',
            currentChapter: '10',
            lastReadDate: DateTime(2026, 12, 20),
          ),
          TrackedSource(
            id: '2',
            name: 'Second Story',
            url: 'https://example.com/2',
            currentChapter: '20',
            lastReadDate: DateTime(2026, 12, 19),
          ),
          TrackedSource(
            id: '3',
            name: 'Third Story',
            url: 'https://example.com/3',
            currentChapter: '30',
            lastReadDate: DateTime(2026, 12, 18),
          ),
        ],
      ),
      authService: FakeAuthService(),
      syncService: StubDriveSyncService(),
    );

    await tester.pumpWidget(SlugWatcherApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('First Story'), findsOneWidget);
    expect(find.text('Second Story'), findsOneWidget);
    expect(find.text('Third Story'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
