import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../community/domain/community_models.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/units/units.dart';
import '../../../routing/domain/route_models.dart' show GeoPoint;
import '../../auth/application/auth_providers.dart';
import '../../profile/presentation/profile_screen.dart' show ProfileAvatar;
import '../../settings/application/settings_providers.dart';

/// "Today at 06:05", "Yesterday at 18:40", "Mon 14 Dec", "14 Dec 2025".
String socialTime(DateTime t, {DateTime? now}) {
  final local = t.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final d0 = DateTime(today.year, today.month, today.day);
  final days = d0.difference(day).inDays;
  final clock = DateFormat.Hm().format(local);
  if (days == 0) return 'Today at $clock';
  if (days == 1) return 'Yesterday at $clock';
  if (days > 1 && days < 7) return DateFormat('EEE d MMM').format(local);
  if (local.year == today.year) return DateFormat('d MMM').format(local);
  return DateFormat('d MMM y').format(local);
}

/// "1 follower", "3 followers".
String plural(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// [socialTime] against the app clock (so tests and screenshots agree).
String socialTimeOf(WidgetRef ref, DateTime t) =>
    socialTime(t, now: ref.read(clockProvider)());

void showFailure(BuildContext context, AppFailure? failure) {
  if (failure == null || !context.mounted) return;
  showGotiSnackBar(context, failure.message);
}

/// A person's photo (or initials).
class PersonAvatar extends ConsumerWidget {
  const PersonAvatar({required this.person, this.size = 40, super.key});

  final Person person;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref
        .watch(communityRemoteProvider)
        ?.avatarUrl(person.avatarPath);
    return ProfileAvatar(initials: person.initials, imageUrl: url, size: size);
  }
}

/// Avatar, name and a secondary line; opens the person's profile.
class PersonTile extends StatelessWidget {
  const PersonTile({
    required this.person,
    this.subtitle,
    this.trailing,
    this.contentPadding,
    super.key,
  });

  final Person person;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final sub =
        subtitle ??
        [
          if (person.username != null) '@${person.username}',
          if (person.city != null) person.city!,
        ].join(' · ');
    return ListTile(
      contentPadding: contentPadding,
      leading: PersonAvatar(person: person),
      title: Text(person.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: sub.isEmpty
          ? null
          : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      onTap: () => context.push(Routes.athlete(person.id)),
    );
  }
}

/// Follow / Requested / Following, with a confirmation before undoing.
class FollowButton extends ConsumerStatefulWidget {
  const FollowButton({
    required this.person,
    required this.state,
    this.onChanged,
    super.key,
  });

  final Person person;
  final FollowState state;
  final VoidCallback? onChanged;

  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  bool _busy = false;

  Future<void> _press() async {
    final actions = ref.read(peopleActionsProvider);
    AppFailure? failure;
    if (widget.state == FollowState.none) {
      setState(() => _busy = true);
      failure = await actions.follow(widget.person.id);
    } else {
      final pending = widget.state == FollowState.pending;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            pending
                ? 'Withdraw your request?'
                : 'Unfollow ${widget.person.label}?',
          ),
          content: Text(
            pending
                ? 'They will no longer see a request from you.'
                : 'Their followers-only rides will leave your feed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(pending ? 'Withdraw' : 'Unfollow'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      setState(() => _busy = true);
      failure = await actions.unfollow(widget.person.id);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showFailure(context, failure);
    if (failure == null) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final label = switch (widget.state) {
      FollowState.none => 'Follow',
      FollowState.pending => 'Requested',
      FollowState.accepted => 'Following',
    };
    final child = _busy
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label);
    return Semantics(
      container: true,
      button: true,
      label: '$label ${widget.person.label}',
      excludeSemantics: true,
      child: widget.state == FollowState.none
          ? FilledButton(onPressed: _busy ? null : _press, child: child)
          : OutlinedButton(onPressed: _busy ? null : _press, child: child),
    );
  }
}

/// Draws a privacy-trimmed line, fitted into the box. Only ever given the
/// server's shared line, never recorded points.
class RouteSketch extends StatelessWidget {
  const RouteSketch({required this.line, this.height = 140, super.key});

