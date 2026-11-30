import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_theme.dart';

final appThemeModeProvider =
    NotifierProvider<AppThemeModeController, ThemeMode>(
      AppThemeModeController.new,
    );

class AppThemeModeController extends Notifier<ThemeMode> {
  static const _storageKey = 'tutormatch.theme_mode';
  static const _storage = FlutterSecureStorage();

  int _userChangeGeneration = 0;

  @override
  ThemeMode build() {
    scheduleMicrotask(_restorePreference);
    return ThemeMode.light;
  }

  Future<void> toggle() async {
    final previous = state;
    final next = previous == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    _userChangeGeneration++;
    state = next;
    try {
      await _storage.write(
        key: _storageKey,
        value: next == ThemeMode.dark ? 'dark' : 'light',
      );
    } on PlatformException {
      state = previous;
      rethrow;
    }
  }

  Future<void> _restorePreference() async {
    final generation = _userChangeGeneration;
    try {
      final saved = await _storage.read(key: _storageKey);
      if (generation != _userChangeGeneration) return;
      if (saved == 'dark') {
        state = ThemeMode.dark;
      } else if (saved == 'light') {
        state = ThemeMode.light;
      }
    } on PlatformException catch (error) {
      debugPrint('Could not restore theme preference: $error');
    }
  }
}

class ThemeModeToggleButton extends ConsumerWidget {
  const ThemeModeToggleButton({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appThemeModeProvider);
    final switchingToDark = mode != ThemeMode.dark;
    final palette = AppPalette.of(context);
    return IconButton(
      tooltip: switchingToDark
          ? 'Switch to dark theme'
          : 'Switch to light theme',
      onPressed: () async {
        try {
          await ref.read(appThemeModeProvider.notifier).toggle();
        } on PlatformException catch (error) {
          debugPrint('Could not save theme preference: $error');
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Theme changed for now, but could not be saved.'),
            ),
          );
        }
      },
      style: IconButton.styleFrom(
        foregroundColor: palette.ink,
        backgroundColor: palette.creamSoft,
        side: BorderSide(color: palette.creamBorder),
        minimumSize: Size.square(compact ? 42 : 46),
        shape: const CircleBorder(),
      ),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, animation) => RotationTransition(
          turns: Tween<double>(begin: 0.85, end: 1).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: Icon(
          switchingToDark ? Icons.dark_mode_outlined : Icons.light_mode_rounded,
          key: ValueKey(mode),
        ),
      ),
    );
  }
}
