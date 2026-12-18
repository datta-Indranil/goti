import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/units/units.dart';
import '../../settings/application/settings_providers.dart';

/// Three short pages: identity, privacy/offline promise, unit choice.
/// No permission is requested here; location is asked for only when the user
/// first taps Start on the recorder.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  DistanceUnit? _unit;
  bool _saving = false;

  static const _pageCount = 3;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  DistanceUnit get _selectedUnit {
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    return _unit ?? defaultUnitForCountry(country);
  }

  Future<void> _next() async {
    if (_page < _pageCount - 1) {
      // With "remove animations" on, jump: an animation of zero length is
      // an error (found by the emulator smoke test, which turns them off).
      if (MediaQuery.disableAnimationsOf(context)) {
        _pages.jumpToPage(_page + 1);
      } else {
        await _pages.nextPage(
          duration: GotiMotion.normal,
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    setState(() => _saving = true);
    // The router's redirect moves on once onboarding is marked complete.
    await ref
        .read(settingsRepositoryProvider)
        .completeOnboarding(_selectedUnit);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ReadableWidth(
          child: Padding(
            padding: const EdgeInsets.all(GotiSpace.xl),
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (p) => setState(() => _page = p),
                    children: [
                      const _IntroPage(),
                      const _PrivacyPage(),
                      _UnitsPage(
                        selected: _selectedUnit,
                        onChanged: (u) => setState(() => _unit = u),
                      ),
                    ],
                  ),
                ),
                _PageDots(count: _pageCount, index: _page),
                const SizedBox(height: GotiSpace.xl),
                PrimaryButton(
                  label: _page == _pageCount - 1 ? 'Get started' : 'Next',
                  loading: _saving,
                  onPressed: _next,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vertically centred page content that scrolls when it doesn't fit.
class _PageBody extends StatelessWidget {
  const _PageBody({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

class _IntroPage extends StatelessWidget {
  const _IntroPage();

  @override
  Widget build(BuildContext context) {
    return const _PageBody(
      children: [
        GotiLogo(size: 64),
        SizedBox(height: GotiSpace.xxl),
        Text(
          'Track your movement.\nDiscover your limits.',
          style: GotiText.headline,
        ),
        SizedBox(height: GotiSpace.md),
        Text(
          'Record rides, follow your progress and plan routes. '
          'The core of GOTI is free, with no subscription required.',
          style: GotiText.bodySecondary,
        ),
      ],
    );
  }
}

class _PrivacyPage extends StatelessWidget {
  const _PrivacyPage();

  @override
  Widget build(BuildContext context) {
    return const _PageBody(
      children: [
        Text('Your rides stay on your device first', style: GotiText.headline),
        SizedBox(height: GotiSpace.xl),
        _Point(
          icon: Icons.cloud_off_outlined,
          title: 'Works offline',
          body:
              'Record and review rides with no connection. They sync when '
              "you're back online.",
        ),
        _Point(
          icon: Icons.lock_outline,
          title: 'Private by default',
          body:
              'New activities are visible to approved followers only, and the '
              'start and end of shared routes are hidden.',
        ),
        _Point(
          icon: Icons.location_on_outlined,
          title: 'Location only when you record',
          body:
              'GOTI asks for location access the first time you tap Start, '
              'never in the background without a ride in progress.',
        ),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: GotiSpace.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: GotiColors.accent),
          const SizedBox(width: GotiSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GotiText.title),
                const SizedBox(height: GotiSpace.xs),
                Text(body, style: GotiText.bodySecondary),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UnitsPage extends StatelessWidget {
  const _UnitsPage({required this.selected, required this.onChanged});

  final DistanceUnit selected;
  final ValueChanged<DistanceUnit> onChanged;

  @override
  Widget build(BuildContext context) {
    return _PageBody(
      children: [
        const Text('Choose your units', style: GotiText.headline),
        const SizedBox(height: GotiSpace.sm),
        const Text(
          'You can change this any time in Settings.',
          style: GotiText.bodySecondary,
        ),
        const SizedBox(height: GotiSpace.xl),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<DistanceUnit>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: DistanceUnit.metric,
                label: Text('Kilometres'),
              ),
              ButtonSegment(value: DistanceUnit.imperial, label: Text('Miles')),
            ],
            selected: {selected},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        ),
      ],
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${index + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: GotiMotion.fast,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 20 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index ? GotiColors.accent : GotiColors.divider,
                borderRadius: BorderRadius.circular(GotiRadius.pill),
              ),
            ),
        ],
      ),
    );
  }
}
