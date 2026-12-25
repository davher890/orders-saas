import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/widgets.dart';

typedef EntryNotice = ({Tone tone, IconData icon, String title, String body});

/// The narrow column of the screens before a venue.
class EntryScaffold extends StatelessWidget {
  const EntryScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.notice,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final EntryNotice? notice;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Heading.page(title),
                  if (subtitle case final subtitle?) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (notice case final notice?) ...[
                    Notice(
                      tone: notice.tone,
                      icon: notice.icon,
                      title: notice.title,
                      body: notice.body,
                    ),
                    const SizedBox(height: 20),
                  ],
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Why there was no answer to something sent from these screens.
EntryNotice unavailableNotice(ApiUnavailable error) => switch (error) {
  ApiUnavailable(status: 429) => (
    tone: Tone.waiting,
    icon: Icons.timer_outlined,
    title: 'Demasiados intentos',
    body: 'Espera un minuto antes de volver a probar.',
  ),
  ApiUnavailable(reached: false) => (
    tone: Tone.waiting,
    icon: Icons.wifi_off,
    title: 'Sin conexión',
    body: 'Comprueba el wifi o los datos y vuelve a intentarlo.',
  ),
  _ => (
    tone: Tone.waiting,
    icon: Icons.cloud_off,
    title: 'El servidor no responde',
    body: 'Inténtalo otra vez en un momento.',
  ),
};

class EmailField extends StatelessWidget {
  const EmailField({
    super.key,
    required this.controller,
    this.error,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? error;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: TextInputType.emailAddress,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.username, AutofillHints.email],
    autocorrect: false,
    enableSuggestions: false,
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    decoration: InputDecoration(
      labelText: 'Correo',
      errorText: error,
      errorMaxLines: 3,
      prefixIcon: const Icon(Icons.mail_outline),
    ),
  );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    this.isNew = false,
    this.error,
    this.help,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSubmitted;

  /// Offers to make one up, instead of filling in the saved one.
  final bool isNew;
  final String? error;
  final String? help;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    focusNode: widget.focusNode,
    obscureText: !_visible,
    textInputAction: TextInputAction.done,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    autocorrect: false,
    enableSuggestions: false,
    onSubmitted: (_) => widget.onSubmitted(),
    decoration: InputDecoration(
      labelText: 'Contraseña',
      errorText: widget.error,
      errorMaxLines: 3,
      helperText: widget.help,
      helperMaxLines: 3,
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: IconButton(
        onPressed: () => setState(() => _visible = !_visible),
        tooltip: _visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
        icon: Icon(
          _visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    ),
  );
}
