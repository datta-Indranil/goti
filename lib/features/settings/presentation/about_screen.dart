import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_info.dart';
import '../../../core/config/app_config.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_gate.dart';

/// Version, privacy policy, open-source licences and data attribution.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  static String buildMode() => kReleaseMode
      ? 'release'
      : kProfileMode
      ? 'profile'
      : 'debug';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final tiles = Uri.tryParse(config.tileStyleUrl)?.host ?? '';
    final routing = switch (config.routingProvider) {
      RoutingProviderKind.goti => 'openrouteservice, through the GOTI server',
      RoutingProviderKind.valhalla =>
        'Valhalla (${Uri.tryParse(config.routingBaseUrl)?.host ?? 'not set'})',
      RoutingProviderKind.none => 'off in this build',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('About GOTI')),
      body: ListView(
        padding: const EdgeInsets.all(GotiSpace.lg),
        children: [
          ReadableWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: GotiLogo(size: 48)),
                const SizedBox(height: GotiSpace.sm),
                const Text(
                  'Track your movement. Discover your limits.',
                  style: GotiText.bodySecondary,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: GotiSpace.lg),
                GotiCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(AppInfo.versionLabel, style: GotiText.title),
                      Text(
                        '${AppInfo.stage} · ${buildMode()} build',
                        style: GotiText.label,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GotiSpace.md),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.privacy_tip_outlined),
                        title: const Text('Privacy policy'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(Routes.privacyPolicy),
                      ),
                      ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: const Text('Open-source licences'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: AppInfo.name,
                          applicationVersion: AppInfo.versionLabel,
                          applicationLegalese:
                              'Map data © OpenStreetMap contributors (ODbL).',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GotiSpace.lg),
                const SectionHeader('Data and services'),
                const SizedBox(height: GotiSpace.sm),
                Text(
                  'Map data © OpenStreetMap contributors, available under '
                  'the Open Database License.\n'
                  'Map images: ${tiles.isEmpty ? 'not set' : tiles}.\n'
                  'Route planning: $routing.\n'
                  'Server: ${config.hasBackend ? Uri.tryParse(config.supabaseUrl)?.host ?? '' : 'none (rides stay on this device)'}.',
                  style: GotiText.bodySecondary,
                ),
                const SizedBox(height: GotiSpace.lg),
                const Text(
                  'GOTI is an independent app. Its name, logo and design are '
                  'original.',
                  style: GotiText.label,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Loads the bundled privacy policy with the operator's contact filled in.
final privacyPolicyProvider = FutureProvider<String>((ref) async {
  final text = await rootBundle.loadString('assets/legal/privacy_policy.md');
  final contact = ref.watch(appConfigProvider).privacyContact.trim();
  return text.replaceAll(
    '{{contact}}',
    contact.isEmpty
        ? 'the operator of this build (no contact was set when it was built)'
        : contact,
  );
});

class PrivacyPolicyScreen extends ConsumerWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = ref.watch(privacyPolicyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy policy')),
      body: switch (policy) {
        AsyncData(:final value) => SelectionArea(
          child: ListView(
            padding: const EdgeInsets.all(GotiSpace.lg),
            children: [ReadableWidth(child: LegalText(source: value))],
          ),
        ),
        AsyncError() => const Center(
          child: Text("The policy couldn't be loaded."),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// Renders the small Markdown subset used by GOTI's legal texts: `#` and `##`
/// headings, `-` bullets and paragraphs.
class LegalText extends StatelessWidget {
  const LegalText({required this.source, super.key});

  final String source;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (final raw in source.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      if (line.startsWith('## ')) {
        children
          ..add(const SizedBox(height: GotiSpace.lg))
          ..add(
            Semantics(
              header: true,
              child: Text(line.substring(3), style: GotiText.title),
            ),
          );
      } else if (line.startsWith('# ')) {
        children.add(
          Semantics(
            header: true,
            child: Text(line.substring(2), style: GotiText.headline),
          ),
        );
      } else if (line.startsWith('- ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: GotiSpace.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  ', style: GotiText.body),
                Expanded(child: Text(line.substring(2), style: GotiText.body)),
              ],
            ),
          ),
        );
      } else {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: GotiSpace.sm),
            child: Text(line, style: GotiText.body),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}
