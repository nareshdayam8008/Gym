import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/auth.dart';
import 'screens/audit.dart';
import 'screens/dashboard.dart';
import 'screens/expiry.dart';
import 'screens/login.dart';
import 'screens/member_profile.dart';
import 'screens/members.dart';
import 'screens/notifications.dart';
import 'screens/payments.dart';
import 'screens/plans.dart';
import 'screens/profile.dart';
import 'screens/reports.dart';
import 'screens/settings.dart';
import 'screens/users.dart';
import 'screens/whatsapp.dart';
import 'widgets/common.dart';
import 'widgets/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy(); // clean /members/12 URLs on the web (no-op on mobile)
  final auth = AuthState()..init();
  runApp(ChangeNotifierProvider.value(value: auth, child: GymAdminApp(auth: auth)));
}

class GymAdminApp extends StatefulWidget {
  final AuthState auth;
  const GymAdminApp({super.key, required this.auth});
  @override
  State<GymAdminApp> createState() => _GymAdminAppState();
}

class _GymAdminAppState extends State<GymAdminApp> {
  late final GoRouter router;

  @override
  void initState() {
    super.initState();
    const admins = ['super_admin', 'admin'];
    String? guard(BuildContext c, GoRouterState s, List<String> roles) => widget.auth.can(roles) ? null : '/';
    router = GoRouter(
      refreshListenable: widget.auth,
      redirect: (c, s) {
        if (widget.auth.loading) return null;
        final loggedIn = widget.auth.user != null;
        if (!loggedIn && s.matchedLocation != '/login') return '/login';
        if (loggedIn && s.matchedLocation == '/login') return '/';
        return null;
      },
      routes: [
        GoRoute(path: '/login', builder: (c, s) => const LoginScreen()),
        ShellRoute(
          builder: (c, s, child) => AppShell(location: s.matchedLocation, child: child),
          routes: [
            GoRoute(path: '/', builder: (c, s) => const DashboardScreen()),
            GoRoute(path: '/members', builder: (c, s) => MembersScreen(initial: s.uri.queryParameters)),
            GoRoute(path: '/members/:id', builder: (c, s) => MemberProfileScreen(id: int.parse(s.pathParameters['id']!))),
            GoRoute(path: '/plans', builder: (c, s) => const PlansScreen()),
            GoRoute(path: '/payments', builder: (c, s) => const PaymentsScreen()),
            GoRoute(path: '/expiry', builder: (c, s) => ExpiryScreen(tab: s.uri.queryParameters['tab'] ?? 'expiring')),
            GoRoute(path: '/notifications', builder: (c, s) => const NotificationsScreen()),
            GoRoute(path: '/whatsapp', builder: (c, s) => const WhatsAppScreen()),
            GoRoute(path: '/reports', redirect: (c, s) => guard(c, s, admins), builder: (c, s) => const ReportsScreen()),
            GoRoute(path: '/audit', redirect: (c, s) => guard(c, s, admins), builder: (c, s) => const AuditScreen()),
            GoRoute(path: '/users', redirect: (c, s) => guard(c, s, ['super_admin']), builder: (c, s) => const UsersScreen()),
            GoRoute(path: '/settings', redirect: (c, s) => guard(c, s, admins),
                builder: (c, s) => SettingsScreen(tab: s.uri.queryParameters['tab'] ?? 'gym')),
            GoRoute(path: '/profile', builder: (c, s) => const ProfileScreen()),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final scheme = ColorScheme.fromSeed(seedColor: brand, primary: brand, surface: Colors.white);
    return MaterialApp.router(
      title: 'Gym Admin',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en', 'IN'), Locale('en', 'US')],
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, surfaceTintColor: Colors.white, elevation: 0, scrolledUnderElevation: 1),
        cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE2E8F0)))),
        inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), isDense: true),
        dividerTheme: const DividerThemeData(color: Color(0xFFF1F5F9)),
        visualDensity: VisualDensity.standard,
      ),
      builder: (c, child) => auth.loading ? const Scaffold(body: Center(child: CircularProgressIndicator())) : child!,
    );
  }
}
