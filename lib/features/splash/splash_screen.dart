import 'package:material_ui/material_ui.dart';

import '../../core/design/widgets.dart';

/// Shown for the moment it takes to open the local database.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: GotiLogo(size: 48)));
  }
}
