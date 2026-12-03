import 'package:flutter/material.dart';
import '../design/admin_designs.dart';
import '../design/admin_tokens.dart';
import '../design/design_controller.dart';

class AdminNavItem {
  const AdminNavItem(this.path, this.label, this.icon);
  final String path, label;
  final IconData icon;
}

const adminNav = [
  AdminNavItem('/admin', 'Overview', Icons.dashboard_outlined),
  AdminNavItem('/admin/verification', 'Verification', Icons.verified_user_outlined),
  AdminNavItem('/admin/reports', 'Reports', Icons.flag_outlined),
  AdminNavItem('/admin/accounts', 'Accounts', Icons.people_outline),
  AdminNavItem('/admin/audit', 'Audit', Icons.history),
];

/// Router-agnostic: it only knows the current path and an onNavigate callback.
/// Wraps everything in the active admin theme so the user app's theme is untouched.
class AdminShell extends StatelessWidget {
  const AdminShell({super.key, required this.location, required this.onNavigate, required this.child, this.onExit});
  final String location;
  final void Function(String path) onNavigate;
  final VoidCallback? onExit; // "Back to app"
  final Widget child;

  int get _index {
    final i = adminNav.lastIndexWhere((n) => location == n.path || location.startsWith('${n.path}/'));
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AdminDesignController.instance,
        builder: (context, _) => Theme(
          data: AdminDesignController.instance.current.theme,
          child: Builder(builder: (context) => _body(context)),
        ),
      );

  Widget _body(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 800;
    final actions = [
      PopupMenuButton<String>(
        tooltip: 'Design',
        icon: const Icon(Icons.palette_outlined),
        onSelected: AdminDesignController.instance.select,
        itemBuilder: (_) => [
          for (final d in adminDesigns)
            CheckedPopupMenuItem(
              value: d.id,
              checked: d.id == AdminDesignController.instance.current.id,
              child: Text(d.name),
            ),
        ],
      ),
      if (onExit != null) IconButton(tooltip: 'Back to app', icon: const Icon(Icons.logout), onPressed: onExit),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('TutorMatch Admin'), actions: actions),
      body: wide
          ? Row(children: [
              SizedBox(
                width: context.tokens.sidebarWidth,
                child: NavigationDrawer(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => onNavigate(adminNav[i].path),
                  children: [
                    const SizedBox(height: 8),
                    for (final n in adminNav) NavigationDrawerDestination(icon: Icon(n.icon), label: Text(n.label)),
                  ],
                ),
              ),
              Expanded(child: child),
            ])
          : child,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (i) => onNavigate(adminNav[i].path),
              destinations: [for (final n in adminNav) NavigationDestination(icon: Icon(n.icon), label: n.label)],
            ),
    );
  }
}
