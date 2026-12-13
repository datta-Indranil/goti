import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/errors/app_failure.dart';

/// Shared frame for the auth screens: logo, title, subtitle, form.
class AuthLayout extends StatelessWidget {
  const AuthLayout({
    required this.title,
    required this.child,
    this.subtitle,
    this.showBack = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: showBack ? AppBar() : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(GotiSpace.xl),
          child: ReadableWidth(
            maxWidth: 440,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!showBack) ...[
                    const SizedBox(height: GotiSpace.xl),
                    const GotiLogo(size: 36, showBengali: false),
                    const SizedBox(height: GotiSpace.xxl),
                  ],
                  Text(title, style: GotiText.headline),
                  if (subtitle != null) ...[
                    const SizedBox(height: GotiSpace.sm),
                    Text(subtitle!, style: GotiText.bodySecondary),
                  ],
                  const SizedBox(height: GotiSpace.xl),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Error message shown above a form's submit button.
class FormErrorText extends StatelessWidget {
  const FormErrorText(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: GotiSpace.md),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, color: GotiColors.danger, size: 20),
            const SizedBox(width: GotiSpace.sm),
            Expanded(
              child: Text(
                text,
                style: GotiText.body.copyWith(color: GotiColors.danger),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Runs an async form action, tracking busy/error state for a [State].
mixin FormSubmitter<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<bool> submit(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      return true;
    } on Exception catch (e) {
      if (mounted) setState(() => error = failureMessage(e));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
