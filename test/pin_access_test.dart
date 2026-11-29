import 'dart:math';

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
}
