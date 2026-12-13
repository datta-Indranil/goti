import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/text_field.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/validation/validators.dart';
import '../application/auth_providers.dart';
import 'auth_layout.dart';

/// Shows a resend button that unlocks after [cooldown].
mixin ResendCooldown<T extends StatefulWidget> on State<T> {
  static const cooldown = Duration(seconds: 60);
  Timer? _timer;
  int secondsLeft = 0;

  void startCooldown() {
    _timer?.cancel();
    setState(() => secondsLeft = cooldown.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => secondsLeft--);
      if (secondsLeft <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({required this.email, super.key});

  final String email;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen>
    with FormSubmitter<VerifyEmailScreen>, ResendCooldown<VerifyEmailScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    startCooldown(); // a code was just sent by sign-up
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_form.currentState!.validate()) return;
    // Success signs the user in; the router then redirects to Home.
    await submit(
      () => ref
          .read(authRepositoryProvider)
          .verifySignUpCode(email: widget.email, code: _code.text),
    );
  }

  Future<void> _resend() async {
    try {
      await ref.read(authRepositoryProvider).resendSignUpCode(widget.email);
      if (!mounted) return;
      startCooldown();
      showGotiSnackBar(context, 'A new code is on its way.');
    } on AppFailure catch (f) {
      if (mounted) showGotiSnackBar(context, f.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      title: 'Check your email',
      subtitle: 'Enter the 6-digit code we sent to ${widget.email}.',
      showBack: true,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GotiTextField(
              controller: _code,
              label: 'Confirmation code',
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              validator: Validators.otpCode,
              onSubmitted: (_) => _verify(),
              autofocus: true,
            ),
            FormErrorText(error),
            PrimaryButton(label: 'Confirm', loading: busy, onPressed: _verify),
            const SizedBox(height: GotiSpace.md),
            TextButton(
              onPressed: secondsLeft > 0 ? null : _resend,
              child: Text(
                secondsLeft > 0
                    ? 'Resend code in ${secondsLeft}s'
                    : 'Resend code',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
