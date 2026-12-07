import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../platform/local_image.dart';
import '../colors.dart';

/// Rounded "liquid glass" surface in Light/Dark, hard-edged flat card in
/// Brutalist. Every card in the app routes through this widget so the theme
/// switch is total.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin,
    this.onTap,
    this.radius = 22,
    this.borderColor,
    this.fillColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final double radius;
  final Color? borderColor;
  final Color? fillColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final resolvedRadius = palette.isBrutalist ? 0.0 : radius;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(resolvedRadius),
      side: BorderSide(
        color: borderColor ?? (palette.isBrutalist ? palette.ink : palette.hairline),
        width: palette.isBrutalist ? 2 : 1,
      ),
    );

    final box = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: fillColor ?? palette.card,
        borderRadius: BorderRadius.circular(resolvedRadius),
        border: Border.fromBorderSide(shape.side),
        boxShadow: palette.isBrutalist
            ? const <BoxShadow>[]
            : <BoxShadow>[
                BoxShadow(
                  color: palette.ink.withValues(alpha: 0.06),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(resolvedRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(resolvedRadius),
        onTap: onTap,
        child: box,
      ),
    );
  }
}

/// Small mono label used for section headers, brutalist captions, and stats.
class MonoLabel extends StatelessWidget {
  const MonoLabel(
    this.text, {
    super.key,
    this.color,
    this.size = 10.5,
    this.letterSpacing,
    this.weight = FontWeight.w700,
  });

  final String text;
  final Color? color;
  final double size;
  final double? letterSpacing;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: letterSpacing ?? (palette.isBrutalist ? 1.8 : 1.2),
        color: color ?? palette.inkSoft,
        fontFamily: palette.isBrutalist ? 'JetBrainsMono' : null,
        fontFamilyFallback: const <String>['Roboto', 'monospace'],
      ),
    );
  }
}

/// Pill used for statuses (Unlocked / Locked / Paused, stale, room full...).
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 9 : 12, vertical: dense ? 5 : 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: palette.isBrutalist ? 0.0 : 0.14),
        borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 40),
        border: Border.all(
          color: palette.isBrutalist ? palette.ink : color.withValues(alpha: 0.32),
          width: palette.isBrutalist ? 2 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: dense ? 12 : 14, color: color),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: palette.isBrutalist ? palette.ink : color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Section title row with an optional trailing action.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                    letterSpacing: -0.2,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subtitle!,
                      style: TextStyle(fontSize: 12, color: palette.inkSoft),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Circular completion ring used in the shelf stats card.
class CompletionRing extends StatelessWidget {
  const CompletionRing({super.key, required this.percent, this.size = 62});

  final int percent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: percent / 100),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) {
          return Stack(
            alignment: Alignment.center,
            children: <Widget>[
              CustomPaint(
                size: Size.square(size),
                painter: _RingPainter(
                  progress: value.clamp(0, 1),
                  track: palette.hairline,
                  accent: palette.accent,
                  stroke: palette.isBrutalist ? 4 : 5,
                ),
              ),
              Text(
                '${(value * 100).round()}%',
                style: TextStyle(
                  fontSize: size * 0.24,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.track,
    required this.accent,
    required this.stroke,
  });

  final double progress;
  final Color track;
  final Color accent;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - stroke);
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    final accentPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, accentPaint);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.accent != accent;
}

/// Animated gradient book cover rendered from a theme preset (no images).
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.spineColor,
    required this.accentColor,
    required this.title,
    this.imagePath,
    this.width = 54,
    this.height = 76,
  });

  final int spineColor;
  final int accentColor;
  final String title;
  final String? imagePath;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasImage = imagePath != null && imagePath!.trim().isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 9),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          gradient: hasImage
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(spineColor), Color(accentColor)],
                ),
          border: Border.all(
            color: palette.isBrutalist ? palette.ink : palette.hairline,
            width: palette.isBrutalist ? 2 : 1,
          ),
        ),
        child: hasImage
            ? localImage(imagePath!, fit: BoxFit.cover, fallback: () => _fallback(palette))
            : _fallback(palette),
      ),
    );
  }

  Widget _fallback(AppPalette palette) {
    return Padding(
      padding: EdgeInsets.all(width * 0.16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          Text(
            title.trim().isEmpty ? 'Untitled' : title.trim(),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: width * 0.17,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: Colors.white.withValues(alpha: 0.92),
            ),
          ),
        ],
      ),
    );
  }

}

/// Simple key-value stat block used across dashboards.
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.color,
  });

  final String label;
  final String value;
  final String? hint;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MonoLabel(label),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: color ?? palette.ink,
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: palette.inkSoft),
            ),
          ),
      ],
    );
  }
}

/// Full-width primary action with a busy state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
    this.expand = true,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final bool expand;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = danger
        ? FilledButton.styleFrom(
            backgroundColor: palette.negative,
            foregroundColor: Colors.white,
          )
        : null;
    final content = busy
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: palette.isBrutalist ? palette.ink : Colors.white,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 18),
                const SizedBox(width: 9),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );

    final button = FilledButton(
      onPressed: busy ? null : onPressed,
      style: style,
      child: content,
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Empty state block with a headline, hint, and optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: palette.backgroundAlt,
                shape: palette.isBrutalist ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: palette.isBrutalist ? BorderRadius.circular(0) : null,
                border: Border.all(
                  color: palette.isBrutalist ? palette.ink : palette.hairline,
                  width: palette.isBrutalist ? 2 : 1,
                ),
              ),
              child: Icon(icon, size: 30, color: palette.inkSoft),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: palette.ink),
            ),
            const SizedBox(height: 7),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.5, color: palette.inkSoft),
            ),
            if (action != null) ...<Widget>[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Formatting helpers shared across screens.
class Fmt {
  Fmt._();

  static String duration(int ms) {
    if (ms <= 0) return '0m';
    final totalSeconds = ms ~/ 1000;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    final seconds = totalSeconds % 60;
    if (minutes > 0) return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
    return '${seconds}s';
  }

  static String relative(Duration delta) {
    if (delta.inSeconds < 5) return 'just now';
    if (delta.inSeconds < 60) return '${delta.inSeconds}s ago';
    if (delta.inMinutes < 60) return '${delta.inMinutes}m ago';
    if (delta.inHours < 24) return '${delta.inHours}h ago';
    return '${delta.inDays}d ago';
  }

  static String clock(int ms) {
    if (ms <= 0) return '00:00';
    final totalSeconds = ms ~/ 1000;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}
