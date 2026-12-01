import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:tracktify/features/auth/landing_screen.dart';
import 'package:tracktify/features/auth/login_screen.dart';
import 'package:tracktify/features/auth/sign_up_screen.dart';
import 'package:tracktify/features/project/manage_task_screen.dart';
import 'package:tracktify/features/project/task_details_screen.dart';
import 'package:tracktify/features/task_list/task_list_screen.dart';
import 'package:tracktify/features/profile/profile_screen.dart';
import 'package:tracktify/features/join/join_task_screen.dart';
import 'package:tracktify/features/notifications/notifications_screen.dart';
import 'package:tracktify/features/auth/otp_screen.dart';
import 'package:tracktify/features/auth/forgot_password_screen.dart';
import 'package:tracktify/features/auth/set_password_screen.dart';

// Layar asli: tambahkan import-nya seiring selesai, ganti _Placeholder
// import '../features/auth/landing_screen.dart';

/// Membuat GoRouter ikut redirect saat status login berubah
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<dynamic> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

// class _Placeholder extends StatelessWidget {
//   final String name;
//
//   const _Placeholder(this.name);
//
//   @override
//   Widget build(BuildContext context) =>
//       Scaffold(body: Center(child: Text(name)));
// }

const _publicRoutes = {
  '/landing',
  '/login',
  '/signup',
  '/forgot-password',
  '/otp',
  '/set-password',
};

const _authOnlyEntry = {'/landing', '/login', '/signup'};

final routerProvider = Provider<GoRouter>((ref) {
  final auth = Supabase.instance.client.auth;
  final refresh = GoRouterRefreshStream(auth.onAuthStateChange);

  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/landing',
    refreshListenable: refresh,
    redirect: (context, state) {
      final loggedIn = auth.currentSession != null;
      final loc = state.matchedLocation;

      if (!loggedIn && !_publicRoutes.contains(loc)) {
        return '/landing';
      }

      if (loggedIn && _authOnlyEntry.contains(loc)) {
        return '/home';
      }

      return null;
    },
    routes: [
      GoRoute(path: '/landing', builder: (_, __) => const LandingScreen()),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/signup', builder: (_, __) => const SignUpScreen()),
      GoRoute(
        path: '/forgot-password',
        builder: (_, _) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/otp',
        builder: (_, state) {
          if (state.extra is Map) {
            final data = state.extra as Map;
            return OtpScreen(
              email: data['email']?.toString() ?? '',
              isSignup: data['isSignup'] == true,
            );
          }
          // Fallback jika dipanggil dari Forgot Password yang hanya mengirim String
          final email = state.extra as String? ?? '';
          return OtpScreen(email: email, isSignup: false);
        },
      ),
      GoRoute(
        path: '/set-password',
        builder: (_, __) => const SetPasswordScreen(),
      ),

      // Layar dengan bottom navigation: Home, Add, dan Profile.
      buildMainShellRoute(),

      // Layar penuh di luar bottom navigation.
      GoRoute(
        path: '/join',
        builder: (_, state) => JoinTaskScreen(
          invitationId: state.uri.queryParameters['invitation'],
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, _) => const NotificationsScreen(),
      ),
    ],
  );
});

/// Bottom navigation: Home | Add | Profile
StatefulShellRoute buildMainShellRoute() => StatefulShellRoute.indexedStack(
  builder: (context, state, shell) => MainShell(
    shell: shell,
    showingDetails: state.uri.path.startsWith('/project/'),
  ),
  branches: [
    // Home dan Project Details
    StatefulShellBranch(
      routes: [
        GoRoute(path: '/home', builder: (_, __) => const TaskListScreen()),
        GoRoute(
          path: '/project/:id',
          builder: (_, s) => TaskDetailsScreen(
            key: ValueKey(s.pathParameters['id']),
            projectId: s.pathParameters['id']!,
            highlightedTaskId: s.uri.queryParameters['task'],
          ),
        ),
      ],
    ),

    // Add / Manage Task
    // /manage-task = membuat tugas baru
    // /manage-task?id=xxx = mengedit tugas yang sudah ada
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/manage-task',
          builder: (_, s) {
            final id = s.uri.queryParameters['id'];
            return id == null
                ? const ManageTaskScreen()
                : EditProjectLoader(id);
          },
        ),
      ],
    ),

    // Profile
    StatefulShellBranch(
      routes: [
        GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
      ],
    ),
  ],
);

class MainShell extends StatelessWidget {
  final StatefulNavigationShell shell;
  final bool showingDetails;

  const MainShell({
    super.key,
    required this.shell,
    this.showingDetails = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBarTheme(
        data: showingDetails
            ? const NavigationBarThemeData(
                backgroundColor: Color(0xFF0B3A7C),
                indicatorColor: Colors.transparent,
                iconTheme: WidgetStatePropertyAll(
                  IconThemeData(color: Colors.white),
                ),
                labelTextStyle: WidgetStatePropertyAll(
                  TextStyle(color: Colors.white, fontSize: 12),
                ),
              )
            : NavigationBarTheme.of(context),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (index) => shell.goBranch(
            index,
            initialLocation: showingDetails && index == 0,
          ),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.add_circle_outline),
              label: 'Add',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}
