import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/language.dart';
import '../../shared/widgets.dart';
import '../entry.dart';
import 'entry_parts.dart';
import 'sign_in_page.dart';

/// The longest name of a person.
const maxPersonName = 60;

class SignUpPage extends StatelessWidget {
  const SignUpPage({super.key, required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) => EntryScaffold(
    title: tr('Crear cuenta', 'Create account'),
    subtitle: tr(
      'Con ella podrás crear tu bar o trabajar en el de otra persona.',
      'With it you can create your own venue or work at someone else’s.',
    ),
    children: [
      SignUpForm(entry: entry, onSignIn: () => entry.showSignUp(false)),
    ],
  );
}

/// Email, name and password. Once created, one is signed in.
class SignUpForm extends StatefulWidget {
  const SignUpForm({super.key, required this.entry, required this.onSignIn});

  final Entry entry;

  /// To use an account that already exists.
  final VoidCallback onSignIn;

  @override
  State<SignUpForm> createState() => _SignUpFormState();
}

class _SignUpFormState extends State<SignUpForm> {
  static final _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  late final _email = TextEditingController(text: widget.entry.email);
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _nameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _sending = false;

  /// From the first attempt on, the errors follow what is typed.
  bool _checking = false;
  String? _takenEmail;
  bool _weak = false;
  EntryNotice? _notice;

  /// What was sent when no answer came: the account may have been created.
  (String, String)? _uncertain;

  @override
  void initState() {
    super.initState();
    _email.addListener(() => widget.entry.email = _email.text.trim());
    for (final field in [_email, _name, _password]) {
      field.addListener(_onTyped);
    }
  }

  void _onTyped() {
    if (_checking || _takenEmail != null) setState(() {});
  }

