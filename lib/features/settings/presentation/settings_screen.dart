import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/text_field.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/domain/activity_visibility.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/units/units.dart';
import '../../../core/validation/validators.dart';
import '../../../community/application/community_providers.dart';
import '../../../core/app_info.dart';
import '../../auth/application/auth_providers.dart';
import '../../community/presentation/privacy_screens.dart' show RebuildBanner;
import '../application/settings_providers.dart';
import '../domain/user_preferences.dart';
import 'maps_section.dart';
import 'sync_screens.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _update(
    WidgetRef ref,
    UserPreferences Function(UserPreferences) change,
  ) async {
    final repo = ref.read(settingsRepositoryProvider);
    final userId = ref.read(currentUserIdProvider);
    final current = await repo.read();
    final next = change(current);
    await repo.update(next, userId: userId);
    // The server hides shared maps when trimming changes; redraw them.
    if (next.hideStartEnd != current.hideStartEnd ||
        next.startEndTrimM != current.startEndTrimM) {
      unawaited(ref.read(sharedRoutesRebuilderProvider.notifier).run());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(preferencesProvider).value;
    final auth = ref.watch(authStateProvider).value;
    final signedIn = auth?.isSignedIn ?? false;

    if (prefs == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: GotiSpace.lg),
        children: [
          ReadableWidth(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Group('Units'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: GotiSpace.lg),
                  child: SegmentedButton<DistanceUnit>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: DistanceUnit.metric,
                        label: Text('Kilometres'),
                      ),
                      ButtonSegment(
                        value: DistanceUnit.imperial,
                        label: Text('Miles'),
                      ),
                    ],
                    selected: {prefs.distanceUnit},
                    onSelectionChanged: (s) =>
                        _update(ref, (p) => p.copyWith(distanceUnit: s.first)),
                  ),
                ),
                const _Group('Privacy'),
                ListTile(
                  title: const Text('Default activity visibility'),
                  subtitle: Text(
                    '${prefs.defaultVisibility.label} · '
                    '${prefs.defaultVisibility.description}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final picked =
                        await showModalBottomSheet<ActivityVisibility>(
                          context: context,
                          builder: (context) => _VisibilitySheet(
                            selected: prefs.defaultVisibility,
                          ),
                        );
                    if (picked != null) {
                      await _update(
                        ref,
                        (p) => p.copyWith(defaultVisibility: picked),
                      );
                    }
                  },
                ),
                SwitchListTile(
                  title: const Text('Hide start and end of shared routes'),
                  subtitle: const Text(
                    'Others never see where your rides begin or finish.',
                  ),
                  value: prefs.hideStartEnd,
                  onChanged: (v) =>
                      _update(ref, (p) => p.copyWith(hideStartEnd: v)),
                ),
                if (prefs.hideStartEnd)
                  _TrimSlider(
                    meters: prefs.startEndTrimM,
                    onCommitted: (m) =>
                        _update(ref, (p) => p.copyWith(startEndTrimM: m)),
                  ),
                SwitchListTile(
                  title: const Text('Approve new followers'),
                  subtitle: const Text(
                    'When on, people must request to follow you.',
                  ),
                  value: !prefs.autoAcceptFollowers,
                  onChanged: (v) =>
                      _update(ref, (p) => p.copyWith(autoAcceptFollowers: !v)),
                ),
                if (ref.watch(communityRemoteProvider) != null) ...[
                  ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: const Text('Privacy zones'),
                    subtitle: const Text(
                      'Cut places like home out of the maps others see.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go(Routes.privacyZones),
                  ),
                  ListTile(
                    leading: const Icon(Icons.block),
                    title: const Text('Blocked people'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go(Routes.blockedPeople),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: GotiSpace.lg),
                    child: RebuildBanner(),
                  ),
                ],
                const _Group('Maps'),
                const MapsSection(),
                if (signedIn) ...[const _Group('Sync'), const SyncSection()],
                const _Group('Account'),
                if (signedIn) ...[
                  ListTile(
                    leading: const Icon(Icons.alternate_email),
                    title: Text(auth?.email ?? ''),
                    subtitle: const Text('Signed in'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.password_outlined),
                    title: const Text('Change password'),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => const _ChangePasswordDialog(),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.logout, color: GotiColors.danger),
                    title: Text(
                      'Sign out',
                      style: GotiText.body.copyWith(color: GotiColors.danger),
                    ),
                    subtitle: const Text(
                      'Rides saved on this device stay here.',
                    ),
                    onTap: () => ref.read(authRepositoryProvider).signOut(),
                  ),
                ] else
                  ListTile(
                    leading: const Icon(Icons.login),
                    title: const Text('Sign in or create an account'),
                    subtitle: const Text(
                      'Back up your rides and use GOTI on other devices.',
                    ),
                    onTap: () => context.go(Routes.signIn),
                  ),
                const _Group('About'),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('About GOTI'),
                  subtitle: Text(
                    '${AppInfo.versionLabel} · privacy policy, licences',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go(Routes.about),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Distance hidden at each end of shared routes. Updates live while dragging
/// and saves when the drag ends.
class _TrimSlider extends StatefulWidget {
  const _TrimSlider({required this.meters, required this.onCommitted});

  final int meters;
  final ValueChanged<int> onCommitted;

  @override
  State<_TrimSlider> createState() => _TrimSliderState();
}

class _TrimSliderState extends State<_TrimSlider> {
  late double _value = widget.meters.toDouble();

  @override
  void didUpdateWidget(_TrimSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.meters != widget.meters) _value = widget.meters.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final label = '${_value.round()} m';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: GotiSpace.lg),
      child: Row(
        children: [
          SizedBox(width: 64, child: Text(label, style: GotiText.body)),
          Expanded(
            child: Slider(
              value: _value.clamp(100, 1000),
              min: 100,
              max: 1000,
              divisions: 9,
              label: label,
              semanticFormatterCallback: (v) =>
                  'Hide ${v.round()} metres at each end',
              onChanged: (v) => setState(() => _value = v),
              onChangeEnd: (v) => widget.onCommitted(v.round()),
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GotiSpace.lg,
        GotiSpace.xl,
        GotiSpace.lg,
        GotiSpace.sm,
      ),
      child: SectionHeader(title),
    );
  }
}

class _VisibilitySheet extends StatelessWidget {
  const _VisibilitySheet({required this.selected});

  final ActivityVisibility selected;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RadioGroup<ActivityVisibility>(
        groupValue: selected,
        onChanged: (v) => Navigator.pop(context, v),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in ActivityVisibility.values)
              RadioListTile<ActivityVisibility>(
                value: v,
                title: Text(v.label),
                subtitle: Text(v.description),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).changePassword(_password.text);
      if (!mounted) return;
      Navigator.pop(context);
      showGotiSnackBar(context, 'Password changed.');
    } on AppFailure catch (f) {
      if (mounted) setState(() => _error = f.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change password'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GotiTextField(
              controller: _password,
              label: 'New password',
              obscure: true,
              autofillHints: const [AutofillHints.newPassword],
              validator: Validators.password,
              autofocus: true,
            ),
            if (_error != null)
              Text(
                _error!,
                style: GotiText.label.copyWith(color: GotiColors.danger),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
