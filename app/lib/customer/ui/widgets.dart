import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../../shared/language.dart';

export '../../shared/widgets.dart';

String get allergyAdvice => tr(
  'Si tienes alguna alergia o intolerancia, consulta al personal antes de '
      'pedir.',
  'If you have any allergy or intolerance, ask the staff before ordering.',
);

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

/// Offers the other language, written in it for whoever does not read this one.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key, required this.onChosen});

  final ValueChanged<Language> onChosen;

  @override
  Widget build(BuildContext context) {
    final other = language.value == Language.es ? Language.en : Language.es;
    return TextButton.icon(
      onPressed: () {
        language.value = other;
        onChosen(other);
      },
      style: linkButton,
      icon: const Icon(Icons.language),
      label: Text(other.label),
    );
  }
}
