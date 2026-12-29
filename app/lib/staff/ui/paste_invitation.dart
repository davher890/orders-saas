import 'package:material_ui/material_ui.dart';

import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../entry.dart';

/// For links that did not open the app: phones do not do it yet.
class PasteInvitationButton extends StatelessWidget {
  const PasteInvitationButton({super.key, required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _PasteDialog(entry: entry),
      ),
      style: linkButton,
      icon: const Icon(Icons.link),
      label: Text(tr('Tengo una invitación', 'I have an invitation')),
    ),
  );
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog({required this.entry});

  final Entry entry;

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _link = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _open() {
    final token = invitationToken(_link.text);
    if (token == null) {
      setState(
        () => _error = tr(
          'No parece un enlace de invitación. Cópialo entero.',
          'That does not look like an invitation link. Copy all of it.',
        ),
      );
      return;
    }
    // The app closes this dialog when it moves on.
    isAccessLink(_link.text)
        ? widget.entry.openAccess(token)
        : widget.entry.openInvitation(token);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    actionsOverflowButtonSpacing: 8,
    insetPadding: const EdgeInsets.all(16),
    title: Text(tr('Tengo una invitación', 'I have an invitation')),
    content: SizedBox(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'Pega aquí el enlace que te han enviado.',
              'Paste the link you were sent here.',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _link,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            onSubmitted: (_) => _open(),
            decoration: InputDecoration(
              labelText: tr('Enlace', 'Link'),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Volver', 'Back')),
      ),
      FilledButton(onPressed: _open, child: Text(tr('Abrir', 'Open'))),
    ],
  );
}
