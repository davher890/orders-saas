import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../staff_session.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.session});

  final StaffSession session;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _sending = false;
  bool _showPassword = false;
  String? _emailError;
  String? _passwordError;
  ({Tone tone, IconData icon, String title, String body})? _notice;

  @override
  void initState() {
    super.initState();
    _notice = switch (widget.session.signOutReason) {
      SignOutReason.expired => (
        tone: Tone.info,
        icon: Icons.lock_clock,
        title: 'Tu sesión ha caducado',
        body: 'Entra otra vez para seguir.',
      ),
      SignOutReason.noAccess => _noAccess,
      SignOutReason.severalMerchants => _severalMerchants,
      null => null,
    };
  }

  static const _noAccess = (
    tone: Tone.waiting,
    icon: Icons.no_accounts_outlined,
    title: 'Tu cuenta no tiene acceso',
    body:
        'La cuenta existe, pero no figura como personal activo de ningún '
        'local. Habla con tu encargado.',
  );

  static const _severalMerchants = (
    tone: Tone.waiting,
    icon: Icons.store_outlined,
    title: 'Tu cuenta está en varios locales',
    body:
        'Todavía no se puede elegir local. Pide a tu encargado una cuenta solo '
        'para este.',
  );

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final email = _email.text.trim();
    setState(() {
      _emailError = email.contains('@') ? null : 'Escribe tu correo';
      _passwordError = _password.text.isEmpty ? 'Escribe tu contraseña' : null;
    });
    if (_emailError != null || _passwordError != null) return;
    setState(() {
      _sending = true;
      _notice = null;
    });
    try {
      await widget.session.signIn(email, _password.text);
      // Offers to save the password on the phone.
      TextInput.finishAutofillContext();
    } on ApiUnavailable catch (error) {
      _notice = switch (error) {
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
          body: 'No es tu contraseña. Inténtalo otra vez en un momento.',
        ),
      };
    } on ApiError catch (error) {
      _notice = switch (error.code) {
        'invalid_credentials' => (
          tone: Tone.danger,
          icon: Icons.error_outline,
          title: 'Correo o contraseña incorrectos',
          body: 'Revísalos y vuelve a intentarlo.',
        ),
        'not_staff' => _noAccess,
        'multiple_merchants' => _severalMerchants,
        _ => (
          tone: Tone.danger,
          icon: Icons.error_outline,
          title: 'No se ha podido entrar',
          body: 'Revisa el correo y vuelve a intentarlo.',
        ),
      };
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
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
                    const Heading.page('Pedidos'),
                    const SizedBox(height: 2),
                    Text('Acceso del personal', style: text.bodyLarge),
                    const SizedBox(height: 24),
                    if (_notice case final notice?) ...[
                      Notice(
                        tone: notice.tone,
                        icon: notice.icon,
                        title: notice.title,
                        body: notice.body,
                      ),
                      const SizedBox(height: 20),
                    ],
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => _passwordFocus.requestFocus(),
                      decoration: InputDecoration(
                        labelText: 'Correo',
                        errorText: _emailError,
                        prefixIcon: const Icon(Icons.mail_outline),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _password,
                      focusNode: _passwordFocus,
                      obscureText: !_showPassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        errorText: _passwordError,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                          tooltip: _showPassword
                              ? 'Ocultar contraseña'
                              : 'Mostrar contraseña',
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _sending ? null : _submit,
                      child: Text(_sending ? 'Entrando…' : 'Entrar'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Si has olvidado la contraseña, pídesela a tu encargado.',
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
