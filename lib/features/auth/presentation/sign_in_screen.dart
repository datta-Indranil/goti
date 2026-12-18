import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/text_field.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/validation/validators.dart';
import '../../settings/application/settings_providers.dart';
import '../application/auth_providers.dart';
import 'auth_layout.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen>
    with FormSubmitter<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_form.currentState!.validate()) return;
    // On success the auth state changes and the router leaves this screen;
    // settingsSyncProvider switches guest mode off.
    await submit(
      () => ref
          .read(authRepositoryProvider)
          .signIn(email: _email.text, password: _password.text),
    );
  }

  // Guests may stay on the auth screens (to sign in later), so the router
  // doesn't move them on: go Home here. Without this, a first-time user who
  // tapped "Use without an account" stayed on Sign in (found by the emulator
  // smoke test).
  Future<void> _continueAsGuest() async {
    await ref.read(settingsRepositoryProvider).setGuestMode(true);
    if (mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final accountsAvailable = ref.watch(authRepositoryProvider).isAvailable;
    final isGuest = ref.watch(preferencesProvider).value?.guestMode ?? false;

    return AuthLayout(
      title: 'Sign in',
      subtitle: 'Sync your rides across your phone and computer.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!accountsAvailable) ...[
              const InlineBanner(
                tone: BannerTone.warning,
                icon: Icons.cloud_off_outlined,
                message:
                    'Accounts are not configured in this build. You can use '
                    'GOTI on this device without an account.',
              ),
              const SizedBox(height: GotiSpace.lg),
            ],
            GotiTextField(
              controller: _email,
              label: 'Email',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: Validators.email,
              enabled: accountsAvailable,
            ),
            GotiTextField(
              controller: _password,
              label: 'Password',
              obscure: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              validator: (v) => Validators.requiredText(v, field: 'Password'),
              onSubmitted: (_) => _signIn(),
              enabled: accountsAvailable,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: accountsAvailable
                    ? () => context.push(Routes.forgotPassword)
                    : null,
                child: const Text('Forgot password?'),
              ),
            ),
            const SizedBox(height: GotiSpace.sm),
            FormErrorText(error),
            PrimaryButton(
              label: 'Sign in',
              loading: busy,
              onPressed: accountsAvailable ? _signIn : null,
            ),
            const SizedBox(height: GotiSpace.md),
            SecondaryButton(
              label: 'Create an account',
              onPressed: accountsAvailable
                  ? () => context.push(Routes.signUp)
                  : null,
            ),
            const SizedBox(height: GotiSpace.xl),
            const Divider(),
            const SizedBox(height: GotiSpace.lg),
            if (isGuest)
              TextButton(
                onPressed: () => context.go(Routes.home),
                child: const Text('Back to GOTI'),
              )
            else ...[
              TextButton(
                onPressed: _continueAsGuest,
                child: const Text('Use without an account'),
              ),
              const Text(
                'Your rides are kept on this device only. You can create an '
                'account later.',
                style: GotiText.label,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
