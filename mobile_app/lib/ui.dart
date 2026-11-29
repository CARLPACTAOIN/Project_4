// Shared Linang interface parts for the field app. Visual rules live in
// docs/brand/LINANG.md: flat white planes on paper, hairlines over shadows,
// status always written out (never colour alone), 48 dp touch targets.
import 'package:flutter/material.dart';

import 'brand.dart';

const gutter = 20.0;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "2026-11-29" → "29 Nov 2026". Anything unparseable is shown as given.
String formatDate(Object? iso) {
  final value = DateTime.tryParse('${iso ?? ''}');
  if (value == null) return '${iso ?? ''}';
  return '${value.day} ${_months[value.month - 1]} ${value.year}';
}

String plural(int count, String one, [String? many]) =>
    '$count ${count == 1 ? one : many ?? '${one}s'}';

bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

enum Tone {
  neutral(LinangColors.inkMuted),
  info(LinangColors.info),
  success(LinangColors.success),
  warning(LinangColors.warning),
  danger(LinangColors.danger);

  const Tone(this.color);
  final Color color;
  Color get tint =>
      Color.alphaBlend(color.withValues(alpha: .11), Colors.white);
}

/// A tinted status label with a dot, so the state is never carried by colour alone.
class StatusLabel extends StatelessWidget {
  const StatusLabel(this.text, {super.key, this.tone = Tone.neutral});
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
    decoration: BoxDecoration(
      color: tone.tint,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: tone.color, shape: BoxShape.circle),
        ),
        Text(
          text,
          style: TextStyle(
            color: tone.color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
      ],
    ),
  );
}

/// One white plane divided by hairlines. Lists are never a stack of separate cards.
class Surface extends StatelessWidget {
  const Surface({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: LinangColors.line),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: Material(
        color: Colors.white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Divider(indent: 16),
              children[i],
            ],
          ],
        ),
      ),
    ),
  );
}

/// A record row: title, written-out status, plain meta lines, optional extra content.
class RecordRow extends StatelessWidget {
  const RecordRow({
    super.key,
    required this.title,
    this.status,
    this.meta = const [],
    this.body,
    this.onTap,
    this.trailing,
    this.leading,
  });
  final String title;
  final Widget? status;
  final List<String> meta;
  final Widget? body;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final lines = meta.where((m) => m.trim().isNotEmpty).toList();
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              ?leading,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(title, style: text.titleMedium?.copyWith(height: 1.3)),
                    for (final line in lines)
                      Text(
                        line,
                        style: text.bodyMedium?.copyWith(
                          color: LinangColors.inkMuted,
                        ),
                      ),
                    if (status != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: status!,
                      ),
                    ?body,
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (onTap != null)
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.chevron_right,
                    color: LinangColors.lineStrong,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The farm glyph: the mark's terraces on a quiet tile. The amber point appears
/// only when this farm has work saved on the phone that has not reached the server,
/// echoing the brand's "point being recorded".
class FarmGlyph extends StatelessWidget {
  const FarmGlyph({super.key, this.size = 44, this.waiting = false});
  final double size;
  final bool waiting;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(waiting),
    ),
  );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.waiting);
  final bool waiting;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(11)),
      Paint()..color = LinangColors.forest100,
    );
    final terrace = Paint()..color = LinangColors.forest;
    canvas.drawRect(const Rect.fromLTWH(11, 31, 26, 6), terrace);
    canvas.drawRect(const Rect.fromLTWH(18, 23, 19, 6), terrace);
    canvas.drawRect(const Rect.fromLTWH(25, 15, 12, 6), terrace);
    if (waiting) {
      canvas.drawRect(
        const Rect.fromLTWH(11, 15, 6, 6),
        Paint()..color = LinangColors.harvest600,
      );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.waiting != waiting;
}

