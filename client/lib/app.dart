import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'features/auth/login_page.dart';
import 'features/auth/register_page.dart';
import 'features/habits/habits_page.dart';
import 'features/settings/settings_page.dart';
import 'features/stats/stats_page.dart';
import 'features/today/today_page.dart';
import 'features/usage/usage_page.dart';

/// Builds the app router.
///
/// [initialLocation] lets tests deep-link straight into a route such as
/// `/stats?tab=day&date=2026-11-18`; it defaults to the signed-in/out home.
GoRouter buildAppRouter({required bool signedIn, String? initialLocation}) {
  return GoRouter(
    initialLocation: initialLocation ?? (signedIn ? '/today' : '/login'),
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginPage(
          onLoggedIn: () => context.go('/today'),
          onRegister: () => context.go('/register'),
        ),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => RegisterPage(
          onRegistered: () => context.go('/today'),
          onLogin: () => context.go('/login'),
        ),
      ),
      GoRoute(path: '/today', builder: (context, state) => const TodayPage()),
      GoRoute(path: '/habits', builder: (context, state) => const HabitsPage()),
      GoRoute(path: '/usage', builder: (context, state) => const UsagePage()),
      GoRoute(
        path: '/stats',
        // `?tab=day&date=yyyy-MM-dd` backs the Today page's backfill link
        // ("已记到 11/17 · 查看").
        builder: (context, state) => StatsPage(
          initialTab: state.uri.queryParameters['tab'],
          initialDate: state.uri.queryParameters['date'],
          onBack: () => context.go('/today'),
          onGoToday: () => context.go('/today'),
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => SettingsPage(
          onLoggedOut: () => context.go('/login'),
          onBack: () => context.go('/today'),
        ),
      ),
    ],
  );
}

class RecordApp extends ConsumerWidget {
  const RecordApp({super.key, required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: '记一下',
      theme: buildTheme(),
      routerConfig: buildAppRouter(signedIn: signedIn),
    );
  }
}
