import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'wallet.dart';
import 'weather.dart';
import 'dashboard.dart';
import 'wallet_firestore.dart';

const session = 6;
const useEmulators = bool.fromEnvironment('WALLET_EMULATORS');
const useFirebase = bool.fromEnvironment('WALLET_FIREBASE');

const firebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
  appId: "1:109517112904:web:2a589138a4eb4ac3487a7d",
  messagingSenderId: "109517112904",
  projectId: "desrrlloguia5",
  authDomain: "desrrlloguia5.firebaseapp.com",
  storageBucket: "desrrlloguia5.firebasestorage.app",
  measurementId: "G-2BKS7GCB14",
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!useEmulators && !useFirebase) {
    runApp(WalletApp(repository: InMemoryWalletRepository()));
    return;
  }
  await Firebase.initializeApp(
    options: useEmulators
        ? const FirebaseOptions(
            apiKey: 'fake-api-key',
            appId: '1:123456789:web:0000000000000000000000',
            messagingSenderId: '123456789',
            projectId: 'demo-wallet',
          )
        : firebaseOptions,
  );
  final auth = FirebaseAuth.instance;
  final db = FirebaseFirestore.instance;
  if (useEmulators) {
    await auth.useAuthEmulator('127.0.0.1', 9099);
    db.useFirestoreEmulator('127.0.0.1', 8080);
  }
  runApp(
    WalletApp(auth: auth, repository: FirestoreWalletRepository(db, auth)),
  );
}

// Sesión 6, pasos 4 y 5. Eventos y lectura reactiva.
sealed class MovementsEvent {}

class MovementsStarted extends MovementsEvent {}

class MovementAdded extends MovementsEvent {
  MovementAdded(this.movement);
  final Movement movement;
}

class MovementUpdated extends MovementsEvent {
  MovementUpdated(this.movement);
  final Movement movement;
}

class MovementRemoved extends MovementsEvent {
  MovementRemoved(this.id);
  final String id;
}

class MovementRestored extends MovementsEvent {
  MovementRestored(this.id);
  final String id;
}

enum Phase { loading, ready, failure }

class MovementsState {
  MovementsState(
    this.phase,
    this.summary, {
    this.message,
    this.syncing = false,
  });
  final Phase phase;
  final WalletSummary summary;
  final String? message;
  final bool syncing;
}

class MovementsBloc extends Bloc<MovementsEvent, MovementsState> {
  MovementsBloc(this.repository)
    : super(MovementsState(Phase.loading, WalletSummary([]))) {
    on<MovementsStarted>(_watch);
    on<MovementAdded>(
      (e, emit) => _write(emit, () => repository.addMovement(e.movement)),
    );
    on<MovementUpdated>(
      (e, emit) => _write(
        emit,
        () => repository.updateMovement(e.movement),
        optimistic: e.movement,
      ),
    );
    on<MovementRemoved>(
      (e, emit) => _write(emit, () => repository.softDelete(e.id)),
    );
    on<MovementRestored>(
      (e, emit) => _write(emit, () => repository.restore(e.id)),
    );
  }

  final WalletRepository repository;
  bool _writing = false;
  bool _watching = false;
  WalletSummary? _confirmed;

  Future<void> _watch(MovementsStarted _, Emitter<MovementsState> emit) async {
    if (_watching) return;
    _watching = true;
    emit(MovementsState(Phase.loading, state.summary));
    try {
      await emit.forEach(
        repository.watchSummary(),
        onData: (summary) {
          _confirmed = summary;
          if (_writing) return state;
          return MovementsState(Phase.ready, summary);
        },
      );
    } catch (error) {
      if (!emit.isDone) {
        emit(
          MovementsState(
            Phase.failure,
            state.summary,
            message: 'Error de lectura: $error',
          ),
        );
      }
    } finally {
      _watching = false;
    }
  }

  // Sesión 6, reto 1. Cambio optimista y reversión.
  Future<void> _write(
    Emitter<MovementsState> emit,
    Future<void> Function() save, {
    Movement? optimistic,
  }) async {
    if (_writing) return;
    _writing = true;
    final previous = _confirmed ?? state.summary;
    final visible = optimistic == null
        ? previous
        : WalletSummary(
            previous.all.map((m) => m.id == optimistic.id ? optimistic : m),
          );
    emit(MovementsState(Phase.ready, visible, syncing: true));
    try {
      await save();
      emit(MovementsState(Phase.ready, _confirmed ?? previous));
    } catch (error) {
      emit(
        MovementsState(
          Phase.failure,
          _confirmed ?? previous,
          message: 'Error al guardar: $error',
        ),
      );
    } finally {
      _writing = false;
    }
  }
}

// Inyección del repositorio y tema Material 3.
class WalletTheme extends Cubit<ThemeMode> {
  WalletTheme() : super(ThemeMode.light);
  void toggle() =>
      emit(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
}

class WalletApp extends StatelessWidget {
  const WalletApp({super.key, required this.repository, this.auth});
  final WalletRepository repository;
  final FirebaseAuth? auth;

