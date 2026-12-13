import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';

/// Honest stand-in for destinations whose features belong to a later phase.
/// It has no buttons that pretend to work.
class PlannedFeatureScreen extends StatelessWidget {
  const PlannedFeatureScreen({
    required this.title,
    required this.phase,
    required this.icon,
    required this.summary,
    required this.capabilities,
    super.key,
  });

  final String title;
  final int phase;
  final IconData icon;
  final String summary;
  final List<String> capabilities;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(GotiSpace.lg),
        children: [
          ReadableWidth(
            child: GotiCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmptyState(
                    icon: icon,
                    title: 'Not built yet · arrives in Phase $phase',
                    message: summary,
                  ),
                  const Divider(),
                  const SizedBox(height: GotiSpace.md),
                  const SectionHeader('Planned'),
                  const SizedBox(height: GotiSpace.sm),
                  for (final c in capabilities)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('•  ', style: GotiText.bodySecondary),
                          Expanded(
                            child: Text(c, style: GotiText.bodySecondary),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
