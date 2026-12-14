import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/config.dart';
import '../app/session.dart';
import '../data/providers.dart';
import '../models/models.dart';
import 'pictures.dart';

/// The SkillHive app's building blocks on top of skillhive_core's theme.

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= AppConfig.wideLayout;

String errorText(Object error) => error is ApiException ? error.displayMessage : 'Something went wrong. Please try again.';

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

void showError(BuildContext context, Object error) => showMessage(context, errorText(error));

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Keep it',
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(cancelLabel)),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: HiveColors.ember, foregroundColor: HiveColors.white) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Guests can look around; anything personal asks them to log in first. True when signed in.
bool requireAccount(BuildContext context, WidgetRef ref, String why) {
  if (ref.read(sessionProvider).signedIn) return true;
  showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Log in to continue'),
      content: Text(why),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Not now')),
        FilledButton(
          key: const ValueKey('require-login'),
          onPressed: () {
            Navigator.pop(dialog);
            ref.read(sessionProvider.notifier).showLogin();
          },
          child: const Text('Log in'),
        ),
      ],
    ),
  );
  return false;
}

// ---------------------------------------------------------------------------------------------
// Loading, errors, empty lists

class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder, this.onRetry, this.loading});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final Widget? loading;

  @override
  Widget build(BuildContext context) {
    // Keep showing the last data while it reloads in the background.
    final data = value.value;
    if (data != null) return builder(data);
    if (value.hasError) return ErrorView(error: value.error!, onRetry: onRetry);
    return loading ?? const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final offline = error is ApiException && (error as ApiException).isNetwork;
    return EmptyView(
      icon: offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      title: offline ? 'Can’t reach SkillHive' : 'That didn’t load',
      body: errorText(error),
      action: onRetry == null ? null : OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.icon, required this.title, this.body, this.action});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(body!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// A page's content, centred and no wider than [maxWidth] on big windows.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 760, this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 32), this.onRefresh});

  final List<Widget> children;
  final double maxWidth;
  final EdgeInsets padding;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: padding,
      children: [
        for (final child in children)
          Center(
            child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
          ),
      ],
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// A soft strip with an icon: notes, refunds, Sunday payouts.
class InfoStrip extends StatelessWidget {
  const InfoStrip({super.key, required this.text, this.icon = Icons.info_outline_rounded, this.color, this.background});

  final String text;
  final IconData icon;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: background ?? scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color ?? scheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.color = HiveColors.lavender, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: HiveColors.ember, borderRadius: BorderRadius.circular(6)),
      child: const Text('LIVE', style: TextStyle(color: HiveColors.white, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.5)),
    );
  }
}

/// A button that shows a spinner while its action runs and can't be tapped twice.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.style, this.icon, this.expand = false});

  final String label;
  final Future<void> Function()? onPressed;
  final ButtonStyle? style;
  final IconData? icon;
  final bool expand;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(widget.label, overflow: TextOverflow.ellipsis)),
            ],
          );
    final button = FilledButton(style: widget.style, onPressed: widget.onPressed == null || _busy ? null : _run, child: child);
    return widget.expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

// ---------------------------------------------------------------------------------------------
// Honey, ratings, avatars

/// Honey is the money: a hexagon coin in Honey colour, always next to the number.
class HoneyIcon extends StatelessWidget {
  const HoneyIcon({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => Icon(Icons.hexagon_rounded, size: size, color: HiveColors.honey, semanticLabel: 'Honey');
}

class HoneyAmount extends StatelessWidget {
  const HoneyAmount(this.amount, {super.key, this.style, this.iconSize, this.showWord = false});

  final int amount;
  final TextStyle? style;
  final double? iconSize;

  /// "120 Honey" instead of the coin alone.
  final bool showWord;

  @override
  Widget build(BuildContext context) {
    final s = style ?? Theme.of(context).textTheme.titleMedium;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HoneyIcon(size: iconSize ?? (s?.fontSize ?? 16) * 1.05),
        const SizedBox(width: 4),
        Text(showWord ? HiveFormat.honey(amount) : HiveFormat.count(amount), style: s),
      ],
    );
  }
}

