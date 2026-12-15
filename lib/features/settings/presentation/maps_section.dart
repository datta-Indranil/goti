import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../explore/data/offline_maps.dart';

/// Which map and routing services this build uses, and the map cache.
class MapsSection extends ConsumerWidget {
  const MapsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final offline = ref.watch(offlineMapsProvider);
    final tiles = Uri.tryParse(config.tileStyleUrl)?.host ?? '';
    final routing = switch (config.routingProvider) {
      RoutingProviderKind.goti => 'openrouteservice, through GOTI’s server',
      RoutingProviderKind.valhalla =>
        'Valhalla at ${Uri.tryParse(config.routingBaseUrl)?.host ?? 'a custom server'}',
      RoutingProviderKind.none => 'Not set up — straight lines only',
    };
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.map_outlined),
          title: const Text('Map tiles'),
          subtitle: Text(
            tiles.isEmpty ? 'Not set' : '$tiles · © OpenStreetMap contributors',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.alt_route),
          title: const Text('Route planning'),
          subtitle: Text(routing),
        ),
        if (offline.platformSupported)
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Clear map cache'),
            subtitle: const Text(
              'Frees space used by map areas you have viewed. Maps saved for '
              'routes are kept.',
            ),
            onTap: () async {
              await offline.clearCache();
              if (context.mounted) {
                showGotiSnackBar(context, 'Map cache cleared.');
              }
            },
          ),
      ],
    );
  }
}
