import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';

const allergyAdvice =
    'Si tienes alguna alergia o intolerancia, consulta al personal antes de '
    'pedir.';

/// Keeps content readable on tablets and desktops.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppSizes.maxContentWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

/// Heading of a screen or section, exposed as such to screen readers.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.style}) : _isPage = false;

  /// The main heading, one per screen.
  const Heading.page(this.text, {super.key}) : style = null, _isPage = true;

  final bool _isPage;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    headingLevel: _isPage ? 1 : 2,
    child: Text(
      text,
      style:
          style ??
          (_isPage
              ? Theme.of(context).textTheme.headlineMedium
              : Theme.of(context).textTheme.headlineSmall),
    ),
  );
}

/// Outlines [child] while something inside has the keyboard focus. The grey the
/// framework adds is too faint. Buttons get theirs from the theme.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _focused = false;

  void _onModeChange(FocusHighlightMode _) => setState(() {});

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onModeChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onModeChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppSizes.radius),
          border: visible
              ? Border.all(color: AppColors.accent, width: AppSizes.focusRing)
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}

enum Tone {
  info(AppColors.accent, AppColors.accentSoft),
  waiting(AppColors.waiting, AppColors.waitingSoft),
  success(AppColors.success, AppColors.successSoft),
  danger(AppColors.danger, AppColors.dangerSoft);

  const Tone(this.strong, this.soft);

  final Color strong;
  final Color soft;
}

/// A message with its next step. Never relies on colour alone: it always has an
/// icon and a title.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    this.body,
    this.busy = false,
    this.onClose,
    this.actions = const [],
  });

  final Tone tone;
  final IconData icon;
  final String title;
  final String? body;

  /// Shows progress instead of [icon].
  final bool busy;
  final VoidCallback? onClose;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      // The close button brings its own space.
      padding: onClose == null
          ? const EdgeInsets.all(14)
          : const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(AppSizes.radius),
        border: Border.all(color: tone.strong, width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 24,
              height: 24,
              margin: EdgeInsets.only(top: onClose == null ? 0 : 14),
              child: busy
                  ? Padding(
                      padding: const EdgeInsets.all(2),
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: tone.strong,
                      ),
                    )
                  : Icon(icon, color: tone.strong),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: onClose == null ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.titleMedium?.copyWith(color: tone.strong),
                        ),
                        if (body case final body?) ...[
                          const SizedBox(height: 2),
                          Text(body, style: text.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: actions),
                  ],
                ],
              ),
            ),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              tooltip: 'Cerrar aviso',
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    );
  }
}

/// A whole screen with a single message.
class MessageScreen extends StatelessWidget {
  const MessageScreen({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.busy = false,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool busy;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: busy
                  ? const CircularProgressIndicator()
                  : Icon(icon, size: 52),
            ),
            const SizedBox(height: 20),
            Heading.page(title),
            const SizedBox(height: 10),
            Text(body, style: Theme.of(context).textTheme.bodyLarge),
            if (action case final action?) ...[
              const SizedBox(height: 24),
              action,
            ],
          ],
        ),
      ),
    ),
  );
}

/// Minus, number, plus.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.quantity,
    required this.max,
    required this.onChanged,
    required this.itemName,
  });

  final int quantity;
  final int max;

  /// Receives -1 or 1.
  final ValueChanged<int> onChanged;
  final String itemName;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.outline, width: 1.5),
      borderRadius: BorderRadius.circular(AppSizes.radius),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: quantity > 1 ? () => onChanged(-1) : null,
          tooltip: 'Quitar una unidad de $itemName',
          icon: const Icon(Icons.remove),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            semanticsLabel: 'Cantidad: $quantity',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          onPressed: quantity < max ? () => onChanged(1) : null,
          tooltip: 'Añadir una unidad de $itemName',
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

/// The main action of a screen, always within reach of the thumb.
class BottomAction extends StatelessWidget {
  const BottomAction({
    super.key,
    required this.label,
    this.amount,
    this.hint,
    this.secondary = false,
    this.icon,
    this.semanticsLabel,
    required this.onPressed,
  });

  /// Outlined, for a step that must come before the main action.
  final bool secondary;
  final String label;
  final String? semanticsLabel;
  final IconData? icon;
  final String? amount;

  /// Why it is disabled, or what happens next.
  final String? hint;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: AppColors.paper,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: ContentWidth(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint case final hint?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  hint,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            if (secondary)
              OutlinedButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.arrow_upward),
                label: Text(label, textAlign: TextAlign.center),
              )
            else
              FilledButton(
                onPressed: onPressed,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon case final icon?) ...[
                      Icon(icon, size: 22),
                      const SizedBox(width: 12),
                    ],
                    Flexible(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 14,
                        children: [
                          Text(
                            label,
                            semanticsLabel: semanticsLabel,
                            textAlign: TextAlign.center,
                          ),
                          if (amount case final amount?) Text(amount),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Name on the left and price on the right, or below when they do not fit.
class NameAndPrice extends StatelessWidget {
  const NameAndPrice({
    super.key,
    required this.name,
    required this.price,
    this.style,
  });

  final String name;
  final String price;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.titleMedium;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 16,
        children: [
          Text(name, style: base),
          Text(
            price,
            style: base?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// White block that groups related rows.
class Sheet extends StatelessWidget {
  const Sheet({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.paper,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSizes.radius),
      side: const BorderSide(color: AppColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0) const Divider(),
          child,
        ],
      ],
    ),
  );
}
