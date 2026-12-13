import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../auth/application/auth_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../data/account_repository.dart';

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepository(
    ref.watch(databaseProvider),
    ref.watch(supabaseClientProvider),
  ),
);

/// "Delete account" for signed-in users; "Erase this device's rides" for
/// guests.
class AccountDeletionSection extends ConsumerWidget {
  const AccountDeletionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(currentUserIdProvider) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(signedIn ? 'Account' : 'This device'),
        const SizedBox(height: GotiSpace.sm),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(
              Icons.delete_forever_outlined,
              color: GotiColors.danger,
            ),
            title: Text(
              signedIn ? 'Delete account' : 'Erase rides on this device',
              style: const TextStyle(color: GotiColors.danger),
            ),
            subtitle: Text(
              signedIn
                  ? 'Permanently removes your account and everything in it '
                        'from GOTI’s servers'
                  : 'Removes the rides and goals saved here without an '
                        'account',
            ),
            onTap: () => signedIn
                ? _deleteAccount(context, ref)
                : _eraseGuest(context, ref),
          ),
        ),
      ],
    );
  }

  Future<void> _eraseGuest(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Erase rides on this device?'),
        content: const Text(
          'Every ride and goal saved here without an account is deleted. '
          'Export them first if you want a copy. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: GotiColors.danger),
            child: const Text('Erase'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = await ref.read(accountRepositoryProvider).eraseGuestData();
    if (context.mounted) {
      showGotiSnackBar(
        context,
        '$n ${n == 1 ? 'ride' : 'rides'} erased from this device.',
      );
    }
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final choice = await showDialog<LocalDataChoice>(
      context: context,
      builder: (context) => const _DeleteAccountDialog(),
    );
    if (choice == null || !context.mounted) return;
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;

    final repo = ref.read(accountRepositoryProvider);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AlertDialog(
        content: Row(
          children: [
            SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: GotiSpace.lg),
            Expanded(child: Text('Deleting your account…')),
          ],
        ),
      ),
    ).ignore();
    try {
      await repo.deleteServerAccount();
    } on AccountDeletionException catch (e) {
      if (context.mounted) {
        Navigator.of(context).pop();
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Account not deleted'),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      return;
    }
    // Only now, with the server's confirmation, is local data touched.
    try {
      await repo.handleLocalData(userId, choice);
      if (choice == LocalDataChoice.keep) {
        await ref.read(settingsRepositoryProvider).setGuestMode(true);
      }
    } finally {
      try {
        await ref.read(authRepositoryProvider).signOut();
      } on Object {
        // The session is gone locally; the server user no longer exists.
      }
      if (context.mounted) {
        Navigator.of(context).pop();
        showGotiSnackBar(context, 'Your account has been deleted.');
      }
    }
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  var _choice = LocalDataChoice.keep;
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _confirm.text.trim().toUpperCase() == 'DELETE';
    return AlertDialog(
      title: const Text('Delete your GOTI account?'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Your profile, rides, routes, goals, followers, likes, comments '
              'and photos are deleted from GOTI’s servers. This cannot be '
              'undone. Export your data first if you want a copy.',
            ),
            const SizedBox(height: GotiSpace.lg),
            const Text('Rides on this device', style: GotiText.title),
            RadioGroup<LocalDataChoice>(
              groupValue: _choice,
              onChanged: (v) => setState(() => _choice = v ?? _choice),
              child: const Column(
                children: [
                  RadioListTile(
                    value: LocalDataChoice.keep,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Keep them here, without an account'),
                  ),
                  RadioListTile(
                    value: LocalDataChoice.erase,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Erase them from this device too'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: GotiSpace.sm),
            TextField(
              controller: _confirm,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Type DELETE to confirm',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: ready ? () => Navigator.pop(context, _choice) : null,
          style: TextButton.styleFrom(foregroundColor: GotiColors.danger),
          child: const Text('Delete account'),
        ),
      ],
    );
  }
}
