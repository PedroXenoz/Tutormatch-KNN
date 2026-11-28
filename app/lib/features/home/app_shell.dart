import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';

class AppShell extends ConsumerWidget {
  const AppShell({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final selectedIndex = location.startsWith('/app/search')
        ? 0
        : location.startsWith('/app/requests')
        ? 1
        : location.startsWith('/app/chats')
        ? 2
        : location.startsWith('/app/notifications')
        ? 3
        : 4;
    final unreadState = ref.watch(unreadNotificationsProvider);
    final unread = unreadState.hasValue ? unreadState.requireValue : 0;

    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) {
          final target = switch (index) {
            0 => '/app/search',
            1 => '/app/requests',
            2 => '/app/chats',
            3 => '/app/notifications',
            _ => '/app/profile',
          };
          context.go(target);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.search),
            label: 'Search',
          ),
          const NavigationDestination(
            icon: Icon(Icons.inbox_outlined),
            label: 'Requests',
          ),
          const NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: unreadState.hasError
                ? Badge(
                    backgroundColor: AppColors.error,
                    label: const Text('!'),
                    child: const Icon(Icons.notifications_outlined),
                  )
                : unread > 0
                ? Badge(
                    label: Text(unread > 9 ? '9+' : '$unread'),
                    child: const Icon(Icons.notifications_outlined),
                  )
                : const Icon(Icons.notifications_outlined),
            label: 'Alerts',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
