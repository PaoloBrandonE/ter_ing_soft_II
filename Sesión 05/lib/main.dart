import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'wallet.dart';
import 'wallet_firestore.dart';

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

// Sesión 5, pasos 8, 11 y 12. Inyección, lector y Material 3.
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
    child: const StreamWallet(),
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

class StreamWallet extends StatefulWidget {
  const StreamWallet({super.key});
  @override
  State<StreamWallet> createState() => _StreamWalletState();
}

class _StreamWalletState extends State<StreamWallet> {
  Stream<WalletSummary>? stream;
  DateTime? month;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    stream ??= context.read<WalletRepository>().watchSummary();
  }

  Future<void> add() async {
    final repository = context.read<WalletRepository>();
    final value = await showMovementForm(context);
    if (value != null) {
      try {
        await repository.addMovement(value);
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> pickMonth() async {
    final repository = context.read<WalletRepository>();
    final value = await showDatePicker(
      context: context,
      initialDate: month ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || value == null) return;
    setState(() {
      month = value;
      stream = repository.watchMonth(value);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: walletBar(context),
    floatingActionButton: FloatingActionButton(
      onPressed: add,
      tooltip: 'Nuevo movimiento',
      child: const Icon(Icons.add),
    ),
    body: Column(
      children: [
        Wrap(
          children: [
            TextButton(
              onPressed: pickMonth,
              child: Text(
                month == null ? 'Elegir mes' : '${month!.month}/${month!.year}',
              ),
            ),
            if (month != null)
              TextButton(
                onPressed: () => setState(() {
                  month = null;
                  stream = context.read<WalletRepository>().watchSummary();
                }),
                child: const Text('Todos'),
              ),
          ],
        ),
        Expanded(
          child: StreamBuilder<WalletSummary>(
            stream: stream,
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return Center(child: Text('Error: ${snapshot.error}'));
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final value = snapshot.requireData;
              if (value.active.isEmpty)
                return const Center(child: Text('Sin movimientos'));
              return ListView(
                children: [
                  ListTile(
                    title: Text('Saldo S/ ${value.balance.toStringAsFixed(2)}'),
                  ),
                  for (final item in value.active)
                    ListTile(
                      key: ValueKey(item.id),
                      title: Text(item.title),
                      subtitle: Text(item.category),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Archivar',
                        onPressed: () async {
                          try {
                            await context.read<WalletRepository>().softDelete(
                              item.id,
                            );
                          } catch (e) {
                            if (context.mounted)
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text('$e')));
                          }
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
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
