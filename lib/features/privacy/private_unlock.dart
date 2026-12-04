import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/privacy_service.dart';

enum _Unlock { verified, cancelled, reset }

/// Runs the private-shelf unlock flow. First time: prompts to create a PIN.
/// Afterwards: tries biometrics, falling back to the PIN. A "Forgot PIN?"
/// option resets the private space. Returns true if the user is authorized to
/// enter the private shelf.
Future<bool> unlockPrivateSpace(BuildContext context) async {
  final privacy = await PrivacyService.load();
  if (!context.mounted) return false;

  // No PIN yet (first run, or just reset): set a fresh one.
  if (!privacy.hasPin) {
    final pin = await _showSetPinDialog(context);
    if (pin == null) return false;
    await privacy.setPin(pin);
    return true;
  }

  if (await privacy.canUseBiometrics()) {
    if (await privacy.authenticateBiometric()) return true;
  }
  if (!context.mounted) return false;

  final outcome = await _showEnterPinDialog(context, privacy);
  switch (outcome) {
    case _Unlock.verified:
      return true;
    case _Unlock.cancelled:
      return false;
    case _Unlock.reset:
      // PIN + private sites were wiped; set a new PIN and enter the now-empty
      // private shelf.
      if (!context.mounted) return false;
      final pin = await _showSetPinDialog(context);
      if (pin == null) return false;
      await privacy.setPin(pin);
      return true;
  }
}

final _pinFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.digitsOnly,
  LengthLimitingTextInputFormatter(6),
];

Future<String?> _showSetPinDialog(BuildContext context) {
  final pinController = TextEditingController();
  final confirmController = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      String? error;
      return StatefulBuilder(
        builder: (context, setState) {
          void submit() {
            final pin = pinController.text;
            if (pin.length < 4) {
              setState(() => error = 'Use at least 4 digits');
              return;
            }
            if (pin != confirmController.text) {
              setState(() => error = "PINs don't match");
              return;
            }
            Navigator.of(dialogContext).pop(pin);
          }

          return AlertDialog(
            title: const Text('Set a private PIN'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('This PIN unlocks your private shelf. '
                    'There is no recovery — keep it safe.'),
                const SizedBox(height: 16),
                TextField(
                  controller: pinController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: _pinFormatters,
                  decoration: const InputDecoration(
                    labelText: 'New PIN',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: _pinFormatters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    labelText: 'Confirm PIN',
                    border: const OutlineInputBorder(),
                    errorText: error,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: submit, child: const Text('Set PIN')),
            ],
          );
        },
      );
    },
  );
}

Future<_Unlock> _showEnterPinDialog(
    BuildContext context, PrivacyService privacy) async {
  final controller = TextEditingController();
  final result = await showDialog<_Unlock>(
    context: context,
    builder: (dialogContext) {
      String? error;
      return StatefulBuilder(
        builder: (context, setState) {
          void submit() {
            if (privacy.verifyPin(controller.text)) {
              Navigator.of(dialogContext).pop(_Unlock.verified);
            } else {
              setState(() => error = 'Wrong PIN');
            }
          }

          Future<void> forgot() async {
            final confirmed = await _confirmReset(dialogContext);
            if (confirmed != true) return;
            await privacy.resetPrivateSpace();
            if (dialogContext.mounted) {
              Navigator.of(dialogContext).pop(_Unlock.reset);
            }
          }

          return AlertDialog(
            title: const Text('Enter PIN'),
            content: TextField(
              controller: controller,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: _pinFormatters,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                labelText: 'PIN',
                border: const OutlineInputBorder(),
                errorText: error,
              ),
            ),
            actions: [
              TextButton(
                onPressed: forgot,
                child: const Text('Forgot PIN?'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(_Unlock.cancelled),
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: submit, child: const Text('Unlock')),
            ],
          );
        },
      );
    },
  );
  return result ?? _Unlock.cancelled;
}

/// Confirms the destructive private-space reset.
Future<bool?> _confirmReset(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Reset private space?'),
      content: const Text(
        'This permanently deletes your private PIN and every site in your '
        'private shelf. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Reset'),
        ),
      ],
    ),
  );
}
