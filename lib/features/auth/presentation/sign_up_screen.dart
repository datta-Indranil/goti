import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/text_field.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/validation/validators.dart';
import '../application/auth_providers.dart';
import '../data/auth_repository.dart';
import 'auth_layout.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen>
    with FormSubmitter<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    if (!_form.currentState!.validate()) return;
    SignUpOutcome? outcome;
    final ok = await submit(() async {
      outcome = await ref
          .read(authRepositoryProvider)
          .signUp(
            email: _email.text,
            password: _password.text,
            displayName: _name.text,
          );
    });
    if (!ok || !mounted) return;
    // When the project doesn't require confirmation the user is signed in
    // already and the router moves on by itself.
    if (outcome == SignUpOutcome.confirmationRequired) {
      context.go(
        Uri(
          path: Routes.verify,
          queryParameters: {'email': _email.text.trim()},
        ).toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      title: 'Create your account',
      subtitle: "We'll email you a 6-digit code to confirm it's you.",
      showBack: true,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GotiTextField(
              controller: _name,
              label: 'Name',
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.name],
              validator: Validators.displayName,
              maxLength: 60,
            ),
            GotiTextField(
              controller: _email,
              label: 'Email',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: Validators.email,
            ),
            GotiTextField(
              controller: _password,
              label: 'Password',
              hint: 'At least 8 characters, letters and numbers',
              obscure: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.newPassword],
              validator: Validators.password,
              onSubmitted: (_) => _signUp(),
            ),
            const SizedBox(height: GotiSpace.sm),
            FormErrorText(error),
            PrimaryButton(
              label: 'Create account',
              loading: busy,
              onPressed: _signUp,
            ),
            const SizedBox(height: GotiSpace.lg),
            const Text(
              'New activities are shared with approved followers only. You can '
              'change this in Settings.',
              style: GotiText.label,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