  final SharedLine line;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Route sketch',
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: GotiColors.bgRaised,
          borderRadius: BorderRadius.circular(GotiRadius.md),
        ),
        child: CustomPaint(
          painter: RouteSketchPainter(line),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class RouteSketchPainter extends CustomPainter {
  RouteSketchPainter(this.line);

  final SharedLine line;

  /// Projects onto a flat plane (longitude scaled by cos(latitude)) and fits
  /// the result inside [size] with a margin, keeping the aspect ratio.
  static List<List<Offset>> project(SharedLine line, Size size) {
    final pts = line.points.toList();
    if (pts.isEmpty || size.isEmpty) return const [];
    final midLat = pts.map((p) => p.lat).reduce((a, b) => a + b) / pts.length;
    final k = math.cos(midLat * math.pi / 180).abs().clamp(0.01, 1.0);
    Offset flat(GeoPoint p) => Offset(p.lon * k, -p.lat);
    final flats = pts.map(flat).toList();
    var minX = flats.first.dx, maxX = minX, minY = flats.first.dy, maxY = minY;
    for (final f in flats) {
      minX = math.min(minX, f.dx);
      maxX = math.max(maxX, f.dx);
      minY = math.min(minY, f.dy);
      maxY = math.max(maxY, f.dy);
    }
    const margin = 12.0;
    final w = math.max(maxX - minX, 1e-9);
    final h = math.max(maxY - minY, 1e-9);
    final scale = math.min(
      (size.width - 2 * margin) / w,
      (size.height - 2 * margin) / h,
    );
    final dx = (size.width - w * scale) / 2;
    final dy = (size.height - h * scale) / 2;
    return [
      for (final part in line.parts)
        [
          for (final p in part)
            Offset(
              dx + (flat(p).dx - minX) * scale,
              dy + (flat(p).dy - minY) * scale,
            ),
        ],
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = GotiColors.accent
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final part in project(line, size)) {
      if (part.length < 2) continue;
      final path = Path()..moveTo(part.first.dx, part.first.dy);
      for (final o in part.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(RouteSketchPainter old) => old.line != line;
}

IconData visibilityIcon(String v) => switch (v) {
  'public' => Icons.public,
  'private' => Icons.lock_outline,
  _ => Icons.group_outlined,
};

String visibilityLabel(String v) => switch (v) {
  'public' => 'Everyone',
  'private' => 'Only you',
  _ => 'Followers',
};

/// Like button with the count; optimistic, put back if the server refuses.
class LikeButton extends ConsumerWidget {
  const LikeButton({required this.card, super.key});

  final ActivityCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(likesProvider);
    final me = ref.watch(currentUserIdProvider);
    final like = ref.read(likesProvider.notifier).effective(card);
    final mine = card.author.id == me;
    return Semantics(
      container: true,
      button: !mine,
      label: mine
          ? '${like.count} likes'
          : '${like.liked ? 'Unlike' : 'Like'}, ${like.count} likes',
      excludeSemantics: true,
      child: TextButton.icon(
        onPressed: mine
            ? null
            : () async {
                final failure = await ref
                    .read(likesProvider.notifier)
                    .toggle(card);
                if (context.mounted) showFailure(context, failure);
              },
        icon: Icon(
          like.liked ? Icons.thumb_up : Icons.thumb_up_outlined,
          color: like.liked ? GotiColors.accent : GotiColors.textSecondary,
          size: 20,
        ),
        label: Text(
          '${like.count}',
          style: GotiText.label.copyWith(fontFeatures: tabularFigures),
        ),
      ),
    );
  }
}

/// One activity in the feed or on a profile.
class ActivityFeedCard extends ConsumerWidget {
  const ActivityFeedCard({required this.card, this.line, super.key});

  final ActivityCard card;
  final SharedLine? line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = ref.watch(unitFormatterProvider);
    final c = card;
    return GotiCard(
      onTap: () => context.push(Routes.post(c.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label:
                      '${c.author.label}, ${socialTimeOf(ref, c.startTime)}. '
                      'Open profile',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => context.push(Routes.athlete(c.author.id)),
                    borderRadius: BorderRadius.circular(GotiRadius.sm),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          PersonAvatar(person: c.author, size: 36),
                          const SizedBox(width: GotiSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  c.author.label,
                                  style: GotiText.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  socialTimeOf(ref, c.startTime),
                                  style: GotiText.label,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: 'Visible to: ${visibilityLabel(c.visibility)}',
                child: Icon(
                  visibilityIcon(c.visibility),
                  size: 18,
                  color: GotiColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: GotiSpace.md),
          Text(c.title, style: GotiText.title),
          const SizedBox(height: GotiSpace.md),
          StatRow(
            children: [
              StatTile(label: 'Distance', measure: fmt.distance(c.distanceM)),
              StatTile(
                label: 'Moving time',
                measure: Measure(
                  UnitFormatter.compactDuration(Duration(seconds: c.movingS)),
                  '',
                ),
              ),
              StatTile(
                label: 'Elevation',
                measure: fmt.elevation(c.elevationGainM),
              ),
            ],
          ),
          if (line != null) ...[
            const SizedBox(height: GotiSpace.md),
            RouteSketch(line: line!),
          ],
          if (c.photoPaths.isNotEmpty) ...[
            const SizedBox(height: GotiSpace.md),
            PhotoStrip(paths: c.photoPaths, height: 88),
          ],
          const SizedBox(height: GotiSpace.xs),
          Row(
            children: [
              LikeButton(card: c),
              TextButton.icon(
                onPressed: () => context.push(Routes.post(c.id)),
                icon: const Icon(
                  Icons.mode_comment_outlined,
                  size: 20,
                  color: GotiColors.textSecondary,
                ),
                label: Text(
                  '${c.commentCount}',
                  style: GotiText.label.copyWith(fontFeatures: tabularFigures),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Activity photos from short-lived signed links.
class PhotoStrip extends ConsumerWidget {
  const PhotoStrip({required this.paths, this.height = 120, super.key});

  final List<String> paths;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urls = ref.watch(photoUrlsProvider(paths.join('\n')));
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: paths.length,
        separatorBuilder: (_, _) => const SizedBox(width: GotiSpace.sm),
        itemBuilder: (context, i) {
          final url = urls.value?[paths[i]];
          return Semantics(
            image: true,
            label: 'Photo ${i + 1} of ${paths.length}',
            button: url != null,
            child: InkWell(
              onTap: url == null
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      builder: (_) => _PhotoViewer(url: url),
                    ),
              borderRadius: BorderRadius.circular(GotiRadius.sm),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(GotiRadius.sm),
                child: Container(
                  width: height * 4 / 3,
                  color: GotiColors.bgRaised,
                  child: url == null
                      ? Icon(
                          urls.hasError
                              ? Icons.broken_image_outlined
                              : Icons.image_outlined,
                          color: GotiColors.textSecondary,
                        )
                      : Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.broken_image_outlined,
                            color: GotiColors.textSecondary,
                          ),
                        ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              child: Image.network(url, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: GotiSpace.md,
            right: GotiSpace.md,
            child: SafeArea(
              child: IconButton.filledTonal(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a reason and optional details, then files the report.
Future<void> showReportSheet(
  BuildContext context,
  WidgetRef ref,
  ReportTarget target, {
  required String what,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ReportSheet(target: target, what: what),
  );
  if (sent == true && context.mounted) {
    showGotiSnackBar(context, 'Report sent. Thank you.');
  }
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.target, required this.what});

  final ReportTarget target;
  final String what;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  ReportReason? _reason;
  final _details = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final failure = await ref
        .read(peopleActionsProvider)
        .report(widget.target, reason, _details.text);
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _sending = false;
        _error = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: GotiSpace.lg,
        right: GotiSpace.lg,
        top: GotiSpace.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + GotiSpace.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Report ${widget.what}', style: GotiText.title),
            const SizedBox(height: GotiSpace.xs),
            const Text(
              'Reports go to the GOTI team for review. The person is not '
              'told who reported them.',
              style: GotiText.bodySecondary,
            ),
            const SizedBox(height: GotiSpace.md),
            RadioGroup<ReportReason>(
              groupValue: _reason,
              onChanged: (v) => setState(() => _reason = v),
              child: Column(
                children: [
                  for (final r in ReportReason.values)
                    RadioListTile<ReportReason>(
                      value: r,
                      title: Text(r.label),
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
            TextField(
              controller: _details,
              maxLength: 1000,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Details (optional)',
              ),
            ),
            if (_error != null) ...[
              Text(
                _error!,
                style: GotiText.body.copyWith(color: GotiColors.danger),
              ),
              const SizedBox(height: GotiSpace.sm),
            ],
            PrimaryButton(
              label: 'Send report',
              loading: _sending,
              onPressed: _reason == null || _sending ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown instead of Community features without an account or server.
class CommunityUnavailable extends ConsumerWidget {
  const CommunityUnavailable({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(communityConfiguredProvider);
    return Center(
      child: ReadableWidth(
        child: Padding(
          padding: const EdgeInsets.all(GotiSpace.lg),
          child: GotiCard(
            child: configured
                ? EmptyState(
                    icon: Icons.groups_outlined,
                    title: 'Sign in to ride with others',
                    message:
                        'Follow riders, see their rides, like and comment. '
                        'Recording works without an account; Community '
                        'needs one.',
                    action: PrimaryButton(
                      label: 'Sign in or create account',
                      expand: false,
                      onPressed: () => context.go(Routes.signIn),
                    ),
                  )
                : const EmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: 'No server in this build',
                    message:
                        'Community needs a GOTI server. This build was made '
                        'without one, so only on-device features work.',
                  ),
          ),
        ),
      ),
    );
  }
}

/// Whether this build has a server at all (Supabase configured).
final communityConfiguredProvider = Provider<bool>(
  (ref) => ref.watch(supabaseClientProvider) != null,
);

/// A message safe to show for an error from a community provider.
String describeError(Object error) => error is AppFailure
    ? error.message
    : 'Something went wrong. Try again in a moment.';
