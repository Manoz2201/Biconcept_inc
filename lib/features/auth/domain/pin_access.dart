import '../../rbac/domain/user_role.dart';
import 'user.dart';

/// Studio master key. Required to reset A / B / V PINs. Not stored in the database.
const kPinUniversalKey = '99116622@Manoz';

/// Shown when a PIN or universal key is wrong, without revealing that the code failed.
const kPinFailureMessage = 'No Internet error';

enum PinKind {
  a('A', '2201', UserRole.superAdmin, 'Staff'),
  b('B', '2701', UserRole.superAdmin, 'Staff'),
  v('V', '1997', UserRole.superAdmin, 'Staff');

  const PinKind(this.hint, this.pin, this.role, this.label);

  final String hint;
  final String pin;
  final UserRole role;
  final String label;

  bool matches(String value) => value == pin;

  User get user => User(
        id: 'pin_$name',
        accountId: 'pin_$name',
        name: label,
        email: '$name@pin.local',
        role: role,
        emailVerified: true,
      );

  static PinKind? fromHint(String hint) {
    final key = hint.trim().toUpperCase();
    for (final kind in values) {
      if (kind.hint == key) return kind;
    }
    return null;
  }

  static PinKind? fromPin(String value) {
    for (final kind in values) {
      if (kind.pin == value) return kind;
    }
    return null;
  }
}

class PinCodes {
  const PinCodes({required this.a, required this.b, required this.v});

  static const defaults = PinCodes(a: '2201', b: '2701', v: '1997');

  final String a;
  final String b;
  final String v;

  String of(PinKind kind) => switch (kind) {
        PinKind.a => a,
        PinKind.b => b,
        PinKind.v => v,
      };

  PinKind? kindFor(String value) {
    if (value == a) return PinKind.a;
    if (value == b) return PinKind.b;
    if (value == v) return PinKind.v;
    return null;
  }

  PinCodes copyWith({String? a, String? b, String? v}) {
    return PinCodes(a: a ?? this.a, b: b ?? this.b, v: v ?? this.v);
  }

  Map<String, String> get asMap => {'A': a, 'B': b, 'V': v};
}

bool pinLooksValid(String raw) => RegExp(r'^\d{4}$').hasMatch(raw.trim());

bool matchesPinUniversalKey(String raw) => raw.trim() == kPinUniversalKey;