  @override
  void dispose() {
    for (final field in [_email, _name, _password]) {
      field.dispose();
    }
    _nameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  String? get _emailError => _emailShape.hasMatch(_email.text.trim())
      ? null
      : tr(
          'Escribe un correo completo, como ana@ejemplo.com',
          'Enter a full email address, such as ana@example.com',
        );

  String? get _nameError => _name.text.trim().isEmpty
      ? tr('Escribe tu nombre', 'Enter your name')
      : null;

  String? get _passwordError {
    final password = _password.text;
    if (password.runes.length < 8) {
      return tr(
        'Necesita al menos 8 caracteres',
        'It needs at least 8 characters',
      );
    }
    // The limit is in bytes: an accent takes two, and an emoji four.
    if (utf8.encode(password).length > 72) {
      return tr('Es demasiado larga', 'It is too long');
    }
    return _weak
        ? tr(
            'Es demasiado fácil de adivinar. Prueba con otra.',
            'It is too easy to guess. Try another one.',
          )
        : null;
  }

  Future<void> _submit() async {
    if (_sending) return;
    _weak = false;
    final email = _email.text.trim();
    final password = _password.text;
    setState(() {
      _checking = true;
      _takenEmail = null;
      _notice = null;
    });
    if (_emailError != null || _nameError != null || _passwordError != null) {
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.entry.signUp(email, _name.text.trim(), password);
      TextInput.finishAutofillContext();
    } on ApiUnavailable catch (error) {
      _uncertain = (email, password);
      _notice = unavailableNotice(error);
    } on ApiError catch (error) {
      switch (error.code) {
        case 'email_taken':
          if (_uncertain == (email, password) && await _signIn()) return;
          _takenEmail = email;
        case 'weak_password':
          _weak = true;
        default:
          _notice = (
            tone: Tone.danger,
            icon: Icons.error_outline,
            title: LocalText(
              'No se ha podido crear la cuenta',
              'The account could not be created',
            ),
            body: LocalText(
              'Revisa los datos y vuelve a intentarlo.',
              'Check the details and try again.',
            ),
          );
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  /// The account may be the one that the previous attempt created.
  Future<bool> _signIn() async {
    try {
      await widget.entry.signIn(_email.text.trim(), _password.text);
      return true;
    } on Exception {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final taken = _takenEmail != null && _takenEmail == _email.text.trim();
    return Column(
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
        if (taken) ...[
          Notice(
            tone: Tone.info,
            icon: Icons.how_to_reg_outlined,
            title: tr(
              'Ese correo ya tiene cuenta',
              'That email already has an account',
            ),
            body: tr(
              'Entra con su contraseña. Si acabas de crearla aquí, es la '
                  'misma que has escrito. Si no, puede que la crearas en otra '
                  'aplicación nuestra: la cuenta es la misma.',
              'Sign in with its password. If you have just created it here, it is the one you typed. If not, you may have created it in another of our apps: the account is the same.',
            ),
            actions: [
              FilledButton(
                onPressed: widget.onSignIn,
                child: Text(
                  tr('Entrar con ese correo', 'Sign in with that email'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        EmailField(
          controller: _email,
          error: _checking ? _emailError : null,
          onSubmitted: _nameFocus.requestFocus,
        ),
        const SizedBox(height: 14),
        PersonNameField(
          controller: _name,
          focusNode: _nameFocus,
          error: _checking ? _nameError : null,
          onSubmitted: _passwordFocus.requestFocus,
        ),
        const SizedBox(height: 14),
        PasswordField(
          controller: _password,
          focusNode: _passwordFocus,
          isNew: true,
          error: _checking ? _passwordError : null,
          help: tr('Al menos 8 caracteres', 'At least 8 characters'),
          onSubmitted: _submit,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _sending ? null : _submit,
          child: Text(
            _sending
                ? tr('Creando la cuenta…', 'Creating the account…')
                : tr('Crear cuenta', 'Create account'),
          ),
        ),
        const SizedBox(height: 20),
        OtherWay(
          question: tr('¿Ya tienes cuenta?', 'Already have an account?'),
          action: tr('Entrar', 'Sign in'),
          onPressed: widget.onSignIn,
        ),
      ],
    );
  }
}

class PersonNameField extends StatelessWidget {
  const PersonNameField({
    super.key,
    required this.controller,
    required this.onSubmitted,
    this.focusNode,
    this.error,
  });

  final TextEditingController controller;
  final VoidCallback onSubmitted;
  final FocusNode? focusNode;
  final String? error;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.name],
    maxLength: maxPersonName,
    onSubmitted: (_) => onSubmitted(),
    decoration: InputDecoration(
      labelText: tr('Nombre de usuario', 'Username'),
      helperText: tr(
        'Es el que verán tus compañeros. Puede repetirse.',
        'It is what your colleagues will see. It does not have to be unique.',
      ),
      helperMaxLines: 3,
      errorText: error,
      errorMaxLines: 3,
      counterText: '',
      prefixIcon: const Icon(Icons.person_outline),
    ),
  );
}

/// For an account that has not said its name yet.
class NamePage extends StatefulWidget {
  const NamePage({super.key, required this.entry});

  final Entry entry;

  @override
  State<NamePage> createState() => _NamePageState();
}

class _NamePageState extends State<NamePage> {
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
          ? LocalText('Escribe tu nombre', 'Enter your name')
          : null;
      _notice = null;
      _sending = name.isNotEmpty;
    });
    if (name.isEmpty) return;
    try {
      await widget.entry.giveName(name);
    } on ApiUnavailable catch (error) {
      _notice = unavailableNotice(error);
    } on ApiError {
      _notice = (
        tone: Tone.danger,
        icon: Icons.error_outline,
        title: LocalText('No se ha podido guardar', 'It could not be saved'),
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
    title: tr('¿Cómo te llamas?', 'What is your name?'),
    subtitle: tr(
      'Ya has entrado. Solo falta tu nombre.',
      'You are signed in. We only need your name.',
    ),
    notice: _notice,
    children: [
      PersonNameField(
        controller: _name,
        error: _error?.shown,
        onSubmitted: _submit,
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _sending ? null : _submit,
        child: Text(
          _sending ? tr('Guardando…', 'Saving…') : tr('Continuar', 'Continue'),
        ),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _sending ? null : widget.entry.signOut,
        child: Text(tr('Cerrar sesión', 'Sign out')),
      ),
    ],
  );
}
