import 'package:material_ui/material_ui.dart';

import '../../../shared/language.dart';
import '../../ui/edit_dialog.dart';
import '../manager_controller.dart';
import '../review_link.dart';

/// The address where customers review the venue on Google.
Future<void> editReviewLink(BuildContext context, ManagerController manager) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReviewDialog(manager: manager),
    );

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.manager});

  final ManagerController manager;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late final _link = TextEditingController(
    text: widget.manager.venue.data?.reviewUrl,
  );
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<bool> _send() async {
    final empty = _link.text.trim().isEmpty;
    final url = empty ? null : googleLink(_link.text);
    final valid = empty || url != null;
    setState(() {
      _error = valid
          ? null
          : tr(
              'No es un enlace de Google. Cópialo otra vez.',
              'That is not a Google link. Copy it again.',
            );
    });
    if (!valid) return false;
    await widget.manager.saveReviewUrl(url);
    return true;
  }

  @override
  Widget build(BuildContext context) => SendDialog(
    title: tr('Reseñas en Google', 'Google reviews'),
    yes: tr('Guardar', 'Save'),
    busy: tr('Guardando…', 'Saving…'),
    onSubmit: _send,
    builder: (context, submit) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Al cerrar una mesa, sus clientes verán un botón para dejaros una '
                'reseña. Copia el enlace en tu Perfil de Empresa de Google, en '
                '«Pedir reseñas».',
            'When a table is closed, its customers will see a button to write you a review. Copy the link from your Google Business Profile, under “Ask for reviews”.',
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _link,
          autofocus: true,
          autocorrect: false,
          maxLength: 500,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(
            labelText: tr('Enlace para reseñas', 'Link for reviews'),
            helperText: tr(
              'Déjalo vacío para quitar el botón.',
              'Leave it empty to remove the button.',
            ),
            helperMaxLines: 3,
            errorText: _error,
            errorMaxLines: 3,
            counterText: '',
          ),
        ),
      ],
    ),
  );
}
