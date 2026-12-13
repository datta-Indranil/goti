import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null
      ? const UnavailableAuthRepository()
      : SupabaseAuthRepository(client);
});

/// Current sign-in state. Starts with the persisted session, so a signed-in
/// user who opens the app offline stays signed in.
final authStateProvider = StreamProvider<AuthSnapshot>(
  (ref) => ref.watch(authRepositoryProvider).changes().distinct(),
);

/// Convenience: the signed-in user's id, or null.
final currentUserIdProvider = Provider<String?>(
  (ref) => ref.watch(authStateProvider).value?.userId,
);
