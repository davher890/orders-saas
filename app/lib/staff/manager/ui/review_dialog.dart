import 'package:material_ui/material_ui.dart';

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
      _error = valid ? null : 'No es un enlace de Google. Cópialo otra vez.';
    });
    if (!valid) return false;
    await widget.manager.saveReviewUrl(url);
    return true;
  }

  @override
  Widget build(BuildContext context) => SendDialog(
    title: 'Reseñas en Google',
    yes: 'Guardar',
    busy: 'Guardando…',
    onSubmit: _send,
    builder: (context, submit) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Al cerrar una mesa, sus clientes verán un botón para dejaros una '
          'reseña. Copia el enlace en tu Perfil de Empresa de Google, en '
          '«Pedir reseñas».',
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
            labelText: 'Enlace para reseñas',
            helperText: 'Déjalo vacío para quitar el botón.',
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
