import '../../rbac/domain/user_role.dart';
import 'user.dart';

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
