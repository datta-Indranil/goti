import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/text_field.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/validation/validators.dart';
import '../application/auth_providers.dart';
import 'auth_layout.dart';
import 'verify_email_screen.dart' show ResendCooldown;

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen>
    with FormSubmitter<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    final ok = await submit(
      () => ref.read(authRepositoryProvider).requestPasswordReset(_email.text),
    );
    if (ok && mounted) {
      await context.push(
        Uri(
          path: Routes.resetPassword,
          queryParameters: {'email': _email.text.trim()},
        ).toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      title: 'Reset your password',
      subtitle:
          "Enter your account email. We'll send a 6-digit code to reset it.",
      showBack: true,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GotiTextField(
              controller: _email,
              label: 'Email',
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              validator: Validators.email,
              onSubmitted: (_) => _send(),
              autofocus: true,
            ),
            FormErrorText(error),
            PrimaryButton(label: 'Send code', loading: busy, onPressed: _send),
          ],
        ),
      ),
    );
  }
}

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({required this.email, super.key});

  final String email;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen>
    with
        FormSubmitter<ResetPasswordScreen>,
        ResendCooldown<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    startCooldown();
  }

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (!_form.currentState!.validate()) return;
    final ok = await submit(
      () => ref
          .read(authRepositoryProvider)
          .resetPassword(
            email: widget.email,
            code: _code.text,
            newPassword: _password.text,
          ),
    );
    if (!ok || !mounted) return;
    showGotiSnackBar(context, 'Password updated. You are signed in.');
    context.go(Routes.home);
  }

  Future<void> _resend() async {
    try {
      await ref.read(authRepositoryProvider).requestPasswordReset(widget.email);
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
      title: 'Choose a new password',
      subtitle: 'Enter the code we sent to ${widget.email}.',
      showBack: true,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GotiTextField(
              controller: _code,
              label: 'Reset code',
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              validator: Validators.otpCode,
              textInputAction: TextInputAction.next,
              autofocus: true,
            ),
            GotiTextField(
              controller: _password,
              label: 'New password',
              obscure: true,
              autofillHints: const [AutofillHints.newPassword],
              validator: Validators.password,
              onSubmitted: (_) => _reset(),
            ),
            FormErrorText(error),
            PrimaryButton(
              label: 'Save new password',
              loading: busy,
              onPressed: _reset,
            ),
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
