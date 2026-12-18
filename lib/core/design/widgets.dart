import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../units/units.dart';
import 'theme.dart';
import 'tokens.dart';

/// Rounded surface used for every grouped block of content.
class GotiCard extends StatelessWidget {
  const GotiCard({
    required this.child,
    this.padding = const EdgeInsets.all(GotiSpace.lg),
    this.onTap,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      // Buttons inside a card stay separate for screen readers instead of
      // being merged into one node with the card.
      semanticContainer: false,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Uppercase section marker with an optional trailing action.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {this.trailing, super.key});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          Expanded(child: Text(title.toUpperCase(), style: GotiText.overline)),
          ?trailing,
        ],
      ),
    );
  }
}

/// Label above a large tabular value with a smaller unit.
class StatTile extends StatelessWidget {
  const StatTile({required this.label, required this.measure, super.key});

  final String label;
  final Measure measure;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $measure',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: GotiText.label),
          const SizedBox(height: GotiSpace.xs),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: measure.value, style: GotiText.metric),
                if (measure.unit.isNotEmpty)
                  TextSpan(
                    text: ' ${measure.unit}',
                    style: GotiText.metricUnit,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lays out [StatTile]s in equal columns, wrapping when text is scaled up.
class StatRow extends StatelessWidget {
  const StatRow({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = GotiSpace.lg;
        const minTileWidth = 110.0;
        if (!constraints.maxWidth.isFinite) {
          return Wrap(
            spacing: gap,
            runSpacing: GotiSpace.md,
            children: children,
          );
        }
        final perRow = math.max(
          1,
          math.min(
            children.length,
            (constraints.maxWidth / minTileWidth).floor(),
          ),
        );
        final width = (constraints.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: GotiSpace.md,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

/// Primary call to action (orange). Shows a spinner while [loading].
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.expand = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final button = FilledButton(
      onPressed: loading ? null : onPressed,
      child: loading
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: GotiColors.textSecondary,
              ),
            )
          : Text(label),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    required this.label,
    required this.onPressed,
    this.expand = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton(onPressed: onPressed, child: Text(label));
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Explains why a section is empty. Never shows placeholder data.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: GotiSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: GotiColors.accentMuted,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: GotiColors.accent, size: 28),
          ),
          const SizedBox(height: GotiSpace.lg),
          Text(title, style: GotiText.title, textAlign: TextAlign.center),
          const SizedBox(height: GotiSpace.sm),
          Text(
            message,
            style: GotiText.bodySecondary,
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[
            const SizedBox(height: GotiSpace.lg),
            action!,
          ],
        ],
      ),
    );
    // Given a fixed height (a whole screen), scroll when the text doesn't fit
    // (small phones, large text). Inside a list the height is unbounded and the
    // list scrolls, so no nested scroll view is added there.
    return LayoutBuilder(
      builder: (context, constraints) => constraints.hasBoundedHeight
          ? SingleChildScrollView(child: content)
          : content,
    );
  }
}

enum BannerTone { info, warning }

/// Full-width notice for offline, guest-mode and configuration states.
class InlineBanner extends StatelessWidget {
  const InlineBanner({
    required this.message,
    this.icon = Icons.info_outline,
    this.tone = BannerTone.info,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String message;
  final IconData icon;
  final BannerTone tone;

  /// Optional button at the end (shown only with [onAction]).
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final color = tone == BannerTone.warning
        ? GotiColors.warning
        : GotiColors.textSecondary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(GotiSpace.md),
      decoration: BoxDecoration(
        color: GotiColors.bgRaised,
        borderRadius: BorderRadius.circular(GotiRadius.sm),
        border: Border.all(color: GotiColors.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: GotiSpace.sm),
          Expanded(
            child: Text(
              message,
              style: GotiText.label.copyWith(
                color: GotiColors.textPrimary,
                fontSize: 13,
                height: 18 / 13,
              ),
            ),
          ),
          if (onAction != null && actionLabel != null) ...[
            const SizedBox(width: GotiSpace.sm),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                // Keeps the 48 dp tap target (quality sweep).
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: GotiSpace.sm),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Centers content and caps its width on large screens.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({
    required this.child,
    this.maxWidth = GotiBreakpoints.readableWidth,
    super.key,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Original GOTI wordmark: the name plus a forward-leaning speed bar.
class GotiLogo extends StatelessWidget {
  const GotiLogo({this.size = 40, this.showBengali = true, super.key});

  final double size;
  final bool showBengali;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'GOTI',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'GOTI',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: size,
              height: 1,
              fontWeight: FontWeight.w800,
              fontStyle: FontStyle.italic,
              letterSpacing: -size * 0.04,
              color: GotiColors.textPrimary,
            ),
          ),
          SizedBox(height: size * 0.12),
          CustomPaint(
            size: Size(size * 2.6, size * 0.16),
            painter: _SpeedBarPainter(),
          ),
          if (showBengali) ...[
            SizedBox(height: size * 0.18),
            Text(
              'গতি',
              style: TextStyle(
                fontSize: size * 0.42,
                color: GotiColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SpeedBarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final skew = h * 0.9;
    // Three parallelogram bars that shorten, suggesting motion to the right.
    final segments = [(0.0, 0.62), (0.68, 0.86), (0.9, 1.0)];
    for (final (i, (start, end)) in segments.indexed) {
      final paint = Paint()
        ..color = GotiColors.accent.withValues(alpha: 1 - i * 0.3);
      final path = Path()
        ..moveTo(size.width * start + skew, 0)
        ..lineTo(size.width * end, 0)
        ..lineTo(size.width * end - skew, h)
        ..lineTo(size.width * start, h)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Shows a short message using the nearest [ScaffoldMessenger].
void showGotiSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Asks for a short name. Returns the trimmed text, or null when cancelled
/// or left empty. The dialog owns its text controller, so it stays valid
/// while the dialog animates closed.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
  int maxLength = 120,
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => _NameDialog(
      title: title,
      action: action,
      initial: initial,
      maxLength: maxLength,
    ),
  );
  final t = name?.trim();
  return t == null || t.isEmpty ? null : t;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.action,
    required this.initial,
    required this.maxLength,
  });

  final String title;
  final String action;
  final String initial;
  final int maxLength;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        decoration: const InputDecoration(labelText: 'Name'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.pop(context, v);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, _controller.text),
          child: Text(widget.action),
        ),
      ],
    );
  }
}
