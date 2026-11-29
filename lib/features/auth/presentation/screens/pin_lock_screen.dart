import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/pin_store.dart';
import '../../../../models/company_profile.dart';
import '../../../../theme/app_theme.dart';
import '../../../../ui/widgets/app_pull_to_sync.dart';
import '../../domain/pin_access.dart';
import '../providers/auth_providers.dart';
import '../widgets/pin_reset_dialog.dart';

class PinLockScreen extends ConsumerStatefulWidget {
  const PinLockScreen({super.key, this.random});

  final Random? random;

  @override
  ConsumerState<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends ConsumerState<PinLockScreen> {
  static const _length = 4;

  late Random _random;
  late PinKind _hint;
  late List<int> _keys;
  final _digits = <String>[];
  var _wrong = false;
  var _codes = PinCodes.defaults;

  bool get _inTest => !kIsWeb && Platform.environment['FLUTTER_TEST'] == 'true';

  @override
  void initState() {
    super.initState();
    _random = widget.random ?? Random();
    _deal();
    if (!_inTest) unawaited(_loadPins());
  }

  Future<void> _loadPins() async {
    final codes = await PinStore().load();
    if (!mounted) return;
    setState(() => _codes = codes);
  }

  void _deal({bool newHint = true}) {
    final keys = List<int>.generate(10, (index) => index)..shuffle(_random);
    _keys = keys;
    if (newHint) {
      _hint = PinKind.values[_random.nextInt(PinKind.values.length)];
    }
    _digits.clear();
    _wrong = false;
  }

  void _tap(int digit) {
    if (_digits.length >= _length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _wrong = false;
      _digits.add('$digit');
    });
    if (_digits.length == _length) {
      _submit();
    }
  }

  void _backspace() {
    if (_digits.isEmpty) return;
    setState(() {
      _wrong = false;
      _digits.removeLast();
    });
  }

  Future<void> _forgotPin() async {
    final codes = await showPinResetDialog(context);
    if (codes == null || !mounted) return;
    setState(() {
      _codes = codes;
      _deal(newHint: true);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PINs reset and saved to Appwrite.')),
    );
  }

  void _submit() {
    final entered = _digits.join();
    if (_codes.of(_hint) == entered) {
      ref.read(sessionControllerProvider.notifier).unlock(_hint.user);
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _deal(newHint: true);
      _wrong = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.backgroundBase,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return AppPullToSync(
              onSynced: _loadPins,
              child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - 32, maxWidth: 360),
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Image.asset(
                      companyLogoAsset,
                      height: 56,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'HINT',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                        letterSpacing: 2.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        _hint.hint,
                        key: const Key('pin-hint'),
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 36,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _length; i++)
                          Container(
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _digits.length
                                  ? (_wrong ? palette.error : palette.primaryAccent)
                                  : Colors.transparent,
                              border: Border.all(
                                color: _wrong ? palette.error : palette.border,
                                width: 1.6,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (_wrong) ...[
                      const SizedBox(height: 16),
                      Text(kPinFailureMessage, style: TextStyle(color: palette.error, fontSize: 14)),
                    ],
                    const SizedBox(height: 20),
                    _keypad(palette),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _forgotPin,
                      child: const Text('Forgot PIN'),
                    ),
                    Text(
                      'Slide down to sync PINs from Appwrite',
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _keypad(AppPalette palette) {
    return Column(
      children: [
        for (var row = 0; row < 3; row++)
          Row(
            children: [
              for (var col = 0; col < 3; col++)
                Expanded(child: _key(_keys[row * 3 + col], palette)),
            ],
          ),
        Row(
          children: [
            const Expanded(child: SizedBox()),
            Expanded(child: _key(_keys[9], palette)),
            Expanded(
              child: _padButton(
                onTap: _backspace,
                child: Icon(Icons.backspace_outlined, color: palette.textPrimary),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _key(int digit, AppPalette palette) {
    return _padButton(
      onTap: () => _tap(digit),
      child: Text(
        '$digit',
        style: TextStyle(color: palette.textPrimary, fontSize: 24, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _padButton({required VoidCallback onTap, required Widget child}) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(height: 52, child: Center(child: child)),
        ),
      ),
    );
  }
}
