import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum AuthFailure {
  invalid,
  duplicate,
  weak,
  network,
  unknown;

  String get message => switch (this) {
    invalid => 'Correo o contraseña incorrectos.',
    duplicate => 'El correo ya está registrado.',
    weak => 'La contraseña debe tener al menos seis caracteres.',
    network => 'No hay conexión. Intenta otra vez.',
    unknown => 'La operación no pudo completarse.',
  };
}

class AuthUser {
  const AuthUser(this.uid, this.email, [this.displayName]);
  final String uid, email;
  final String? displayName;
  String get name => displayName ?? email;
}

abstract interface class AuthRepository {
  Stream<AuthUser?> watch();
  Future<void> signIn(String email, String password);
  Future<void> register(String email, String password);
  Future<void> signOut();
  Future<void> reset(String email);
  Future<void> updateDisplayName(String name);
}

class LocalAuth implements AuthRepository {
  final _changes = StreamController<AuthUser?>.broadcast();
  final _accounts = <String, (AuthUser, String)>{};
  AuthUser? _user;
  int _id = 0;

  @override
  Stream<AuthUser?> watch() async* {
    yield _user;
    yield* _changes.stream;
  }

  @override
  Future<void> register(String email, String password) async {
    if (_accounts.containsKey(email)) throw AuthFailure.duplicate;
    if (password.length < 6) throw AuthFailure.weak;
    final user = AuthUser((++_id).toString(), email);
    _accounts[email] = (user, password);
    _emit(user);
  }

  @override
  Future<void> signIn(String email, String password) async {
    final account = _accounts[email];
    if (account == null || account.$2 != password) throw AuthFailure.invalid;
    _emit(account.$1);
  }

  @override
  Future<void> signOut() async => _emit(null);

  @override
  Future<void> reset(String email) async {}

  @override
  Future<void> updateDisplayName(String name) async {
    final user = _user;
    if (user == null) throw AuthFailure.invalid;
    final newUser = AuthUser(
      user.uid,
      user.email,
      name.trim().isEmpty ? null : name.trim(),
    );
    _accounts[user.email] = (newUser, _accounts[user.email]!.$2);
    _emit(newUser);
  }

  void expire() => _emit(null);

  void _emit(AuthUser? user) {
    _user = user;
    _changes.add(user);
  }

  Future<void> close() => _changes.close();
}

class FirebaseSessionRepository implements AuthRepository {
  FirebaseSessionRepository(this.auth);
  final FirebaseAuth auth;

  @override
  Stream<AuthUser?> watch() => auth.userChanges().map(
    (u) => u == null ? null : AuthUser(u.uid, u.email ?? '', u.displayName),
  );

  Future<void> _call(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      throw switch (error.code) {
        'invalid-credential' ||
        'invalid-email' ||
        'wrong-password' ||
        'user-not-found' ||
        'user-disabled' => AuthFailure.invalid,
        'email-already-in-use' => AuthFailure.duplicate,
        'weak-password' => AuthFailure.weak,
        'network-request-failed' => AuthFailure.network,
        _ => AuthFailure.unknown,
      };
    }
  }

  @override
  Future<void> signIn(String email, String password) => _call(() async {
    await auth.signInWithEmailAndPassword(email: email, password: password);
  });

  @override
  Future<void> register(String email, String password) => _call(() async {
    await auth.createUserWithEmailAndPassword(email: email, password: password);
  });

  @override
  Future<void> signOut() => _call(auth.signOut);

  @override
  Future<void> reset(String email) => _call(() async {
    try {
      await auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found') rethrow;
    }
  });

  @override
  Future<void> updateDisplayName(String name) => _call(() async {
    final user = auth.currentUser;
    if (user == null) throw AuthFailure.invalid;
    final trimmed = name.trim();
    await user.updateDisplayName(trimmed.isEmpty ? null : trimmed);
    await user.reload();
  });
}

enum SessionPhase { checking, guest, authenticated }

enum AuthAction { login, register, logout, reset, rename }

class AuthState {
  const AuthState(this.phase, {this.user, this.message, this.busy = false});
  final SessionPhase phase;
  final AuthUser? user;
  final String? message;
  final bool busy;
}

sealed class AuthEvent {}

class SessionSeen extends AuthEvent {
  SessionSeen(this.user);
  final AuthUser? user;
}

class SessionFailed extends AuthEvent {}

