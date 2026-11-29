import '../features/auth/domain/pin_access.dart';
import 'local_cache.dart';

class PinStore {
  Future<PinCodes> load() async {
    final prefs = await LocalCache.instance.loadPrefs();
    return PinCodes(
      a: _orDefault(prefs.pinA, PinKind.a.pin),
      b: _orDefault(prefs.pinB, PinKind.b.pin),
      v: _orDefault(prefs.pinV, PinKind.v.pin),
    );
  }

  Future<PinCodes> save(PinCodes codes, {required String universalKey}) async {
    _requireUniversalKey(universalKey);
    final next = PinCodes(
      a: codes.a.trim(),
      b: codes.b.trim(),
      v: codes.v.trim(),
    );
    _assertValid(next);
    await LocalCache.instance.updatePrefs((prefs) {
      prefs.pinA = next.a;
      prefs.pinB = next.b;
      prefs.pinV = next.v;
    });
    return next;
  }

  Future<PinCodes> setPin(PinKind kind, String pin, {required String universalKey}) async {
    final current = await load();
    return save(
      switch (kind) {
        PinKind.a => current.copyWith(a: pin),
        PinKind.b => current.copyWith(b: pin),
        PinKind.v => current.copyWith(v: pin),
      },
      universalKey: universalKey,
    );
  }

  Future<PinCodes> reset({required String universalKey, PinCodes? next}) async {
    return save(next ?? PinCodes.defaults, universalKey: universalKey);
  }

  void _requireUniversalKey(String universalKey) {
    if (!matchesPinUniversalKey(universalKey)) {
      throw const FormatException(kPinFailureMessage);
    }
  }

  String _orDefault(String raw, String fallback) {
    final pin = raw.trim();
    return pinLooksValid(pin) ? pin : fallback;
  }

  void _assertValid(PinCodes codes) {
    if (!pinLooksValid(codes.a) || !pinLooksValid(codes.b) || !pinLooksValid(codes.v)) {
      throw const FormatException('Each PIN must be 4 digits.');
    }
    if ({codes.a, codes.b, codes.v}.length != 3) {
      throw const FormatException('A, B, and V PINs must be different.');
    }
  }
}
