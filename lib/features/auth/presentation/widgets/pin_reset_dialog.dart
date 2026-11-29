import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../data/pin_store.dart';
import '../../domain/pin_access.dart';

Future<String?> showPinUniversalKeyDialog(
  BuildContext context, {
  String title = 'Universal key required',
  String message = 'Enter the universal key to change studio PINs.',
  String actionLabel = 'Continue',
}) async {
  final key = TextEditingController();
  var obscure = true;
  String? error;
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(message),
                  const SizedBox(height: 16),
                  TextField(
                    controller: key,
                    obscureText: obscure,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Universal key (required)',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => obscure = !obscure),
                        icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      ),
                    ),
                    onSubmitted: (_) {
                      if (!matchesPinUniversalKey(key.text)) {
                        setState(() => error = kPinFailureMessage);
                        return;
                      }
                      Navigator.pop(context, key.text.trim());
                    },
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (!matchesPinUniversalKey(key.text)) {
                    setState(() => error = kPinFailureMessage);
                    return;
                  }
                  Navigator.pop(context, key.text.trim());
                },
                child: Text(actionLabel),
              ),
            ],
          );
        },
      );
    },
  );
  key.dispose();
  return result;
}

Future<PinCodes?> showPinResetDialog(BuildContext context) async {
  final key = TextEditingController();
  final pinA = TextEditingController();
  final pinB = TextEditingController();
  final pinV = TextEditingController();
  var obscure = true;
  String? error;

  final result = await showDialog<PinCodes>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text('Reset studio PINs'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Universal key is required. Leave the new PIN fields empty to restore the factory codes (A 2201, B 2701, V 1997).',
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: key,
                      obscureText: obscure,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'Universal key (required)',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => obscure = !obscure),
                          icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pinA,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'New PIN A (optional)',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pinB,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'New PIN B (optional)',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pinV,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'New PIN V (optional)',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!matchesPinUniversalKey(key.text)) {
                    setState(() => error = kPinFailureMessage);
                    return;
                  }
                  try {
                    final defaults = PinCodes.defaults;
                    final next = PinCodes(
                      a: pinA.text.trim().isEmpty ? defaults.a : pinA.text.trim(),
                      b: pinB.text.trim().isEmpty ? defaults.b : pinB.text.trim(),
                      v: pinV.text.trim().isEmpty ? defaults.v : pinV.text.trim(),
                    );
                    final saved = await PinStore().reset(universalKey: key.text, next: next);
                    if (context.mounted) Navigator.pop(context, saved);
                  } catch (caught) {
                    setState(() => error = caught.toString().replaceFirst('FormatException: ', ''));
                  }
                },
                child: const Text('Reset'),
              ),
            ],
          );
        },
      );
    },
  );
  key.dispose();
  pinA.dispose();
  pinB.dispose();
  pinV.dispose();
  return result;
}
