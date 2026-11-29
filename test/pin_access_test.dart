import 'dart:io';
import 'dart:math';

import 'package:biconcept/data/local_cache.dart';
import 'package:biconcept/data/pin_store.dart';
import 'package:biconcept/features/auth/domain/pin_access.dart';
import 'package:biconcept/features/auth/presentation/providers/auth_providers.dart';
import 'package:biconcept/features/auth/presentation/screens/pin_lock_screen.dart';
import 'package:biconcept/features/rbac/domain/user_role.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('A B and V pins all unlock staff studio', () {
    expect(PinKind.fromPin('2201'), PinKind.a);
    expect(PinKind.fromPin('2701'), PinKind.b);
    expect(PinKind.fromPin('1997'), PinKind.v);
    expect(PinKind.a.role, UserRole.superAdmin);
    expect(PinKind.b.role, UserRole.superAdmin);
    expect(PinKind.v.role, UserRole.superAdmin);
    expect(PinKind.fromPin('0000'), isNull);
    expect(matchesPinUniversalKey('99116622@Manoz'), isTrue);
    expect(matchesPinUniversalKey('wrong'), isFalse);
  });

  test('PinStore saves custom A B V pins and reset needs the universal key', () async {
    final dir = await Directory.systemTemp.createTemp('biconcept-pins');
    addTearDown(() async {
      LocalCache.instance.overrideDirectory = null;
      LocalCache.instance.clearMemory();
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    LocalCache.instance.overrideDirectory = dir;
    LocalCache.instance.clearMemory();

    final store = PinStore();
    expect((await store.load()).a, '2201');
    await expectLater(
      store.setPin(PinKind.a, '8800', universalKey: 'nope'),
      throwsA(isA<FormatException>()),
    );
    await store.setPin(PinKind.a, '8800', universalKey: kPinUniversalKey);
    expect((await store.load()).a, '8800');
    await expectLater(
      store.reset(universalKey: 'nope'),
      throwsA(isA<FormatException>()),
    );
    final restored = await store.reset(universalKey: kPinUniversalKey);
    expect(restored.a, '2201');
    expect(restored.b, '2701');
    expect(restored.v, '1997');
  });

  testWidgets('shuffled pin screen unlocks when the hinted pin is entered', (tester) async {
    const seed = 42;
    final preview = Random(seed);
    final keys = List<int>.generate(10, (index) => index)..shuffle(preview);
    final hint = PinKind.values[preview.nextInt(PinKind.values.length)];
    expect(keys.toSet(), {0, 1, 2, 3, 4, 5, 6, 7, 8, 9});

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(home: PinLockScreen(random: Random(seed)));
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('pin-hint')), findsOneWidget);
    expect(find.text(hint.hint), findsOneWidget);

    for (final digit in hint.pin.split('')) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }

    final session = container.read(sessionControllerProvider);
    expect(session.isAuthenticated, isTrue);
    expect(session.user?.role, hint.role);
  });

  testWidgets('wrong pin shows No Internet error', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: PinLockScreen()),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('0'));
      await tester.pump();
    }
    expect(find.text(kPinFailureMessage), findsOneWidget);
    expect(find.text('Wrong PIN'), findsNothing);
  });
}
