import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:guardian/main.dart';
import 'package:guardian/services.dart';

class MemoryStore implements Store {
  final data = <String, Json>{};
  @override
  Future<void> save(String key, Json value) async {
    data[key] = value;
  }

  @override
  Future<Json> read(String key) async => data[key] ?? {};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Contact and server validation', () {
    expect(phoneNumber('+92 (300) 123-4567'), '+923001234567');
    expect(phoneNumber('1234'), isNull);
    expect(phoneNumber('1234567?body=hi'), isNull);
    expect(endpoint('https://example.org/'), 'https://example.org');
    expect(endpoint('https://example.org/path'), isNull);
    expect(endpoint('ftp://example.org'), isNull);
  });
  testWidgets('Empty SOS routes to setup, contact is saved and selectable', (
    tester,
  ) async {
    final store = MemoryStore();
    await tester.pumpWidget(Guardian(store, {}, {}));
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add contact'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Classmate');
    await tester.enterText(find.byType(TextFormField).last, '0300 1234567');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.data['profile']!['people'][0]['phone'], '03001234567');
    await tester.tap(find.text('Classmate'));
    await tester.pumpAndSettle();
    expect(store.data['profile']!['people'][0]['selected'], false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Expired local check-in survives reopening and can be stopped', (
    tester,
  ) async {
    final store = MemoryStore();
    await tester.pumpWidget(
      Guardian(store, {}, {'destination': 'Campus', 'due': now - 30}),
    );
    expect(find.text('CHECK-IN OVERDUE'), findsOneWidget);
    await tester.tap(find.text('Journey'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop journey'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(store.data['trip'], isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('SOS only lists opted-in recipients and never sends on tap', (
    tester,
  ) async {
    await tester.pumpWidget(
      Guardian(MemoryStore(), {
        'people': [
          {'name': 'A', 'phone': '0000000000', 'selected': true},
          {'name': 'B', 'phone': '0000000001', 'selected': false},
        ],
      }, {}),
    );
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Text A'), findsOneWidget);
    expect(find.text('Text B'), findsNothing);
    expect(find.text('Copy message'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Reports require a relay and reject malformed URLs', (
    tester,
  ) async {
    final store = MemoryStore();
    await tester.pumpWidget(Guardian(store, {}, {}));
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect server'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'ftp://demo.invalid');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.data, isEmpty);
    expect(find.text('Connect server'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Onboarding is completed once and dark theme persists', (
    tester,
  ) async {
    final store = MemoryStore();
    await tester.pumpWidget(Guardian(store, {}, {}, preferences: {}));
    expect(find.text('Safety starts with your circle'), findsOneWidget);
    for (int i = 0; i < 2; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(store.data['preferences']!['seen'], true);
    await tester.tap(find.byTooltip('Change theme'));
    await tester.pumpAndSettle();
    expect(store.data['preferences']!['dark'], true);
    expect(
      Theme.of(tester.element(find.text('SOS'))).brightness,
      Brightness.dark,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Cancellation prevents SMS and leaving the app cancels countdown',
    (tester) async {
      await tester.pumpWidget(
        Guardian(MemoryStore(), {
          'people': [
            {'name': 'Sam', 'phone': '0000000000', 'selected': true},
          ],
        }, {}),
      );
      for (final leave in [false, true]) {
        await tester.tap(find.text('SOS'));
        await tester.pumpAndSettle();
        expect(find.text('Cancel SOS'), findsOneWidget);
        if (leave) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        } else {
          await tester.tap(find.text('Cancel SOS'));
        }
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 6));
        expect(find.text('Text Sam'), findsNothing);
        expect(find.text('Cancel SOS'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Local profile is editable without a network', (tester) async {
    final store = MemoryStore();
    await tester.pumpWidget(Guardian(store, {}, {}));
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Demo traveller');
    await tester.tap(find.text('Save local profile'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(store.data['profile']!['localName'], 'Demo traveller');
    expect(find.text('Hi, Demo traveller'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('History omits credentials and can be cleared', (tester) async {
    final store = MemoryStore();
    await tester.pumpWidget(
      Guardian(store, {}, {
        'destination': 'Demo campus',
        'due': now - 2000,
        'token': 'past',
        'writer': 'private',
      }),
    );
    await tester.tap(find.text('Journey'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I arrived safely'));
    await tester.pumpAndSettle();
    final record = store.data['history']!['items'][0];
    expect(record['safe'], true);
    expect(record['writer'], isNull);
    expect(record['token'], isNull);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Demo campus'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('No finished journeys yet.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
