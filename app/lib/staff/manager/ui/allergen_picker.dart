import 'package:material_ui/material_ui.dart';

import '../../../shared/allergens.dart';
import '../../../shared/theme.dart';
import 'manager_parts.dart';

/// The allergens of something. Nothing is marked until somebody does, and having
/// none has to be said too.
class AllergenPicker extends StatelessWidget {
  const AllergenPicker({
    super.key,
    required this.value,
    required this.none,
    required this.onChanged,
  });

  /// Null while nobody has said it.
  final Set<String>? value;

  /// How to say that there are none.
  final String none;
  final ValueChanged<Set<String>?> onChanged;

  void _toggle(String code) {
    final next = {...?value};
    if (!next.remove(code)) next.add(code);
    // Unmarking the last one is not saying that there are none.
    onChanged(next.isEmpty ? null : next);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final MapEntry(key: code, value: name)
              in allergensByCode.entries)
            PickButton(
              label: '${name[0].toUpperCase()}${name.substring(1)}',
              picked: value?.contains(code) ?? false,
              onPressed: () => _toggle(code),
            ),
        ],
      ),
      const SizedBox(height: 16),
      // After the list, so that it is read before saying that there are none.
      _NoneButton(label: none, value: value, onChanged: onChanged),
    ],
  );
}

class _NoneButton extends StatelessWidget {
  const _NoneButton({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Set<String>? value;
  final ValueChanged<Set<String>?> onChanged;

  @override
  Widget build(BuildContext context) {
    final picked = value?.isEmpty ?? false;
    return PickButton(
      label: label,
      picked: picked,
      // One tap must not wipe what has been marked.
      onPressed: value?.isNotEmpty ?? false
          ? null
          : () => onChanged(picked ? null : const {}),
    );
  }
}

/// The same for an option, folded: a product may have dozens.
class OptionAllergens extends StatefulWidget {
  const OptionAllergens({
    super.key,
    required this.name,
    required this.value,
    required this.error,
    required this.onChanged,
  });

  final String name;
  final Set<String>? value;
  final String? error;
  final ValueChanged<Set<String>?> onChanged;

  @override
  State<OptionAllergens> createState() => _OptionAllergensState();
}

class _OptionAllergensState extends State<OptionAllergens> {
  static const _none = 'No añade alérgenos';

  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final OptionAllergens(:name, :value, :error, :onChanged) = widget;
    final picked = value != null && value.isNotEmpty;
    return LabeledGroup(
      label: 'Alérgenos que añade $name',
      error: error,
      child: _open
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AllergenPicker(value: value, none: _none, onChanged: onChanged),
                TextButton(
                  onPressed: () => setState(() => _open = false),
                  child: const Text('Plegar la lista', style: actionText),
                ),
              ],
            )
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (picked)
                  Text(
                    'Añade: ${allergenNames(value)}',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                OutlinedButton(
                  onPressed: () => setState(() => _open = true),
                  child: Text(picked ? 'Cambiar' : 'Marcar cuáles añade'),
                ),
                if (!picked)
                  _NoneButton(label: _none, value: value, onChanged: onChanged),
              ],
            ),
    );
  }
}
