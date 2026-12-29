import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../shared/ids.dart';
import '../../../shared/language.dart';
import '../../../shared/photo.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../device.dart';
import '../../ui/edit_dialog.dart';
import '../manager_controller.dart';
import '../manager_models.dart';

Future<void> editPhoto(
  BuildContext context,
  ManagerController manager,
  Device device,
  MenuProduct product,
) => showDialog<void>(
  context: context,
  builder: (_) =>
      _PhotoDialog(manager: manager, device: device, product: product),
);

class _PhotoDialog extends StatefulWidget {
  const _PhotoDialog({
    required this.manager,
    required this.device,
    required this.product,
  });

  final ManagerController manager;
  final Device device;
  final MenuProduct product;

  @override
  State<_PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<_PhotoDialog> {
  static const _height = 220.0;

  /// The one chosen now, and its id, which is the same on every attempt.
  ({String id, Uint8List image})? _chosen;
  late String? _saved = widget.product.photoId;
  bool _reading = false;
  String? _problem;

  Future<void> _choose() async {
    setState(() => _problem = null);
    final image = await widget.device.pickPhoto(
      onChosen: () {
        if (mounted) setState(() => _reading = true);
      },
    );
    if (!mounted) return;
    setState(() {
      _reading = false;
      if (image == null) return;
      if (image.isEmpty) {
        _problem = tr(
          'No se ha podido abrir esa imagen. Prueba con otra.',
          'That image could not be opened. Try another one.',
        );
      } else {
        _chosen = (id: newUuid(), image: image);
      }
    });
  }

  Future<bool> _send() async {
    if (_reading) return false;
    final MenuProduct(:id, :photoId) = widget.product;
    if (_chosen case final chosen?) {
      await widget.manager.savePhoto(id, chosen.id, chosen.image);
    } else if (_saved == null && photoId != null) {
      await widget.manager.deletePhoto(id);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    final saved = _saved;
    final hasPhoto = chosen != null || saved != null;
    return SendDialog(
      title: tr(
        'Foto de ${widget.product.name}',
        'Photo of ${widget.product.name}',
      ),
      yes: tr('Guardar', 'Save'),
      busy: tr('Guardando…', 'Saving…'),
      onSubmit: _send,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chosen != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSizes.radius),
              child: Image.memory(
                chosen.image,
                height: _height,
                fit: BoxFit.cover,
                semanticLabel: tr('Foto elegida', 'Chosen photo'),
              ),
            )
          else if (saved != null)
            ProductPhoto(saved, width: double.infinity, height: _height)
          else
            Text(
              tr(
                'Este producto no tiene foto. Los clientes la verán en la carta.',
                'This product has no photo. Customers will see it on the menu.',
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _reading ? null : _choose,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(
                  _reading
                      ? tr('Preparando…', 'Preparing…')
                      : hasPhoto
                      ? tr('Elegir otra', 'Choose another')
                      : tr('Elegir foto', 'Choose photo'),
                ),
              ),
              if (hasPhoto && !_reading)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _chosen = null;
                    _saved = null;
                  }),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Quitar foto', 'Remove photo')),
                ),
            ],
          ),
          if (_problem case final problem?) ...[
            const SizedBox(height: 12),
            Notice(
              tone: Tone.danger,
              icon: Icons.error_outline,
              title: problem,
            ),
          ],
          const SizedBox(height: 12),
          Text(
            tr(
              'Usa una foto tuya, hecha en horizontal y con buena luz.',
              'Use a photo of your own, in landscape and with good light.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
