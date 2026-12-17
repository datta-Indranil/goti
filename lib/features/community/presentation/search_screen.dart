import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import 'community_widgets.dart';

/// Find riders by username or name.
class CommunitySearchScreen extends ConsumerStatefulWidget {
  const CommunitySearchScreen({super.key});

  static const debounce = Duration(milliseconds: 350);

  @override
  ConsumerState<CommunitySearchScreen> createState() =>
      _CommunitySearchScreenState();
}

class _CommunitySearchScreenState extends ConsumerState<CommunitySearchScreen> {
  final _text = TextEditingController();
  Timer? _timer;
  String _query = '';

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _timer?.cancel();
    _timer = Timer(CommunitySearchScreen.debounce, () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Find riders')),
        body: const CommunityUnavailable(),
      );
    }
    final results = _query.length < 2
        ? null
        : ref.watch(searchProvider(_query));
    return Scaffold(
      appBar: AppBar(title: const Text('Find riders')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(GotiSpace.lg),
            child: ReadableWidth(
              child: TextField(
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _changed,
                onSubmitted: (v) {
                  _timer?.cancel();
                  setState(() => _query = v.trim());
                },
                decoration: const InputDecoration(
                  labelText: 'Name or @username',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
          ),
          Expanded(
            child: switch (results) {
              null => const Padding(
                padding: EdgeInsets.all(GotiSpace.lg),
                child: Text(
                  'Type at least 2 characters.',
                  style: GotiText.bodySecondary,
                ),
              ),
              AsyncData(value: final rows) when rows.isEmpty => Padding(
                padding: const EdgeInsets.all(GotiSpace.lg),
                child: Text(
                  'No riders found for “$_query”.',
                  style: GotiText.bodySecondary,
                ),
              ),
              AsyncData(value: final rows) => ListView(
                children: [
                  for (final row in rows)
                    PersonTile(
                      person: row.person,
                      trailing: FollowButton(
                        person: row.person,
                        state: row.iFollow,
                      ),
                    ),
                ],
              ),
              AsyncError(:final error) => Padding(
                padding: const EdgeInsets.all(GotiSpace.lg),
                child: Text(describeError(error)),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}
