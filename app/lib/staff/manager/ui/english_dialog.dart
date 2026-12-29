import 'package:material_ui/material_ui.dart';

import '../../../shared/language.dart';
import '../../ui/edit_dialog.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import 'menu_page.dart';
import 'product_form.dart';

/// Goes through everything on the menu without its English texts, one by one, until
/// the end or until somebody goes back.
Future<void> translateMissing(
  BuildContext context,
  ManagerController manager,
) async {
  final missing = manager.menu.data?.withoutEnglish ?? const [];
  for (final (index, (section, product)) in missing.indexed) {
    if (!context.mounted) return;
    final step = tr(
      ' (${index + 1} de ${missing.length})',
      ' (${index + 1} of ${missing.length})',
    );
    final done = product == null
        ? translateSection(context, manager, section, step: step)
        : translateProduct(context, manager, product, step: step);
    if (!await done) return;
  }
}

Future<bool> translateSection(
  BuildContext context,
  ManagerController manager,
  MenuSection section, {
  String step = '',
}) => _translate(
  context,
  title: tr(
    '${section.name} en inglés$step',
    '${section.name} in English$step',
  ),
  texts: [_Text(section.id, section.name, section.nameEn)],
  send: (values) => manager.translateSection(section.id, values[section.id]),
);

Future<bool> translateProduct(
  BuildContext context,
  ManagerController manager,
  MenuProduct product, {
  String step = '',
}) {
  final groups = product.optionGroups;
  return _translate(
    context,
    title: tr(
      '${product.name} en inglés$step',
      '${product.name} in English$step',
    ),
    texts: [
      _Text(product.id, product.name, product.nameEn),
      if (product.description case final description?)
        _Text(
          'description',
          description,
          product.descriptionEn,
          maxLength: maxDescription,
        ),
      for (final group in groups) ...[
        _Text(group.id, group.name, group.nameEn),
        for (final option in group.options)
          _Text(option.id, option.name, option.nameEn),
      ],
    ],
    send: (values) => manager.translateProduct(
      product,
      name: values[product.id],
      description: values['description'],
      groups: {for (final group in groups) group.id: values[group.id]},
      options: {
        for (final group in groups)
          for (final option in group.options) option.id: values[option.id],
      },
    ),
  );
}

class _Text {
  const _Text(
    this.id,
    this.spanish,
    this.english, {
    this.maxLength = maxMenuName,
  });

  final String id;
  final String spanish;
  final String? english;
  final int maxLength;
}

Future<bool> _translate(
  BuildContext context, {
  required String title,
  required List<_Text> texts,
  required Future<void> Function(Map<String, String?> values) send,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _EnglishDialog(title: title, texts: texts, send: send),
    ) ??
    false;

class _EnglishDialog extends StatefulWidget {
  const _EnglishDialog({
    required this.title,
    required this.texts,
    required this.send,
  });

  final String title;
  final List<_Text> texts;

  /// Gets the value of each of [texts] by its id, null if nothing is written.
  final Future<void> Function(Map<String, String?> values) send;

  @override
  State<_EnglishDialog> createState() => _EnglishDialogState();
}

class _EnglishDialogState extends State<_EnglishDialog> {
  late final _fields = [
    for (final text in widget.texts) TextEditingController(text: text.english),
  ];

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<bool> _send() async {
    await widget.send({
      for (final (index, text) in widget.texts.indexed)
        text.id: switch (_fields[index].text.trim()) {
          '' => null,
          final value => value,
        },
    });
    return true;
  }

  @override
  Widget build(BuildContext context) => SendDialog(
    title: widget.title,
    yes: tr('Guardar', 'Save'),
    busy: tr('Guardando…', 'Saving…'),
    onSubmit: _send,
    builder: (context, submit) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Lo que dejes vacío se verá en español.',
            'What you leave empty will be shown in Spanish.',
          ),
        ),
        for (final (index, text) in widget.texts.indexed) ...[
          const SizedBox(height: 18),
          // Whole, as it is what has to be translated, and read with its field.
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  text.spanish,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                TextField(
                  key: ValueKey(text.id),
                  controller: _fields[index],
                  autofocus: index == 0,
                  maxLength: text.maxLength,
                  minLines: 1,
                  maxLines: text.maxLength > maxMenuName ? 4 : 1,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: index == widget.texts.length - 1
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: index == widget.texts.length - 1
                      ? (_) => submit()
                      : null,
                  decoration: InputDecoration(
                    hintText: tr('En inglés', 'In English'),
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
