import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/language.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../ui/parts.dart';
import '../../ui/side_menu.dart';
import '../loader.dart';

/// A page of the panel: its title, what can be done on it, and the rest below.
class ManagerScaffold extends StatelessWidget {
  const ManagerScaffold({
    super.key,
    required this.title,
    this.back,
    this.actions = const [],
    this.maxWidth = 1120,
    required this.children,
  });

  final String title;

  /// The page above. Not shown beside the menu of a wide screen, unless [always].
  final ({String label, VoidCallback go, bool always})? back;
  final List<Widget> actions;
  final double maxWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (back case final back?
                when back.always || !SideMenu.fits(context))
              BackLink(label: back.label, onPressed: back.go)
            else
              const SizedBox(height: 12),
            PageHeader(title: title, actions: actions),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// Two parts of a page side by side. The first one is read, and gone through with the
/// keyboard, down to its end before the second, whatever their heights are.
class TwoColumns extends StatelessWidget {
  const TwoColumns({
    super.key,
    required this.first,
    required this.second,
    this.firstWidth,
    this.flex = (1, 1),
    this.gap = 32,
  });

  final Widget first;
  final Widget second;

  /// Null to share the width as [flex] says.
  final double? firstWidth;
  final (int, int) flex;
  final double gap;

  static Widget _column(double order, Widget child) => FocusTraversalGroup(
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      sortKey: OrdinalSortKey(order),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (firstWidth case final width?)
          SizedBox(width: width, child: _column(0, first))
        else
          Expanded(flex: flex.$1, child: _column(0, first)),
        SizedBox(width: gap),
        Expanded(flex: flex.$2, child: _column(1, second)),
      ],
    ),
  );
}

class BackLink extends StatelessWidget {
  const BackLink({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: onPressed,
      style: linkButton,
      icon: const Icon(Icons.arrow_back),
      label: Text(label),
    ),
  );
}

/// The title on the left and the buttons on the right, or below if they do not fit.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.isPage = true,
  });

  final String title;
  final List<Widget> actions;
  final bool isPage;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        isPage ? Heading.page(title) : Heading(title),
        if (actions.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
      ],
    ),
  );
}

/// Shows [builder] once [loader] has something, and says when it may be old.
class Loaded<T> extends StatelessWidget {
  const Loaded({
    super.key,
    required this.loader,
    required this.what,
    required this.builder,
  });

  final Loader<T> loader;

