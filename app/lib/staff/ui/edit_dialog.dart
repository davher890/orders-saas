import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../manager/manager_controller.dart';
import 'parts.dart';

/// A dialog that sends something. It stays open until it has arrived, cannot send it
/// twice at a time, and says inside what went wrong. Pops with true once done.
class SendDialog extends StatefulWidget {
  const SendDialog({
    super.key,
    required this.title,
    required this.yes,
    required this.busy,
    required this.onSubmit,
    required this.builder,
    this.onBack,
    this.danger = false,
    this.wide = false,
  });

  final String title;

  /// `Guardar` and `Guardando…`
  final String yes;
  final String busy;
  final bool danger;

  /// For lists, which need more room than a field.
  final bool wide;

  /// Returns whether it is done. [ApiUnavailable] and [ApiError] are explained here.
  final Future<bool> Function() onSubmit;
  final Widget Function(BuildContext context, VoidCallback submit) builder;

  /// In a dialog with steps, returns to the one before. «Volver», Escape, the back
  /// button of the phone and a tap outside do this instead of closing it.
  final VoidCallback? onBack;

  @override
  State<SendDialog> createState() => _SendDialogState();
}

class _SendDialogState extends State<SendDialog> {
  bool _sending = false;
  Exception? _problem;
  final _problemKey = GlobalKey();

  /// Runs just after going back a step: the second tap of a double one on «Volver»
  /// must not close the dialog too.
  Timer? _justBack;

  @override
  void dispose() {
    _justBack?.cancel();
    super.dispose();
  }

  void _back() {
    if (_sending) return;
    if (widget.onBack case final onBack?) {
      _justBack?.cancel();
      _justBack = Timer(SteadyTaps.pause, () {});
      // What went wrong was about the step that is left.
      setState(() => _problem = null);
      return onBack();
    }
    if (_justBack?.isActive ?? false) return;
    Navigator.pop(context, false);
  }

  Future<void> _submit() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _problem = null;
    });
    var done = false;
    try {
      done = await widget.onSubmit();
    } on Exception catch (error) {
      _problem = error;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (done) return Navigator.pop(context, true);
    if (_problem != null) _showProblem();
  }

  /// In a long dialog it is below what fits, and it would seem that nothing happened.
  void _showProblem() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_problemKey.currentContext case final problem?) {
      Scrollable.ensureVisible(
        problem,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(problem)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending && widget.onBack == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _back();
    },
    child: AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      insetPadding: const EdgeInsets.all(16),
      title: Text(widget.title),
      content: SizedBox(
        width: widget.wide ? 560 : 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.builder(context, _submit),
            if (_problem case final problem?) ...[
              const SizedBox(height: 16),
              ManagerProblem(problem, key: _problemKey),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _sending ? null : _back,
          child: Text(tr('Volver', 'Back')),
        ),
        FilledButton(
          onPressed: _sending ? null : _submit,
          style: widget.danger ? dangerButton : null,
          child: Text(
            _sending
                ? widget.busy
                : _problem is ApiUnavailable
                ? tr('Reintentar', 'Try again')
                : widget.yes,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );
}

/// Like [ProblemNotice], with the errors of the panel.
class ManagerProblem extends StatelessWidget {
  const ManagerProblem(this.problem, {super.key});

  final Exception problem;

  @override
  Widget build(BuildContext context) {
    final problem = this.problem;
    if (problem is! ApiError) return ProblemNotice(problem);
    final text = ManagerController.refusalText(problem);
    return Notice(
      tone: text == null ? Tone.danger : Tone.info,
      icon: text == null ? Icons.error_outline : Icons.info_outline,
      title:
          text?.title.shown ??
          tr('No se ha podido hacer', 'It could not be done'),
      body:
          text?.body.shown ??
          tr(
            'Comprueba cómo está ahora e inténtalo otra vez.',
            'Check how it is now and try again.',
          ),
    );
  }
}

/// Asks for a name and sends it. [send] returns what is wrong with it, or null.
Future<bool> editName(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? help,
  String? yes,
  String? busy,
  required int maxLength,
  required Future<String?> Function(String name) send,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _NameDialog(
        title: title,
        label: label,
        initial: initial,
        help: help,
        yes: yes ?? tr('Guardar', 'Save'),
        busy: busy ?? tr('Guardando…', 'Saving…'),
        maxLength: maxLength,
        send: send,
      ),
    ) ??
    false;

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.help,
    required this.yes,
    required this.busy,
    required this.maxLength,
    required this.send,
  });

  final String title;
  final String label;
  final String initial;
  final String? help;
  final String yes;
  final String busy;
  final int maxLength;
  final Future<String?> Function(String name) send;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<bool> _send() async {
    final name = _name.text.trim();
    setState(
      () => _error = name.isEmpty
          ? tr('Escribe un nombre', 'Enter a name')
          : null,
    );
    if (name.isEmpty) return false;
    final error = await widget.send(name);
    if (mounted) setState(() => _error = error);
    return error == null;
  }

  @override
  Widget build(BuildContext context) => SendDialog(
    title: widget.title,
    yes: widget.yes,
    busy: widget.busy,
    onSubmit: _send,
    builder: (context, submit) => Padding(
      // The label of the field goes above its border.
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        controller: _name,
        autofocus: true,
        maxLength: widget.maxLength,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(),
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.help,
          helperMaxLines: 4,
          errorText: _error,
          errorMaxLines: 3,
          counterText: '',
        ),
      ),
    ),
  );
}
