import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Overridden in `main` with the loaded preferences.
final preferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('preferencesProvider must be overridden'));

/// Light, dark or follow the phone; kept on the device.
class ThemeModeController extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() => switch (ref.read(preferencesProvider).getString(_key)) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  void set(ThemeMode mode) {
    state = mode;
    ref.read(preferencesProvider).setString(_key, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

/// Chats muted in HiveChat; kept on the device. A muted chat's new messages don't count toward
/// the HiveChat badge.
class MutedChats extends Notifier<Set<String>> {
  static const _key = 'muted_chats';

  @override
  Set<String> build() => {...?ref.read(preferencesProvider).getStringList(_key)};

  void toggle(String conversationId) {
    final next = {...state};
    if (!next.remove(conversationId)) next.add(conversationId);
    state = next;
    ref.read(preferencesProvider).setStringList(_key, next.toList());
  }
}

final mutedChatsProvider = NotifierProvider<MutedChats, Set<String>>(MutedChats.new);
