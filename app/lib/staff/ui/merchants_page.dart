import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/ids.dart';
import '../../shared/language.dart';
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
      title: none
          ? tr('Hola, ${account.name}', 'Hello, ${account.name}')
          : tr(
              '¿En qué bar trabajas hoy?',
              'Which venue are you working at today?',
            ),
      subtitle: none
          ? tr(
              'Crea tu bar y prepara las mesas y la carta. Los clientes pedirán '
                  'desde su móvil con el QR de su mesa.',
              'Create your venue and set up the tables and the menu. Customers will order from their phones with the QR code on their table.',
            )
          : null,
      notice: switch ((entry.left, _failure)) {
        (final left?, _) => (
          tone: Tone.info,
          icon: Icons.info_outline,
          title: left.byThemselves
              ? LocalText(
                  'Has dejado ${left.name}',
                  'You have left ${left.name}',
                )
              : LocalText(
                  'Ya no tienes acceso a ${left.name}',
                  'You no longer have access to ${left.name}',
                ),
          body: left.byThemselves
              ? LocalText(
                  'Para volver necesitarás otra invitación.',
                  'To come back you will need another invitation.',
                )
              : LocalText(
                  'Tu cuenta sigue activa. Si crees que es un error, habla con la '
                      'persona encargada de ese bar.',
                  'Your account is still active. If you think this is a mistake, talk to the manager of that venue.',
                ),
        ),
        (_, final failure?) => unavailableNotice(failure),
        _ => null,
      },
      children: [
        if (account.managed.length > 1) ...[
          FilledButton.icon(
            onPressed: entry.openStats,
            icon: const Icon(Icons.bar_chart),
            label: Text(
              tr('Ver cómo van mis locales', 'See how my venues are doing'),
            ),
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
            child: Text(
              _loading
                  ? tr('Cargando…', 'Loading…')
                  : tr('Volver a cargar la lista', 'Load the list again'),
            ),
          ),
        ],
        const SizedBox(height: 20),
        if (none)
          FilledButton.icon(
            onPressed: () => entry.showNewMerchant(true),
            icon: const Icon(Icons.add_business_outlined),
            label: Text(tr('Crear mi primer bar', 'Create my first venue')),
          )
        else
          OutlinedButton.icon(
            onPressed: () => entry.showNewMerchant(true),
            icon: const Icon(Icons.add_business_outlined),
            label: Text(tr('Crear un bar', 'Create a venue')),
          ),
        const SizedBox(height: 20),
        if (none)
          Text(
            tr(
              '¿Vas a trabajar en el bar de otra persona? Abre el enlace de '
                  'invitación que te haya enviado.',
              'Are you going to work at someone else’s venue? Open the invitation link they sent you.',
            ),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        PasteInvitationButton(entry: entry),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: entry.signOut,
            icon: const Icon(Icons.logout),
            label: Text(tr('Cerrar sesión', 'Sign out')),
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
                          Text(
                            tr('El último que usaste', 'The last one you used'),
                            style: text.bodySmall,
                          ),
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
  LocalText? _error;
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
      _error = name.isEmpty
          ? LocalText(
              'Escribe el nombre del bar',
              'Enter the name of the venue',
            )
          : null;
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
        title: LocalText(
          'No se ha podido crear el bar',
          'The venue could not be created',
        ),
        body: LocalText(
          'Revisa el nombre y vuelve a intentarlo.',
          'Check the name and try again.',
        ),
      );
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => EntryScaffold(
    title: tr('Crear un bar', 'Create a venue'),
    subtitle: tr(
      'Serás la persona encargada. Después podrás invitar al resto.',
      'You will be its manager. You can invite the others afterwards.',
    ),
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
          labelText: tr('Nombre del bar', 'Name of the venue'),
          helperText: tr(
            'Lo verán tus clientes en la carta. Podrás cambiarlo.',
            'Your customers will see it on the menu. You can change it later.',
          ),
          helperMaxLines: 3,
          errorText: _error?.shown,
          errorMaxLines: 3,
          counterText: '',
          prefixIcon: const Icon(Icons.storefront_outlined),
        ),
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _sending ? null : _submit,
        child: Text(
          _sending
              ? tr('Creando el bar…', 'Creating the venue…')
              : tr('Crear bar', 'Create venue'),
        ),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _sending ? null : () => widget.entry.showNewMerchant(false),
        style: linkButton,
        child: Text(tr('Volver', 'Back')),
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
            title: tr('Abriendo $name…', 'Opening $name…'),
            body: tr('Un momento.', 'One moment.'),
          ),
          final problem => MessageScreen(
            icon: problem is ApiUnavailable && !problem.reached
                ? Icons.wifi_off
                : Icons.cloud_off,
            title: tr('No podemos abrir $name', 'We cannot open $name'),
            body: problem is ApiUnavailable && !problem.reached
                ? tr(
                    'No hay conexión. Comprueba el wifi o los datos.',
                    'There is no connection. Check the wifi or the mobile data.',
                  )
                : tr(
                    'El servidor no responde. Inténtalo en un momento.',
                    'The server is not answering. Try again in a moment.',
                  ),
            action: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton(
                  onPressed: entry.retryEnter,
                  child: Text(tr('Reintentar', 'Try again')),
                ),
                OutlinedButton(
                  onPressed: entry.leave,
                  child: Text(tr('Elegir otro bar', 'Choose another venue')),
                ),
              ],
            ),
          ),
        },
      ),
    );
  }
}
