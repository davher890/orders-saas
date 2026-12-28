import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/ids.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../entry.dart';
import '../models.dart';
import 'entry_parts.dart';
import 'paste_invitation.dart';

/// The longest name of a venue.
const maxMerchantName = 80;

IconData roleIcon(StaffRole role) => switch (role) {
  StaffRole.manager => Icons.manage_accounts_outlined,
  StaffRole.waiter => Icons.room_service_outlined,
  StaffRole.station => Icons.tablet_outlined,
};

/// Which venue to work at, or creating the first one.
class MerchantsPage extends StatefulWidget {
  const MerchantsPage({super.key, required this.entry});

  final Entry entry;

  @override
  State<MerchantsPage> createState() => _MerchantsPageState();
}

class _MerchantsPageState extends State<MerchantsPage> {
  bool _loading = true;
  ApiUnavailable? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Somebody may have added this person to another one.
  Future<void> _load() async {
    ApiUnavailable? failure;
    try {
      await widget.entry.reloadMerchants();
    } on ApiUnavailable catch (error) {
      failure = error;
    } on ApiError {
      // The session has ended: the app goes to the sign-in form.
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failure = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final account = entry.session.account!;
    final lastId = entry.lastMerchantId;
    final last = account.merchants.length > 1 ? account.merchant(lastId) : null;
    final merchants = [
      ?last,
      ...account.merchants.where((merchant) => merchant != last),
    ];
    final none = merchants.isEmpty;
    return EntryScaffold(
      title: none ? 'Hola, ${account.name}' : '¿En qué bar trabajas hoy?',
      subtitle: none
          ? 'Crea tu bar y prepara las mesas y la carta. Los clientes pedirán '
                'desde su móvil con el QR de su mesa.'
          : null,
      notice: switch ((entry.left, _failure)) {
        (final left?, _) => (
          tone: Tone.info,
          icon: Icons.info_outline,
          title: left.byThemselves
              ? 'Has dejado ${left.name}'
              : 'Ya no tienes acceso a ${left.name}',
          body: left.byThemselves
              ? 'Para volver necesitarás otra invitación.'
              : 'Tu cuenta sigue activa. Si crees que es un error, habla con la '
                    'persona encargada de ese bar.',
        ),
        (_, final failure?) => unavailableNotice(failure),
        _ => null,
      },
      children: [
        if (account.managed.length > 1) ...[
          FilledButton.icon(
            onPressed: entry.openStats,
            icon: const Icon(Icons.bar_chart),
            label: const Text('Ver cómo van mis locales'),
          ),
          const SizedBox(height: 16),
        ],
        if (!none)
          Sheet(
            children: [
              for (final merchant in merchants)
                _MerchantRow(
                  merchant: merchant,
                  isLast: merchant == last,
                  onTap: () => entry.enter(merchant),
                ),
            ],
          ),
        if (_failure != null) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _loading
                ? null
                : () {
                    setState(() => _loading = true);
                    _load();
                  },
            child: Text(_loading ? 'Cargando…' : 'Volver a cargar la lista'),
          ),
        ],
        const SizedBox(height: 20),
        if (none)
          FilledButton.icon(
            onPressed: () => entry.showNewMerchant(true),
            icon: const Icon(Icons.add_business_outlined),
            label: const Text('Crear mi primer bar'),
          )
        else
          OutlinedButton.icon(
            onPressed: () => entry.showNewMerchant(true),
            icon: const Icon(Icons.add_business_outlined),
            label: const Text('Crear un bar'),
          ),
        const SizedBox(height: 20),
        if (none)
          Text(
            '¿Vas a trabajar en el bar de otra persona? Abre el enlace de '
            'invitación que te haya enviado.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        PasteInvitationButton(entry: entry),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: entry.signOut,
            icon: const Icon(Icons.logout),
            label: const Text('Cerrar sesión'),
          ),
        ),
      ],
    );
  }
}

class _MerchantRow extends StatelessWidget {
  const _MerchantRow({
    required this.merchant,
    required this.isLast,
    required this.onTap,
  });

  final Merchant merchant;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FocusRing(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(merchant.name, style: text.titleMedium),
                        const SizedBox(height: 4),
                        Tag(
                          icon: roleIcon(merchant.role),
                          label: merchant.role.label,
                          color: AppColors.inkSoft,
                        ),
                        if (isLast)
                          Text('El último que usaste', style: text.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const ExcludeSemantics(child: Icon(Icons.chevron_right)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NewMerchantPage extends StatefulWidget {
  const NewMerchantPage({super.key, required this.entry});

  final Entry entry;

  @override
  State<NewMerchantPage> createState() => _NewMerchantPageState();
}

class _NewMerchantPageState extends State<NewMerchantPage> {
  /// One per form: trying again never creates another.
  final _id = newUuid();
  final _name = TextEditingController();
  bool _sending = false;
  String? _error;
  EntryNotice? _notice;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final name = _name.text.trim();
    setState(() {
      _error = name.isEmpty ? 'Escribe el nombre del bar' : null;
      _notice = null;
      _sending = name.isNotEmpty;
    });
    if (name.isEmpty) return;
    try {
      await widget.entry.createMerchant(_id, name);
    } on ApiUnavailable catch (error) {
      _notice = unavailableNotice(error);
    } on ApiError {
      _notice = (
        tone: Tone.danger,
        icon: Icons.error_outline,
        title: 'No se ha podido crear el bar',
        body: 'Revisa el nombre y vuelve a intentarlo.',
      );
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => EntryScaffold(
    title: 'Crear un bar',
    subtitle: 'Serás la persona encargada. Después podrás invitar al resto.',
    notice: _notice,
    children: [
      TextField(
        controller: _name,
        autofocus: true,
        maxLength: maxMerchantName,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'Nombre del bar',
          helperText: 'Lo verán tus clientes en la carta. Podrás cambiarlo.',
          helperMaxLines: 3,
          errorText: _error,
          errorMaxLines: 3,
          counterText: '',
          prefixIcon: const Icon(Icons.storefront_outlined),
        ),
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _sending ? null : _submit,
        child: Text(_sending ? 'Creando el bar…' : 'Crear bar'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _sending ? null : () => widget.entry.showNewMerchant(false),
        style: linkButton,
        child: const Text('Volver'),
      ),
    ],
  );
}

/// While the API says who this person is there.
class EnteringPage extends StatelessWidget {
  const EnteringPage({super.key, required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final name = entry.merchant?.name ?? '';
    return Scaffold(
      body: SafeArea(
        child: switch (entry.problem) {
          null => MessageScreen(
            icon: Icons.hourglass_top,
            busy: true,
            title: 'Abriendo $name…',
            body: 'Un momento.',
          ),
          final problem => MessageScreen(
            icon: problem is ApiUnavailable && !problem.reached
                ? Icons.wifi_off
                : Icons.cloud_off,
            title: 'No podemos abrir $name',
            body: problem is ApiUnavailable && !problem.reached
                ? 'No hay conexión. Comprueba el wifi o los datos.'
                : 'El servidor no responde. Inténtalo en un momento.',
            action: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton(
                  onPressed: entry.retryEnter,
                  child: const Text('Reintentar'),
                ),
                OutlinedButton(
                  onPressed: entry.leave,
                  child: const Text('Elegir otro bar'),
                ),
              ],
            ),
          ),
        },
      ),
    );
  }
}
