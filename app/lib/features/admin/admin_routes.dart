import 'package:go_router/go_router.dart';

import 'screens/admin_pages.dart';
import 'screens/admin_shell.dart';

/// The ONLY file that touches go_router. Add `...adminRoutes()` to your router's
/// `routes:` list in app_router.dart. If you use another router, replace just this file.
///
/// [isAdmin] should read your existing auth state. This is a UX guard only;
/// the real protection is `admin_required` on the Flask API.
List<RouteBase> adminRoutes() => [
  ShellRoute(
    builder: (context, state, child) => AdminShell(
      location: state.uri.path,
      onNavigate: (p) => context.go(p),
      onExit: () => context.go('/app/search'),
      child: child,
    ),
    routes: [
      GoRoute(
        path: '/admin',
        builder: (context, _) =>
            OverviewPage(onOpen: (s) => context.go('/admin/$s')),
      ),
      GoRoute(
        path: '/admin/verification',
        builder: (_, _) => const VerificationPage(),
      ),
      GoRoute(path: '/admin/reports', builder: (_, _) => const ReportsPage()),
      GoRoute(path: '/admin/accounts', builder: (_, _) => const AccountsPage()),
      GoRoute(path: '/admin/audit', builder: (_, _) => const AuditPage()),
    ],
  ),
];

/// Use inside your GoRouter(redirect: ...) so non-admins can't open /admin/*.
/// Example:  redirect: (c, s) => adminRedirect(s.uri.path, isAdmin: auth.role == 'admin') ?? yourExistingRedirect(c, s)
String? adminRedirect(String path, {required bool isAdmin}) =>
    path.startsWith('/admin') && !isAdmin ? '/' : null;