class AuthRequested extends AuthEvent {
  AuthRequested(this.action, {this.email = '', this.value = ''});
  final AuthAction action;
  final String email, value;
}

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc(this.repository) : super(const AuthState(SessionPhase.checking)) {
    on<SessionSeen>(_observe);
    on<SessionFailed>(
      (_, emit) => emit(
        const AuthState(
          SessionPhase.guest,
          message: 'No se pudo verificar la sesión.',
        ),
      ),
    );
    on<AuthRequested>(_request);
    _subscription = repository.watch().listen(
      (user) => add(SessionSeen(user)),
      onError: (Object _) => add(SessionFailed()),
    );
  }

  final AuthRepository repository;
  late final StreamSubscription<AuthUser?> _subscription;
  bool _leaving = false;
  bool _busy = false;

  void _observe(SessionSeen event, Emitter<AuthState> emit) {
    final user = event.user;
    final message = user == null && state.user != null
        ? (_leaving ? 'Se cerró la sesión.' : 'La sesión expiró.')
        : null;
    if (user == null) _leaving = false;
    emit(
      AuthState(
        user == null ? SessionPhase.guest : SessionPhase.authenticated,
        user: user,
        message: message,
      ),
    );
  }

  Future<void> _request(AuthRequested event, Emitter<AuthState> emit) async {
    if (_busy) return;
    _busy = true;
    emit(AuthState(state.phase, user: state.user, busy: true));
    String? message;
    try {
      switch (event.action) {
        case AuthAction.login:
          await repository.signIn(event.email, event.value);
        case AuthAction.register:
          await repository.register(event.email, event.value);
        case AuthAction.logout:
          _leaving = true;
          await repository.signOut();
        case AuthAction.reset:
          await repository.reset(event.email);
          message = 'Si el correo está registrado, recibirás un enlace.';
        case AuthAction.rename:
          await repository.updateDisplayName(event.value);
      }
    } on AuthFailure catch (error) {
      _leaving = false;
      message = error.message;
    } finally {
      _busy = false;
    }
    if (state.busy || message != null) {
      emit(
        AuthState(
          state.phase,
          user: state.user,
          message: message ?? state.message,
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    await super.close();
  }
}

String? emailError(String? value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((value ?? '').trim())
    ? null
    : 'Ingresa un correo válido.';

class AuthForm extends StatefulWidget {
  const AuthForm({super.key, required this.register, required this.toggle});
  final bool register;
  final VoidCallback toggle;
  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final emailField = GlobalKey<FormFieldState<String>>();
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AuthBloc>().state;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.register ? 'Crear cuenta' : 'Iniciar sesión'),
      ),
      body: Center(
        child: SizedBox(
          width: 420,
          child: Form(
            key: form,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                TextFormField(
                  key: emailField,
                  controller: email,
                  validator: emailError,
                  decoration: const InputDecoration(labelText: 'Correo'),
                ),
                TextFormField(
                  controller: password,
                  obscureText: true,
                  validator: (v) =>
                      (v?.length ?? 0) < 6 ? 'Mínimo seis caracteres.' : null,
                  decoration: const InputDecoration(labelText: 'Contraseña'),
                ),
                if (widget.register)
                  TextFormField(
                    controller: confirmation,
                    obscureText: true,
                    validator: (v) => v != password.text
                        ? 'Las contraseñas no coinciden.'
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Confirmar contraseña',
                    ),
                  ),
                if (state.message != null) Text(state.message!),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: state.busy
                      ? null
                      : () {
                          if (!form.currentState!.validate()) return;
                          context.read<AuthBloc>().add(
                            AuthRequested(
                              widget.register
                                  ? AuthAction.register
                                  : AuthAction.login,
                              email: email.text.trim().toLowerCase(),
                              value: password.text,
                            ),
                          );
                        },
                  child: Text(widget.register ? 'Registrar' : 'Ingresar'),
                ),
                TextButton(
                  onPressed: widget.toggle,
                  child: Text(
                    widget.register ? 'Volver al acceso' : 'Crear cuenta',
                  ),
                ),
                if (!widget.register)
                  TextButton(
                    onPressed: state.busy
                        ? null
                        : () {
                            if (emailField.currentState!.validate()) {
                              context.read<AuthBloc>().add(
                                AuthRequested(
                                  AuthAction.reset,
                                  email: email.text.trim().toLowerCase(),
                                ),
                              );
                            }
                          },
                    child: const Text('¿Olvidaste tu contraseña?'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final name = TextEditingController();
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AuthBloc>().state;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(state.user?.name ?? ''),
          Text(state.user?.email ?? ''),
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Nombre para mostrar'),
          ),
          FilledButton(
            onPressed: () => context.read<AuthBloc>().add(
              AuthRequested(AuthAction.rename, value: name.text),
            ),
            child: const Text('Guardar nombre'),
          ),
          TextButton(
            onPressed: () =>
                context.read<AuthBloc>().add(AuthRequested(AuthAction.logout)),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
  }
}