  Widget _wallet() => RepositoryProvider<WalletRepository>.value(
    value: repository,
    child: BlocProvider(
      create: (_) => MovementsBloc(repository)..add(MovementsStarted()),
      child: const WalletHome(),
    ),
  );

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => WalletTheme(),
    child: BlocBuilder<WalletTheme, ThemeMode>(
      builder: (context, mode) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Wallet UNSAAC',
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        darkTheme: ThemeData(
          colorSchemeSeed: Colors.indigo,
          brightness: Brightness.dark,
          useMaterial3: true,
        ),
        themeMode: mode,
        home: auth == null
            ? _wallet()
            : StreamBuilder<User?>(
                stream: auth!.authStateChanges(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.data == null) return SignIn(auth: auth!);
                  return KeyedSubtree(
                    key: ValueKey(snapshot.data!.uid),
                    child: _wallet(),
                  );
                },
              ),
      ),
    ),
  );
}

class SignIn extends StatefulWidget {
  const SignIn({super.key, required this.auth});
  final FirebaseAuth auth;
  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final email = TextEditingController();
  final password = TextEditingController();
  String? error;
  bool busy = false;

  Future<void> submit(bool register) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (register) {
        await widget.auth.createUserWithEmailAndPassword(
          email: email.text.trim(),
          password: password.text,
        );
      } else {
        await widget.auth.signInWithEmailAndPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => error = e.code);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Wallet UNSAAC')),
    body: Center(
      child: SizedBox(
        width: 380,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            TextField(
              controller: email,
              decoration: const InputDecoration(labelText: 'Correo'),
            ),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Contraseña'),
            ),
            FilledButton(
              onPressed: busy ? null : () => submit(false),
              child: const Text('Ingresar'),
            ),
            TextButton(
              onPressed: busy ? null : () => submit(true),
              child: const Text('Crear cuenta'),
            ),
            if (error != null) Text(error!),
          ],
        ),
      ),
    ),
  );
}

AppBar walletBar(BuildContext context) => AppBar(
  title: const Text('Wallet UNSAAC'),
  actions: [
    IconButton(
      tooltip: 'Cambiar tema',
      icon: const Icon(Icons.contrast),
      onPressed: () {
        context.read<WalletTheme>().toggle();
      },
    ),
    if (context.read<WalletRepository>() is FirestoreWalletRepository)
      IconButton(
        tooltip: 'Cerrar sesión',
        icon: const Icon(Icons.logout),
        onPressed: FirebaseAuth.instance.signOut,
      ),
  ],
);

// Sesión 6, pasos 6 a 12 y retos 2 y 3.
class WalletHome extends StatefulWidget {
  const WalletHome({super.key});
  @override
  State<WalletHome> createState() => _WalletHomeState();
}

class _WalletHomeState extends State<WalletHome> {
  String search = '';
  int selectedPage = 0;
  MovementType? type;

  Future<void> edit([Movement? initial]) async {
    final bloc = context.read<MovementsBloc>();
    final value = await showMovementForm(context, initial);
    if (!mounted || value == null || bloc.isClosed) return;
    bloc.add(initial == null ? MovementAdded(value) : MovementUpdated(value));
  }