  /// `las mesas`
  final String what;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    final data = loader.data;
    if (data == null) {
      return SizedBox(
        height: 320 * MediaQuery.textScalerOf(context).scale(1),
        child: LoadPlaceholder(
          what: what,
          failure: loader.failure,
          refused: loader.refusal != null,
          loading: loader.loading,
          onRetry: loader.load,
        ),
      );
    }
    final failed = loader.failure != null || loader.refusal != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (failed) ...[
          Notice(
            tone: Tone.waiting,
            icon: loader.failure?.reached ?? true
                ? Icons.cloud_off
                : Icons.wifi_off,
            title: tr(
              'Puede que esto no esté al día',
              'This may be out of date',
            ),
            body: tr(
              'No hemos podido volver a cargar $what.',
              'We could not load $what again.',
            ),
            actions: [
              OutlinedButton(
                onPressed: loader.loading ? null : loader.load,
                child: Text(
                  loader.loading
                      ? tr('Cargando…', 'Loading…')
                      : tr('Reintentar', 'Try again'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        builder(data),
      ],
    );
  }
}

typedef MenuAction = ({
  IconData icon,
  String label,
  VoidCallback run,
  bool danger,
});

/// What is not done every day. What is destructive goes last, apart and in red.
class MoreMenu extends StatelessWidget {
  const MoreMenu({
    super.key,
    required this.of,
    required this.actions,
    this.enabled = true,
  });

  /// `Terraza 1`
  final String of;
  final List<MenuAction> actions;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PopupMenuButton<VoidCallback>(
      enabled: enabled,
      tooltip: tr('Más acciones de $of', 'More actions for $of'),
      icon: const Icon(Icons.more_vert),
      color: AppColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        side: const BorderSide(color: AppColors.outline),
      ),
      onSelected: (run) => run(),
      itemBuilder: (context) => [
        for (final (index, action) in actions.indexed) ...[
          if (action.danger && index > 0 && !actions[index - 1].danger)
            const PopupMenuDivider(),
          PopupMenuItem(
            value: action.run,
            height: AppSizes.touch,
            child: Row(
              children: [
                Icon(
                  action.icon,
                  color: action.danger ? AppColors.danger : AppColors.ink,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    action.label,
                    style: text.titleSmall?.copyWith(
                      color: action.danger ? AppColors.danger : AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A choice that stays marked: with a tick, not only with colour.
class PickButton extends StatelessWidget {
  const PickButton({
    super.key,
    required this.label,
    required this.picked,
    required this.onPressed,
    this.single = false,
  });

  final String label;
  final bool picked;
  final VoidCallback? onPressed;

  /// Only one of its group can be picked.
  final bool single;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      checked: picked,
      inMutuallyExclusiveGroup: single,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        style: picked
            ? OutlinedButton.styleFrom(
                backgroundColor: AppColors.selected,
                side: const BorderSide(color: AppColors.ink, width: 2),
              )
            : null,
        icon: Icon(switch ((picked, single)) {
          (true, true) => Icons.radio_button_checked,
          (false, true) => Icons.radio_button_off,
          (true, false) => Icons.check_box,
          (false, false) => Icons.check_box_outline_blank,
        }),
        label: Text(label),
      ),
    ),
  );
}

/// A label over a group of choices, with what is wrong with them.
class LabeledGroup extends StatelessWidget {
  const LabeledGroup({
    super.key,
    required this.label,
    this.help,
    this.error,
    required this.child,
  });

  final String label;
  final String? help;
  final String? error;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Text(label, style: text.titleMedium)),
          if (help case final help?) Text(help, style: text.bodySmall),
          // Above: the choices may be taller than the screen.
          if (error case final error?) FieldError(error),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class FieldError extends StatelessWidget {
  const FieldError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Semantics(
      liveRegion: true,
      child: Tag(
        icon: Icons.error_outline,
        label: message,
        color: AppColors.danger,
      ),
    ),
  );
}

/// What has been withdrawn, out of the way until somebody asks for it.
class RetiredList extends StatefulWidget {
  const RetiredList({super.key, required this.title, required this.rows});

  /// `Mesas retiradas`
  final String title;
  final List<({String name, VoidCallback? onRestore})> rows;

  @override
  State<RetiredList> createState() => _RetiredListState();
}

class _RetiredListState extends State<RetiredList> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            expanded: _open,
            child: TextButton.icon(
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
              label: Text('${widget.title} · ${widget.rows.length}'),
            ),
          ),
        ),
        if (_open)
          Sheet(
            children: [
              for (final row in widget.rows)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          row.name,
                          style: text.titleMedium?.copyWith(
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: row.onRestore,
                        child: Text(
                          tr('Restaurar', 'Restore'),
                          style: actionText,
                          semanticsLabel: tr(
                            'Restaurar ${row.name}',
                            'Restore ${row.name}',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Nothing yet, and how to start.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(icon, size: 44, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 12),
              Heading(title, style: text.titleLarge),
              const SizedBox(height: 4),
              Text(body, style: text.bodyLarge),
              if (action case final action?) ...[
                const SizedBox(height: 20),
                action,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Cards in as many columns as fit, all of the same width.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.cardWidth, required this.children});

  static const _gap = 12.0;

  /// The least a card needs, before the size of the text.
  final double cardWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final least = cardWidth * MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = ((constraints.maxWidth + _gap) / (least + _gap))
            .floor()
            .clamp(1, 6);
        final width =
            (constraints.maxWidth - _gap * (columns - 1)) / columns - 0.01;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final child in children)
              SizedBox(key: child.key, width: width, child: child),
          ],
        );
      },
    );
  }
}

/// White block with a border, for one thing of a list.
class ManagerCard extends StatelessWidget {
  const ManagerCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.paper,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSizes.radius),
      side: const BorderSide(color: AppColors.line),
    ),
    child: Padding(padding: padding, child: child),
  );
}
