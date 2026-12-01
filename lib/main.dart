import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'features/notifications/push_messaging_service.dart';
import 'features/notifications/notification_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/router.dart';
import 'app/theme.dart';
import 'core/supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  final push = await initializePush(
    android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  );
  runApp(
    ProviderScope(
      overrides: [pushClientProvider.overrideWithValue(push)],
      child: const TracktifyApp(),
    ),
  );
}

class TracktifyApp extends ConsumerWidget {
  const TracktifyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final service = ref.watch(pushServiceProvider);
    final app = MaterialApp.router(
      title: 'Tracktify',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: router,
    );
    return service == null
        ? app
        : PushNavigation(
            service: service,
            router: router,
            repository: ref.read(notificationRepositoryProvider),
            child: app,
          );
  }
}
