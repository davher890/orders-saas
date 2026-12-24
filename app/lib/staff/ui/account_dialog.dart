import 'package:material_ui/material_ui.dart';

import '../../shared/widgets.dart';
import '../staff_controller.dart';

/// Who is signed in, and signing out.
class AccountDialog extends StatefulWidget {
  const AccountDialog({super.key, required this.controller});

  final StaffController controller;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  bool _leaving = false;

  Future<void> _signOut({required bool endShift}) async {
    setState(() => _leaving = true);
    // The notice behind the dialog says why, and offers to try again.
    if (endShift && !await widget.controller.setShift(false)) {
      if (mounted) Navigator.pop(context);
      return;
    }
    // Once signed out, the app closes this dialog.
    await widget.controller.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final staff = widget.controller.staff;
    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      title: Text(staff.name),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${staff.role.label} · ${staff.merchantName}'),
          if (staff.onShift) ...[
            const SizedBox(height: 16),
            const Notice(
              tone: Tone.waiting,
              icon: Icons.schedule,
              title: 'Sigues en turno',
              body:
                  'Cerrar sesión no lo termina: los clientes podrían seguir '
                  'pidiendo aunque no quede nadie para atenderlos.',
            ),
          ],
        ],
      ),
      actions: _leaving
          ? [const FilledButton(onPressed: null, child: Text('Saliendo…'))]
          : [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Volver'),
              ),
              if (staff.onShift) ...[
                OutlinedButton(
                  onPressed: () => _signOut(endShift: false),
                  child: const Text(
                    'Salir y seguir en turno',
                    textAlign: TextAlign.center,
                  ),
                ),
                FilledButton(
                  onPressed: () => _signOut(endShift: true),
                  child: const Text(
                    'Terminar turno y salir',
                    textAlign: TextAlign.center,
                  ),
                ),
              ] else
                FilledButton(
                  onPressed: () => _signOut(endShift: false),
                  child: const Text('Cerrar sesión'),
                ),
            ],
    );
  }
}