/// A titled group: heading, optional count and one action at most.
class SectionHead extends StatelessWidget {
  const SectionHead(this.title, {super.key, this.note, this.action});
  final String title;
  final String? note;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(title, style: text.titleLarge),
                if (note != null)
                  Text(
                    note!,
                    style: text.bodyMedium?.copyWith(
                      color: LinangColors.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// An empty list is an invitation to act, not a mood.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: LinangColors.paper200.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LinangColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(title, style: text.titleMedium),
          Text(
            body,
            style: text.bodyMedium?.copyWith(color: LinangColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

/// An inline message tied to its context: what happened and what to do.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.tone = Tone.danger, this.icon});
  final String text;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: tone.tint,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: tone.color, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Icon(
            icon ??
                (tone == Tone.danger
                    ? Icons.error_outline
                    : Icons.info_outline),
            size: 20,
            color: tone.color,
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: tone.color, height: 1.4, fontSize: 14.5),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A form field that opens the date picker. Same frame as a text input.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label, ${formatDate(value)}. Change date',
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final selected = await showDatePicker(
          context: context,
          initialDate: DateTime.tryParse(value) ?? DateTime.now(),
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
        );
        if (selected != null) {
          onChanged(selected.toIso8601String().substring(0, 10));
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(
            Icons.calendar_today_outlined,
            color: LinangColors.forest700,
          ),
        ),
        child: Text(
          formatDate(value),
          style: const TextStyle(fontSize: 16, color: LinangColors.ink),
        ),
      ),
    ),
  );
}

/// The save bar: pinned to the bottom, inside the thumb's reach, above the
/// gesture area. Forms keep their primary action here rather than at the end
/// of a long scroll.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.child, this.note});
  final Widget child;
  final String? note;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: LinangColors.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(gutter, 12, gutter, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (note != null)
              Text(
                note!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: LinangColors.inkMuted,
                  fontSize: 13,
                ),
              ),
            child,
          ],
        ),
      ),
    ),
  );
}

/// A form section: name and short note, then its fields.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.title,
    this.note,
    required this.children,
  });
  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: text.titleLarge),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                note!,
                style: text.bodyMedium?.copyWith(color: LinangColors.inkMuted),
              ),
            ),
          const SizedBox(height: 14),
          ...[
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              children[i],
            ],
          ],
        ],
      ),
    );
  }
}

/// Large single-choice tiles: easier to hit with a thumb outdoors than a dropdown.
class ChoiceGrid<T> extends StatelessWidget {
  const ChoiceGrid({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.columns = 2,
  });
  final Map<T, (String, IconData?)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 10.0;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final entry in options.entries)
            SizedBox(
              width: width,
              child: _ChoiceTile(
                label: entry.value.$1,
                icon: entry.value.$2,
                selected: entry.key == value,
                onTap: () => onChanged(entry.key),
              ),
            ),
        ],
      );
    },
  );
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    inMutuallyExclusiveGroup: true,
    child: Material(
      color: selected ? LinangColors.forest : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? LinangColors.forest : LinangColors.lineStrong,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              spacing: 10,
              children: [
                if (icon != null)
                  Icon(
                    icon,
                    size: 22,
                    color: selected
                        ? LinangColors.harvest
                        : LinangColors.forest700,
                  ),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      height: 1.25,
                      color: selected ? Colors.white : LinangColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The forest page head used by the signed-in screens: brand bar, title, the
/// line under it, and an optional bottom (the sync strip).
class ForestHead extends StatelessWidget {
  const ForestHead({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.bottom,
    this.extra,
    this.compact = false,
  });
  final bool compact;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final Widget? bottom;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ColoredBox(
      color: LinangColors.forest,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  if (leading != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: leading,
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(left: gutter),
                      child: Row(
                        spacing: 10,
                        children: [
                          LinangMark(size: 28, reverse: true),
                          LinangWordmark(height: 22, color: Colors.white),
                        ],
                      ),
                    ),
                  const Spacer(),
                  ...actions,
                  const SizedBox(width: 4),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(gutter, 10, gutter, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style:
                          (compact ? text.headlineMedium : text.headlineLarge)
                              ?.copyWith(color: Colors.white),
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: text.bodyLarge?.copyWith(
                        color: LinangColors.forest100,
                      ),
                    ),
                  ?extra,
                ],
              ),
            ),
            ?bottom,
          ],
        ),
      ),
    );
  }
}

/// The sign-in sheet's top edge: three terrace steps rising to the right, the
/// same geometry as the mark, with the recorded point on the lowest step.
class TerraceEdge extends CustomClipper<Path> {
  const TerraceEdge({this.step = 18});
  final double step;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final r = 16.0;
    return Path()
      ..moveTo(0, step * 2 + r)
      ..quadraticBezierTo(0, step * 2, r, step * 2)
      ..lineTo(w * .42, step * 2)
      ..lineTo(w * .42, step)
      ..lineTo(w * .68, step)
      ..lineTo(w * .68, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(TerraceEdge old) => old.step != step;
}
