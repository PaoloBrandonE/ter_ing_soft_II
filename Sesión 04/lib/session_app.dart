import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'auth.dart';
import 'wallet.dart';
import 'movement_form.dart';

class Routes {
  static const loading = '/splash', login = '/login', register = '/register';
  static const home = '/home', profile = '/profile', settings = '/settings';
  static const movement = '/movement/:id';
}

String? redirectSession(AuthState state, Uri uri) {
  final path = uri.path;
  final public = path == Routes.login || path == Routes.register;
  final waiting = path == Routes.loading;
  final requested = uri.queryParameters['from'];
  final target = _safeTarget(requested) ?? Routes.home;
  String remember(String page, String from) =>
      Uri(path: page, queryParameters: {'from': from}).toString();
  return switch (state.phase) {
    SessionPhase.checking =>
      waiting ? null : remember(Routes.loading, uri.toString()),
    SessionPhase.guest =>
      public ? null : remember(Routes.login, waiting ? target : uri.toString()),
    SessionPhase.authenticated =>
      public || waiting || path == '/' ? target : null,
  };
}

String? _safeTarget(String? target) {
  final uri = target == null ? null : Uri.tryParse(target);
  if (uri == null ||
      uri.hasAuthority ||
      uri.hasScheme ||
      !uri.path.startsWith('/') ||
      {Routes.login, Routes.register, Routes.loading}.contains(uri.path))
    return null;
  return uri.toString();
}

class RouterRefresh extends ChangeNotifier {
  RouterRefresh(Stream<AuthState> states) {
    subscription = states.listen((_) => notifyListeners());
  }
  late final StreamSubscription<AuthState> subscription;
  @override
  void dispose() {
    subscription.cancel();
    super.dispose();
  }
}

class SessionApp extends StatefulWidget {
  const SessionApp({
    super.key,
    required this.auth,
    required this.wallet,
    this.initial,
  });
  final AuthRepository auth;
  final WalletRepository Function() wallet;
  final String? initial;

  @override
  State<SessionApp> createState() => _SessionAppState();
}

class _SessionAppState extends State<SessionApp> {
  late final AuthBloc bloc;
  late final RouterRefresh refresh;
  late final GoRouter router;
  WalletRepository? current;
  String? uid;

  WalletRepository get repository {
    if (uid != bloc.state.user?.uid || current == null) {
      uid = bloc.state.user?.uid;
      current = widget.wallet();
    }
    return current!;
  }

  @override
  void initState() {
    super.initState();
    bloc = AuthBloc(widget.auth);
    refresh = RouterRefresh(bloc.stream);
    router = GoRouter(
      initialLocation: widget.initial,
      refreshListenable: refresh,
      redirect: (_, state) => redirectSession(bloc.state, state.uri),
      errorBuilder: (_, state) => const MissingPage(),
      routes: [
        GoRoute(
          path: Routes.loading,
          builder: (_, __) =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
        ),
        GoRoute(
          path: Routes.login,
          builder: (context, state) => AuthForm(
            register: false,
            toggle: () => context.go(
              Uri(
                path: Routes.register,
                queryParameters: state.uri.queryParameters,
              ).toString(),
            ),
          ),
        ),
        GoRoute(
          path: Routes.register,
          builder: (context, state) => AuthForm(
            register: true,
            toggle: () => context.go(
              Uri(
                path: Routes.login,
                queryParameters: state.uri.queryParameters,
              ).toString(),
            ),
          ),
        ),
        StatefulShellRoute.indexedStack(
          builder: (_, __, shell) => NavigationShell(shell: shell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: Routes.home,
                  builder: (_, __) => WalletIndex(repository: repository),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: Routes.profile,
                  builder: (_, __) => const ProfilePage(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: Routes.settings,
                  builder: (context, _) => const SettingsPage(),
                  routes: [
                    GoRoute(
                      path: ':section',
                      name: 'settingsSection',
                      builder: (_, state) {
                        final section = state.pathParameters['section'];
                        return const {'tema', 'privacidad'}.contains(section)
                            ? Scaffold(
                                appBar: AppBar(
                                  title: Text('Ajustes: $section'),
                                ),
                              )
                            : const MissingPage();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: Routes.movement,
          name: 'movement',
          builder: (_, state) => MovementDetail(
            id: state.pathParameters['id']!,
            repository: repository,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    router.dispose();
    refresh.dispose();
    bloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: bloc,
    child: MaterialApp.router(
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      routerConfig: router,
    ),
  );
}

class NavigationShell extends StatelessWidget {
  const NavigationShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (i) => shell.goBranch(i),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.wallet), label: 'Billetera'),
        NavigationDestination(icon: Icon(Icons.person), label: 'Perfil'),
        NavigationDestination(icon: Icon(Icons.settings), label: 'Ajustes'),
      ],
    ),
  );
}

class WalletIndex extends StatefulWidget {
  const WalletIndex({super.key, required this.repository});
  final WalletRepository repository;
  @override
  State<WalletIndex> createState() => _WalletIndexState();
}

class _WalletIndexState extends State<WalletIndex> {
  late final Stream<WalletSummary> stream = widget.repository.watchSummary();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Billetera')),
    floatingActionButton: FloatingActionButton(
      onPressed: () => addMovement(context, widget.repository),
      tooltip: 'Nuevo movimiento',
      child: const Icon(Icons.add),
    ),
    body: StreamBuilder<WalletSummary>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return const Center(child: Text('Error al leer movimientos'));
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        final items = snapshot.data!.active;
        if (items.isEmpty) return const Center(child: Text('Sin movimientos'));
        return ListView.builder(
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            return ListTile(
              key: ValueKey(item.id),
              title: Text(item.title),
              onTap: () => context.pushNamed(
                'movement',
                pathParameters: {'id': item.id},
              ),
            );
          },
        );
      },
    ),
  );
}

class MovementDetail extends StatefulWidget {
  const MovementDetail({super.key, required this.id, required this.repository});
  final String id;
  final WalletRepository repository;
  @override
  State<MovementDetail> createState() => _MovementDetailState();
}

class _MovementDetailState extends State<MovementDetail> {
  late final result = widget.repository.loadSummary();
  @override
  Widget build(BuildContext context) => FutureBuilder<WalletSummary>(
    future: result,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const MissingPage();
      if (!snapshot.hasData)
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      final movement = snapshot.data!.active
          .where((m) => m.id == widget.id)
          .firstOrNull;
      if (movement == null) return const MissingPage();
      return Scaffold(
        appBar: AppBar(title: const Text('Detalle')),
        body: Center(
          child: Text(
            '${movement.title} · S/ ${movement.amount.toStringAsFixed(2)}',
          ),
        ),
      );
    },
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ajustes')),
    body: ListTile(
      title: const Text('Privacidad'),
      onTap: () => context.goNamed(
        'settingsSection',
        pathParameters: {'section': 'privacidad'},
      ),
    ),
  );
}

class MissingPage extends StatelessWidget {
  const MissingPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Página o movimiento no encontrado'),
          TextButton(
            onPressed: () => context.go(Routes.home),
            child: const Text('Ir a la billetera'),
          ),
        ],
      ),
    ),
  );
}