class RatingText extends StatelessWidget {
  const RatingText({super.key, required this.avg, required this.count, this.style});

  final double? avg;
  final int count;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final s = style ?? Theme.of(context).textTheme.bodySmall;
    if (avg == null || count == 0) return Text('New', style: s);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 16, color: HiveColors.honey),
        const SizedBox(width: 2),
        Text('${avg!.toStringAsFixed(1)} ($count)', style: s),
      ],
    );
  }
}

/// A hexagon avatar with the photo (behind the token) once it has loaded.
class PersonAvatar extends ConsumerWidget {
  const PersonAvatar({
    super.key,
    required this.initials,
    this.avatarUrl,
    this.size = 44,
    this.online = false,
    this.bordered = false,
    this.color = HiveColors.lavender,
  });

  PersonAvatar.of(Person person, {Key? key, double size = 44, bool online = false})
    : this(key: key, initials: person.initials, avatarUrl: person.avatarUrl, size: size, online: online, bordered: person.border != null);

  PersonAvatar.tutor(TutorCard tutor, {Key? key, double size = 44})
    : this(key: key, initials: tutor.initials, avatarUrl: tutor.avatarUrl, size: size, color: HiveColors.lavender);

  final String initials;
  final String? avatarUrl;
  final double size;
  final bool online;
  final bool bordered;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = avatarUrl;
    final signedIn = ref.watch(sessionProvider.select((s) => s.signedIn));
    final bytes = url != null && signedIn ? ref.watch(imageBytesProvider(url)).value : null;
    return HexAvatar(
      initials: initials,
      color: color,
      size: size,
      borderColor: bordered ? HiveColors.honey : null,
      image: bytes == null ? null : MemoryImage(bytes),
      online: online,
    );
  }
}

/// A shop picture (border, badge) behind the token, or an icon.
class ItemPicture extends ConsumerWidget {
  const ItemPicture({super.key, required this.url, required this.fallback, this.size = 56});

  final String? url;
  final IconData fallback;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = url == null ? null : ref.watch(imageBytesProvider(url!)).value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: size,
        height: size,
        color: HiveColors.honeySoft,
        child: bytes == null ? Icon(fallback, color: HiveColors.honey, size: size * 0.5) : Image.memory(bytes, fit: BoxFit.cover),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Catalog tiles

class SessionTile extends StatelessWidget {
  const SessionTile(this.session, {super.key});

  final SessionCard session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final next = session.nextSlot;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(HiveTheme.cardRadius),
        onTap: () => context.push('/session/${session.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (session.cover != null) CoverThumb(url: session.cover!) else PersonAvatar.tutor(session.tutor, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(session.title, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(session.tutor.fullName, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.secondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        RatingText(avg: session.ratingAvg, count: session.ratingCount),
                        if (next != null) ...[
                          if (next.live) const LiveBadge(),
                          Text(next.live ? 'Live now' : next.when, style: theme.textTheme.bodySmall),
                        ] else
                          Text('No topics open yet', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ],
                ),
              ),
              // The cheapest open topic; nothing before a topic opens.
              if (session.priceHoney > 0) ...[const SizedBox(width: 8), HoneyAmount(session.priceHoney, style: theme.textTheme.titleMedium)],
            ],
          ),
        ),
      ),
    );
  }
}

class TutorTile extends StatelessWidget {
  const TutorTile(this.tutor, {super.key, this.width = 132});

  final TutorCard tutor;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(HiveTheme.cardRadius),
          onTap: () => context.push('/tutor/${tutor.id}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                PersonAvatar.tutor(tutor, size: 56),
                const SizedBox(height: 8),
                Text(tutor.fullName, style: theme.textTheme.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
                if (tutor.course != null)
                  Text(tutor.course!, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                RatingText(avg: tutor.ratingAvg, count: tutor.ratingCount),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
