import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../device.dart';
import '../entry.dart';
import 'entry_parts.dart';
import 'paste_invitation.dart';

class SignInPage extends StatelessWidget {
  const SignInPage({super.key, required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) => EntryScaffold(
    title: 'Pedidos',
    subtitle: tr('Acceso del personal', 'Staff sign-in'),
    children: [
      SignInForm(entry: entry),
      const SizedBox(height: 20),
      OtherWay(
        question: tr('¿Es tu primera vez?', 'First time here?'),
        action: tr('Crear cuenta', 'Create account'),
        onPressed: () => entry.showSignUp(true),
      ),
      PasteInvitationButton(entry: entry),
      const SizedBox(height: 8),
      Text(
        // On an iPhone, the camera opens links in Safari, never in the app.
        entry.device.isIPhone &&
                entry.device.pushSupport != PushSupport.needsInstall
            ? tr(
                '¿No tienes correo? Pide a tu encargado o encargada un enlace para '
                    'entrar, cópialo sin abrirlo y pégalo en «Tengo una '
                    'invitación».',
                'No email address? Ask your manager for a sign-in link, copy it without opening it and paste it in “I have an invitation”.',
              )
            : tr(
                '¿No tienes correo? Pide a tu encargado o encargada un QR para '
                    'entrar y escanéalo con la cámara del móvil.',
                'No email address? Ask your manager for a sign-in QR code and scan it with the camera of your phone.',
              ),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: AppColors.inkSoft),
      ),
    ],
  );
}

/// Email and password. Once signed in, the app moves on by itself.
class SignInForm extends StatefulWidget {
  const SignInForm({super.key, required this.entry});

  final Entry entry;

  @override
  State<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<SignInForm> {
  late final _email = TextEditingController(text: widget.entry.email);
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _sending = false;
  LocalText? _emailError;
  LocalText? _passwordError;
  EntryNotice? _notice;

  @override
  void initState() {
    super.initState();
    _email.addListener(() => widget.entry.email = _email.text.trim());
    if (widget.entry.session.expired) {
      _notice = widget.entry.session.expiredKey
          ? (
              tone: Tone.info,
              icon: Icons.qr_code_2,
              title: LocalText(
                'Este móvil ya no tiene acceso',
                'This phone no longer has access',
              ),
              body: LocalText(
                'Para volver a entrar, pide otro QR a tu encargado o '
                    'encargada. No necesitas correo.',
                'To sign in again, ask your manager for another QR code. You do not need an email address.',
              ),
            )
          : (
              tone: Tone.info,
              icon: Icons.lock_clock,
              title: LocalText(
                'Tu sesión ha caducado',
                'Your session has expired',
              ),
              body: LocalText(
                'Entra otra vez para seguir.',
                'Sign in again to continue.',
              ),
            );
    }
  }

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
      _emailError = email.contains('@')
          ? null
          : LocalText('Escribe tu correo', 'Enter your email');
      _passwordError = _password.text.isEmpty
          ? LocalText('Escribe tu contraseña', 'Enter your password')
          : null;
    });
    if (_emailError != null || _passwordError != null) return;
    setState(() {
      _sending = true;
      _notice = null;
    });
    try {
      await widget.entry.signIn(email, _password.text);
      // Offers to save the password on the phone.
      TextInput.finishAutofillContext();
    } on ApiUnavailable catch (error) {
      _notice = unavailableNotice(error);
    } on ApiError catch (error) {
      _notice = error.code == 'invalid_credentials'
          ? (
              tone: Tone.danger,
              icon: Icons.error_outline,
              title: LocalText(
                'Correo o contraseña incorrectos',
                'Wrong email or password',
              ),
              body: LocalText(
                'Revísalos y vuelve a intentarlo.',
                'Check them and try again.',
              ),
            )
          : (
              tone: Tone.danger,
              icon: Icons.error_outline,
              title: LocalText(
                'No se ha podido entrar',
                'You could not be signed in',
              ),
              body: LocalText(
                'Revisa el correo y vuelve a intentarlo.',
                'Check the email and try again.',
              ),
            );
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_notice case final notice?) ...[
        Notice(
          tone: notice.tone,
          icon: notice.icon,
          title: notice.title.shown,
          body: notice.body.shown,
        ),
        const SizedBox(height: 20),
      ],
      EmailField(
        controller: _email,
        error: _emailError?.shown,
        onSubmitted: _passwordFocus.requestFocus,
      ),
      const SizedBox(height: 14),
      PasswordField(
        controller: _password,
        focusNode: _passwordFocus,
        error: _passwordError?.shown,
        onSubmitted: _submit,
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _sending ? null : _submit,
        child: Text(
          _sending ? tr('Entrando…', 'Signing in…') : tr('Entrar', 'Sign in'),
        ),
      ),
    ],
  );
}

/// A line of text and the button that goes with it.
class OtherWay extends StatelessWidget {
  const OtherWay({
    super.key,
    required this.question,
    required this.action,
    required this.onPressed,
  });

  final String question;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        question,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: AppColors.inkSoft),
      ),
      TextButton(onPressed: onPressed, style: linkButton, child: Text(action)),
    ],
  );
}
