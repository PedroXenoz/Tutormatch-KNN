import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';

class AppShell extends ConsumerWidget {
  const AppShell({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final selectedIndex = _selectedIndex(location);
    final unreadState = ref.watch(unreadNotificationsProvider);
    final unread = unreadState.hasValue ? unreadState.requireValue : 0;
    final user = ref.watch(authControllerProvider).user;
    final photoUrl = user?.photoUrl;
    final userPhotoUrl = photoUrl == null || photoUrl.isEmpty
        ? null
        : ref.read(apiClientProvider).resolveMediaUrl(photoUrl);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1024) {
          return Scaffold(
            backgroundColor: context.appPalette.cream,
            body: Row(
              children: [
                SizedBox(
                  width: 240,
                  child: _DesktopSidebar(
                    selectedIndex: selectedIndex,
                    unread: unread,
                    unreadError: unreadState.hasError,
                    userName: user?.name ?? '',
                    userRole: user?.role ?? '',
                    userPhotoUrl: userPhotoUrl,
                    onAdminSelected: () => context.go('/admin'),
                    onDestinationSelected: (index) =>
                        context.go(_routeFor(index)),
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          );
        }

        final phoneLayout = constraints.maxWidth < 620;
        return Scaffold(
          backgroundColor: context.appPalette.cream,
          drawer: Drawer(
            width: 280,
            child: _DesktopSidebar(
              selectedIndex: selectedIndex,
              unread: unread,
              unreadError: unreadState.hasError,
              userName: user?.name ?? '',
              userRole: user?.role ?? '',
              userPhotoUrl: userPhotoUrl,
              onAdminSelected: () {
                Navigator.of(context).pop();
                context.go('/admin');
              },
              onDestinationSelected: (index) {
                Navigator.of(context).pop();
                context.go(_routeFor(index));
              },
            ),
          ),
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(62),
            child: SafeArea(
              child: Builder(
                builder: (context) => Container(
                  decoration: BoxDecoration(
                    color: context.appPalette.cream,
                    border: Border(
                      bottom: BorderSide(color: context.appPalette.creamBorder),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Scaffold.of(context).openDrawer(),
                        tooltip: 'Open navigation',
                        icon: const Icon(Icons.menu_rounded),
                      ),
                      const SizedBox(width: 6),
                      const _AppLogo(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: child,
          bottomNavigationBar: phoneLayout
              ? NavigationBar(
                  selectedIndex: selectedIndex,
                  labelBehavior:
                      NavigationDestinationLabelBehavior.onlyShowSelected,
                  onDestinationSelected: (index) =>
                      context.go(_routeFor(index)),
                  destinations: [
                    NavigationDestination(
                      icon: _MobileNavigationIcon(
                        icon: Icons.search_rounded,
                        selected: selectedIndex == 0,
                      ),
                      label: 'Search',
                    ),
                    NavigationDestination(
                      icon: _MobileNavigationIcon(
                        icon: Icons.inbox_outlined,
                        selected: selectedIndex == 1,
                      ),
                      label: 'Requests',
                    ),
                    NavigationDestination(
                      icon: _MobileNavigationIcon(
                        icon: Icons.chat_bubble_outline_rounded,
                        selected: selectedIndex == 2,
                      ),
                      label: 'Chats',
                    ),
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: unreadState.hasError || unread > 0,
                        label: Text(
                          unreadState.hasError
                              ? '!'
                              : (unread > 9 ? '9+' : '$unread'),
                        ),
                        child: _MobileNavigationIcon(
                          icon: Icons.notifications_none_rounded,
                          selected: selectedIndex == 3,
                        ),
                      ),
                      label: 'Notifications',
                    ),
                    NavigationDestination(
                      icon: _MobileNavigationIcon(
                        icon: Icons.person_outline_rounded,
                        selected: selectedIndex == 4,
                      ),
                      label: 'Profile',
                    ),
                  ],
                )
              : null,
        );
      },
    );
  }
}

class _MobileNavigationIcon extends StatelessWidget {
  const _MobileNavigationIcon({required this.icon, required this.selected});

  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: selected ? 1.08 : 1,
    duration: const Duration(milliseconds: 160),
    curve: Curves.easeOutCubic,
    child: Icon(icon),
  );
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.selectedIndex,
    required this.unread,
    required this.unreadError,
    required this.userName,
    required this.userRole,
    required this.userPhotoUrl,
    required this.onAdminSelected,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final int unread;
  final bool unreadError;
  final String userName;
  final String userRole;
  final String? userPhotoUrl;
  final VoidCallback onAdminSelected;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.appPalette.card,
        border: Border(
          right: BorderSide(color: context.appPalette.creamBorder),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: RichText(
                  text: TextSpan(
                    style: TextStyle(
                      color: context.appPalette.ink,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                    children: [
                      TextSpan(text: 'TutorMatch '),
                      TextSpan(
                        text: 'A.I.',
                        style: TextStyle(
                          color: AppColors.orange,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 38),
              _SidebarDestination(
                icon: Icons.search_rounded,
                label: 'Search',
                selected: selectedIndex == 0,
                onPressed: () => onDestinationSelected(0),
              ),
              _SidebarDestination(
                icon: Icons.inbox_outlined,
                label: 'Requests',
                selected: selectedIndex == 1,
                onPressed: () => onDestinationSelected(1),
              ),
              _SidebarDestination(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'Messages',
                selected: selectedIndex == 2,
                onPressed: () => onDestinationSelected(2),
              ),
              _SidebarDestination(
                icon: Icons.notifications_none_rounded,
                label: 'Notifications',
                selected: selectedIndex == 3,
                badge: unreadError
                    ? '!'
                    : unread > 0
                    ? (unread > 9 ? '9+' : '$unread')
                    : null,
                onPressed: () => onDestinationSelected(3),
              ),
              _SidebarDestination(
                icon: Icons.person_outline_rounded,
                label: 'Profile',
                selected: selectedIndex == 4,
                onPressed: () => onDestinationSelected(4),
              ),
              if (userRole == 'admin')
                _SidebarDestination(
                  icon: Icons.admin_panel_settings_outlined,
                  label: 'Admin dashboard',
                  selected: false,
                  onPressed: onAdminSelected,
                ),
              const Spacer(),
              const Divider(height: 24),
              Row(
                children: [
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: context.appPalette.creamBorder,
                    foregroundColor: context.appPalette.ink,
                    backgroundImage: userPhotoUrl == null
                        ? null
                        : NetworkImage(userPhotoUrl!),
                    child: userPhotoUrl == null
                        ? Text(
                            userName.isEmpty ? 'T' : userName[0].toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          )
                        : null,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          userName.isEmpty ? 'TutorMatch member' : userName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.appPalette.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          userRole.isEmpty ? 'Learner' : userRole,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const AppSignOutButton(),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppLogo extends StatelessWidget {
  const _AppLogo();

  @override
  Widget build(BuildContext context) => RichText(
    text: TextSpan(
      style: TextStyle(
        color: context.appPalette.ink,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.7,
      ),
      children: [
        TextSpan(text: 'TutorMatch '),
        TextSpan(
          text: 'A.I.',
          style: TextStyle(
            color: AppColors.orange,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    ),
  );
}

class _SidebarDestination extends StatelessWidget {
  const _SidebarDestination({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final foreground = selected
        ? context.appPalette.cream
        : context.appPalette.muted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? context.appPalette.ink : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 19, color: foreground),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected
                          ? context.appPalette.cream
                          : context.appPalette.muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.orange,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      badge!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.appPalette.card,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

int _selectedIndex(String location) {
  if (location.startsWith('/app/search')) return 0;
  if (location.startsWith('/app/requests')) return 1;
  if (location.startsWith('/app/chats')) return 2;
  if (location.startsWith('/app/notifications') ||
      location.startsWith('/app/blocked')) {
    return 3;
  }
  return 4;
}

String _routeFor(int index) => switch (index) {
  0 => '/app/search',
  1 => '/app/requests',
  2 => '/app/chats',
  3 => '/app/notifications',
  _ => '/app/profile',
};
