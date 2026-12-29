import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../shared/currency.dart';
import '../../../shared/language.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/parts.dart';
import '../currency_names.dart';
import '../manager_controller.dart';

/// The currency of the venue. It says what changes with it before saving.
Future<void> editCurrency(
  BuildContext context,
  ManagerController manager,
  Currency current,
) => showDialog<void>(
  context: context,
  builder: (_) => _CurrencyDialog(manager: manager, current: current),
);

class _CurrencyDialog extends StatefulWidget {
  const _CurrencyDialog({required this.manager, required this.current});

  final ManagerController manager;
  final Currency current;

  @override
  State<_CurrencyDialog> createState() => _CurrencyDialogState();
}

class _CurrencyDialogState extends State<_CurrencyDialog> {
  late Currency _chosen = widget.current;

  /// Whether what the change means is on screen: until then, nothing is sent.
  bool _warned = false;

  /// Once sent, the venue may have it even if the answer was lost, so going back to
  /// the one of before has to be sent too.
  bool _sent = false;

  /// Runs while the warning has just appeared: the second tap of a double one, on the
  /// button that was there before, must not accept what nobody has read.
  Timer? _justWarned;

  final _content = GlobalKey();

  @override
  void dispose() {
    _justWarned?.cancel();
    super.dispose();
  }

  void _show({required bool warning}) {
    setState(() => _warned = warning);
    _justWarned?.cancel();
    _justWarned = warning ? Timer(SteadyTaps.pause, () {}) : null;
    // Each step is read from its title, however far down the other one was.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_content.currentContext case final content?) {
        Scrollable.maybeOf(content)?.position.jumpTo(0);
      }
    });
  }

  Future<bool> _send() async {
    final same = _chosen == widget.current;
    if (same && !_sent) return true;
    if (!same && !_warned) {
      _show(warning: true);
      return false;
    }
    if (_justWarned?.isActive ?? false) return false;
    _sent = true;
    await widget.manager.saveCurrency(_chosen);
    return true;
  }

  @override
  Widget build(BuildContext context) => SendDialog(
    title: _warned
        ? tr(
            '¿Cambiar a ${currencyInText(_chosen)}?',
            'Change to ${currencyInText(_chosen)}?',
          )
        : tr('Divisa', 'Currency'),
    yes: _warned
        ? tr('Cambiar la divisa', 'Change the currency')
        : _chosen == widget.current
        ? tr('Guardar', 'Save')
        : tr('Continuar', 'Continue'),
    busy: _warned ? tr('Cambiando…', 'Changing…') : tr('Guardando…', 'Saving…'),
    onSubmit: _send,
    onBack: _warned ? () => _show(warning: false) : null,
    builder: (context, _) => KeyedSubtree(
      key: _content,
      child: _warned
          ? _Warning(from: widget.current, to: _chosen)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    'Es la de la carta, las cuentas y las estadísticas de este '
                        'local. Para cambiarla, todas las mesas tienen que estar '
                        'cerradas.',
                    'It is the one used for the menu, the bills and the statistics of this venue. To change it, all the tables must be closed.',
                  ),
                ),
                const SizedBox(height: 16),
                for (final currency in Currency.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _Choice(
                      currency: currency,
                      chosen: currency == _chosen,
                      onTap: () => setState(() => _chosen = currency),
                    ),
                  ),
              ],
            ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.currency,
    required this.chosen,
    required this.onTap,
  });

  final Currency currency;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FocusRing(
      child: MergeSemantics(
        child: Semantics(
          checked: chosen,
          inMutuallyExclusiveGroup: true,
          child: Material(
            color: chosen ? AppColors.selected : AppColors.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius),
              side: BorderSide(
                color: chosen ? AppColors.ink : AppColors.outline,
                width: chosen ? 2 : 1.5,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSizes.touch),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        chosen
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          currencyName(currency),
                          style: text.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(currency.symbol, style: text.titleLarge),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.from, required this.to});

  final Currency from;
  final Currency to;

  @override
  Widget build(BuildContext context) {
    // The same symbol twice would seem to say that nothing changes.
    final withCode = from.symbol == to.symbol;
    final sample = from.wholeOnly ? 350000 : 350;
    final before = from.format(sample, withCode: withCode);
    final after = to.format(sample, withCode: withCode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Notice(
          tone: Tone.waiting,
          icon: Icons.warning_amber,
          title: tr('Los precios no se convierten', 'Prices are not converted'),
          body: tr(
            'Se queda el mismo número: $before pasa a ser $after. Revisa '
                'toda la carta antes de volver a recibir pedidos. Mientras, usa '
                '«Pausar pedidos», el icono de pausa de arriba.',
            'The number stays the same: $before becomes $after. Check the whole menu before taking orders again. Meanwhile, use “Pause orders”, the pause icon at the top.',
          ),
        ),
        const SizedBox(height: 14),
        if (to.wholeOnly && !from.wholeOnly) ...[
          Text(
            tr(
              'En ${to.code} los precios van sin decimales. Tendrás que corregir '
                  'los que los tengan.',
              'Prices in ${to.code} have no decimals. You will have to correct those that do.',
            ),
          ),
          const SizedBox(height: 10),
        ],
        Text(
          tr(
            'El historial y las estadísticas de los días pasados también se verán '
                'en la nueva divisa, sin convertir.',
            'The history and the statistics of past days will also be shown in the new currency, without converting them.',
          ),
        ),
      ],
    );
  }
}