  Future<void> remove(Movement item) async {
    final bloc = context.read<MovementsBloc>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminar ${item.title}'),
        content: const Text(
          'El movimiento pasará a la papelera y podrá restaurarse.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true && !bloc.isClosed)
      bloc.add(MovementRemoved(item.id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: walletBar(context),
    bottomNavigationBar: NavigationBar(
      selectedIndex: selectedPage,
      onDestinationSelected: (value) => setState(() => selectedPage = value),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.wallet), label: 'Billetera'),
        NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Panel'),
        NavigationDestination(icon: Icon(Icons.cloud), label: 'Clima'),
      ],
    ),
    body: selectedPage == 1
        ? DashboardPage(repository: context.read<WalletRepository>())
        : selectedPage == 2
        ? const RemotePanel()
        : BlocConsumer<MovementsBloc, MovementsState>(
            listenWhen: (_, state) => state.message != null,
            listener: (context, state) => ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(state.message!))),
            builder: (context, state) {
              if (state.phase == Phase.loading)
                return const Center(child: CircularProgressIndicator());
              if (state.phase == Phase.failure && state.summary.all.isEmpty) {
                return Center(
                  child: FilledButton(
                    onPressed: () =>
                        context.read<MovementsBloc>().add(MovementsStarted()),
                    child: const Text('Reintentar'),
                  ),
                );
              }
              final visible = state.summary.active
                  .where(
                    (m) =>
                        (type == null || m.type == type) &&
                        (m.title.toLowerCase().contains(search) ||
                            m.category.toLowerCase().contains(search)),
                  )
                  .toList();
              return Column(
                children: [
                  if (state.syncing)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Sincronizando',
                    ),
                  BlocSelector<MovementsBloc, MovementsState, double>(
                    selector: (state) => state.summary.balance,
                    builder: (_, balance) => ListTile(
                      title: Text('Saldo S/ ${balance.toStringAsFixed(2)}'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Buscar por título o categoría',
                      ),
                      onChanged: (value) =>
                          setState(() => search = value.trim().toLowerCase()),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final value in MovementType.values)
                        ChoiceChip(
                          label: Text(
                            value == MovementType.income ? 'Ingreso' : 'Egreso',
                          ),
                          selected: value == type,
                          onSelected: (selected) =>
                              setState(() => type = selected ? value : null),
                        ),
                      TextButton(
                        onPressed: state.syncing
                            ? null
                            : () {
                                final bloc = context.read<MovementsBloc>();
                                Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider.value(
                                      value: bloc,
                                      child: const TrashPage(),
                                    ),
                                  ),
                                );
                              },
                        child: const Text('Papelera'),
                      ),
                      FilledButton(
                        onPressed: state.syncing ? null : edit,
                        child: const Text('Nuevo movimiento'),
                      ),
                    ],
                  ),
                  Expanded(
                    child: visible.isEmpty
                        ? Center(
                            child: Text(
                              state.summary.active.isEmpty
                                  ? 'Sin movimientos'
                                  : 'Sin coincidencias',
                            ),
                          )
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (context, i) {
                              final m = visible[i];
                              return ListTile(
                                key: ValueKey(m.id),
                                title: Text(m.title),
                                subtitle: Text(
                                  '${m.category} · S/ ${m.amount.toStringAsFixed(2)}',
                                ),
                                trailing: Wrap(
                                  children: [
                                    IconButton(
                                      tooltip: 'Editar',
                                      icon: const Icon(Icons.edit_outlined),
                                      onPressed: state.syncing
                                          ? null
                                          : () => edit(m),
                                    ),
                                    IconButton(
                                      tooltip: 'Eliminar',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: state.syncing
                                          ? null
                                          : () => remove(m),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
  );
}

class TrashPage extends StatelessWidget {
  const TrashPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Papelera')),
    body: BlocBuilder<MovementsBloc, MovementsState>(
      builder: (context, state) {
        final items = state.summary.trash;
        if (items.isEmpty) return const Center(child: Text('Papelera vacía'));
        return ListView.builder(
          itemCount: items.length,
          itemBuilder: (context, i) {
            final m = items[i];
            return ListTile(
              key: ValueKey(m.id),
              title: Text(m.title),
              trailing: TextButton(
                onPressed: state.syncing
                    ? null
                    : () => context.read<MovementsBloc>().add(
                        MovementRestored(m.id),
                      ),
                child: const Text('Restaurar'),
              ),
            );
          },
        );
      },
    ),
  );
}

Future<Movement?> showMovementForm(BuildContext context, [Movement? initial]) =>
    showModalBottomSheet<Movement>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MovementForm(initial: initial),
    );

class MovementForm extends StatefulWidget {
  const MovementForm({super.key, this.initial});
  final Movement? initial;
  @override
  State<MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<MovementForm> {
  final key = GlobalKey<FormState>();
  late final title = TextEditingController(text: widget.initial?.title);
  late final category = TextEditingController(text: widget.initial?.category);
  late final amount = TextEditingController(
    text: widget.initial?.amount.toString(),
  );
  late MovementType type = widget.initial?.type ?? MovementType.expense;
  late DateTime date = widget.initial?.date ?? DateTime.now();
  double? get number =>
      double.tryParse(amount.text.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    title.dispose();
    category.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      24,
      20,
      24,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Título'),
            validator: (value) =>
                (value!.trim().isEmpty || value.trim().length > 120)
                ? 'Ingresa de 1 a 120 caracteres'
                : null,
          ),
          TextFormField(
            controller: category,
            decoration: const InputDecoration(labelText: 'Categoría'),
            validator: (value) =>
                value!.trim().length > 60 ? 'Máximo 60 caracteres' : null,
          ),
          TextFormField(
            controller: amount,
            decoration: const InputDecoration(labelText: 'Monto'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (_) =>
                number == null ||
                    !number!.isFinite ||
                    number! <= 0 ||
                    number! >= 1e308
                ? 'Ingresa un monto mayor que cero'
                : null,
          ),
          DropdownButtonFormField<MovementType>(
            initialValue: type,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: const [
              DropdownMenuItem(
                value: MovementType.income,
                child: Text('Ingreso'),
              ),
              DropdownMenuItem(
                value: MovementType.expense,
                child: Text('Egreso'),
              ),
            ],
            onChanged: (value) => setState(() => type = value!),
          ),
          TextButton(
            onPressed: () async {
              final selected = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (mounted && selected != null) setState(() => date = selected);
            },
            child: Text('Fecha: ${date.day}/${date.month}/${date.year}'),
          ),
          FilledButton(
            onPressed: () {
              if (!key.currentState!.validate()) return;
              final old = widget.initial;
              Navigator.pop(
                context,
                Movement(
                  id:
                      old?.id ??
                      DateTime.now().microsecondsSinceEpoch.toString(),
                  title: title.text.trim(),
                  category: category.text.trim(),
                  amount: number!,
                  type: type,
                  date: date,
                  createdAt: old?.createdAt,
                  createdBy: old?.createdBy,
                  updatedAt: old?.updatedAt,
                  deletedAt: old?.deletedAt,
                ),
              );
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    ),
  );
}
