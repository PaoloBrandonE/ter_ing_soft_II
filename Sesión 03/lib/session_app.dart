import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'auth.dart';
import 'wallet.dart';
import 'movement_form.dart';

class SessionApp extends StatelessWidget {
  const SessionApp({super.key, required this.auth, required this.wallet});
  final AuthRepository auth;
  final WalletRepository Function() wallet;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => AuthBloc(auth),
    child: MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: AuthGate(wallet: wallet),
    ),
  );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.wallet});
  final WalletRepository Function() wallet;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool registration = false;
  WalletRepository? repository;
  String? uid;

  @override
  Widget build(BuildContext context) => BlocConsumer<AuthBloc, AuthState>(
    listenWhen: (_, state) => state.message == 'La sesión expiró.',
    listener: (context, state) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(state.message!),
        action: SnackBarAction(
          label: 'Volver a iniciar sesión',
          onPressed: () => setState(() => registration = false),
        ),
      ),
    ),
    builder: (context, state) {
      if (state.phase == SessionPhase.checking) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (state.user == null) {
        repository = null;
        uid = null;
        return AuthForm(
          key: ValueKey(registration),
          register: registration,
          toggle: () => setState(() => registration = !registration),
        );
      }
      if (uid != state.user!.uid) {
        uid = state.user!.uid;
        repository = widget.wallet();
      }
      return WalletLanding(repository: repository!, user: state.user!);
    },
  );
}

class WalletLanding extends StatefulWidget {
  const WalletLanding({
    super.key,
    required this.repository,
    required this.user,
  });
  final WalletRepository repository;
  final AuthUser user;
  @override
  State<WalletLanding> createState() => _WalletLandingState();
}

class _WalletLandingState extends State<WalletLanding> {
  late final stream = widget.repository.watchSummary();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.user.name),
      leading: Center(
        child: CircleAvatar(
          child: Text(
            widget.user.name.isEmpty ? '?' : widget.user.name[0].toUpperCase(),
          ),
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.person),
          tooltip: 'Perfil',
          onPressed: () {
            final bloc = context.read<AuthBloc>();
            Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => BlocProvider.value(
                  value: bloc,
                  child: BlocListener<AuthBloc, AuthState>(
                    listenWhen: (old, next) =>
                        old.user != null && next.user == null,
                    listener: (context, _) => Navigator.of(context).maybePop(),
                    child: const ProfilePage(),
                  ),
                ),
              ),
            );
          },
        ),
        TextButton(
          onPressed: () =>
              context.read<AuthBloc>().add(AuthRequested(AuthAction.logout)),
          child: const Text('Cerrar sesión'),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton(
      onPressed: () => addMovement(context, widget.repository),
      tooltip: 'Nuevo movimiento',
      child: const Icon(Icons.add),
    ),
    body: StreamBuilder<WalletSummary>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return const Center(child: Text('Error al leer la billetera'));
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        return Center(
          child: Text('Saldo S/ ${snapshot.data!.balance.toStringAsFixed(2)}'),
        );
      },
    ),
  );
}
