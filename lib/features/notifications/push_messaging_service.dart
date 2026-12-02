import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../firebase_options.dart';
import '../auth/auth_repository.dart';
import 'push_device_repository.dart';
import 'notification_navigation.dart';
import 'notification_repository.dart';

class PushClient {
  static const _settings = MethodChannel('tracktify/notification_settings');
  FirebaseMessaging get _sdk => FirebaseMessaging.instance;
  Stream<String> get registrations => _sdk.onRegistered;
  Stream<RemoteMessage> get opened => FirebaseMessaging.onMessageOpenedApp;
  Future<RemoteMessage?> initial() => _sdk.getInitialMessage();
  Future<void> register() => _sdk.register();
  Future<AuthorizationStatus> permission(bool request) async {
    final settings = request
        ? await _sdk.requestPermission()
        : await _sdk.getNotificationSettings();
    return settings.authorizationStatus;
  }

  Future<void> openSettings() => _settings.invokeMethod<void>('open');
  Future<bool> canRequest() async =>
      await _settings.invokeMethod<bool>('canRequest') ?? false;
}

Future<PushClient?> initializePush({
  required bool android,
  Future<void> Function()? initialize,
}) async {
  if (!android) return null;
  try {
    if (initialize == null) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ).timeout(const Duration(seconds: 10));
    } else {
      await initialize();
    }
    return PushClient();
  } catch (_) {
    debugPrint('Tracktify: push initialization unavailable.');
    return null;
  }
}

final pushClientProvider = Provider<PushClient?>((_) => null);
final pushServiceProvider = Provider<PushMessagingService?>((ref) {
  final client = ref.watch(pushClientProvider);
  if (client == null) return null;
  final supabase = Supabase.instance.client;
  final service = PushMessagingService(
    client,
    PushDeviceRepository(supabase).sync,
    () => supabase.auth.currentUser?.id,
  );
  ref.onDispose(service.dispose);
  ref.listen(currentUserProvider, (_, next) {
    if (next.hasValue) service.sessionChanged(next.value?.id);
  }, fireImmediately: true);
  return service;
});

class PushMessagingService extends ChangeNotifier {
  PushMessagingService(
    this.client,
    this.write,
    this.activeUser, {
    SharedPreferencesAsync? preferences,
  }) : _preferences = preferences ?? SharedPreferencesAsync() {
    _registrations = client.registrations.listen(_registered, onError: _error);
    _opened = client.opened.listen(_tap, onError: _error);
    unawaited(client.initial().then(_tap).catchError(_error));
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(checkPermission()),
    );
  }

  final PushClient client;
  final Future<void> Function(String, String?) write;
  final String? Function() activeUser;
  final SharedPreferencesAsync _preferences;
  static const _initialPromptKey = 'push.initial_permission_requested';
  late final StreamSubscription<String> _registrations;
  late final StreamSubscription<RemoteMessage> _opened;
  late final AppLifecycleListener _lifecycle;
  final _seen = <String>{};
  String? _pendingTap;
  bool get hasTap => _pendingTap != null;
  String? get pendingTap => _pendingTap;
  String? _user, _fid;
  bool? granted;
  bool requesting = false;
  bool syncFailed = false;
  bool _registrationRequested = false;
  bool openingSettings = false;
  int _generation = 0;
  int _permissionCheck = 0;
  bool _closed = false;
  bool _loggingOut = false;
  Future<void> _writes = Future.value();

  void _tap(RemoteMessage? message) {
    if (_closed || message == null) return;
    final key = message.data['notification_id'] ?? message.messageId;
    if (key is! String || key.isEmpty || !_seen.add(key)) return;
    if (_seen.length > 64) _seen.remove(_seen.first);
    _pendingTap = key;
    notifyListeners();
  }

  void consumeTap([String? id]) {
    if (id == null || _pendingTap == id) _pendingTap = null;
  }

  void _error(Object error) {
    if (_closed) return;
    syncFailed = true;
    notifyListeners();
  }

  void sessionChanged(String? user) {
    if (_closed || _user == user) return;
    if (_user != null) consumeTap();
    _generation++;
    _permissionCheck++;
    requesting = false;
    _loggingOut = false;
    _user = user;
    _fid = null;
    _registrationRequested = false;
    granted = null;
    syncFailed = false;
    if (user != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_closed && _user == user) {
          unawaited(checkPermission(automatic: true));
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    notifyListeners();
  }

  Future<void> checkPermission({
    bool request = false,
    bool automatic = false,
  }) async {
    final generation = _generation;
    if (_closed || _loggingOut || _user == null || requesting) {
      return;
    }
    final check = ++_permissionCheck;
    if (request || automatic) {
      requesting = true;
      notifyListeners();
    }
    try {
      var status = await client.permission(false);
      if (automatic &&
          status == AuthorizationStatus.notDetermined &&
          await _preferences.getBool(_initialPromptKey) != true) {
        await _preferences.setBool(_initialPromptKey, true);
        status = await client.permission(true);
      } else if (request &&
          status != AuthorizationStatus.authorized &&
          status != AuthorizationStatus.deniedPermanently) {
        status = await client.permission(true);
      }
      if (_closed || generation != _generation || check != _permissionCheck)
        return;
      final allowed = status == AuthorizationStatus.authorized;
      final wasGranted = granted == true || _fid != null;
      granted = allowed;
      syncFailed = false;
      if (allowed) {
        if (!_registrationRequested) {
          _registrationRequested = true;
          await client.register();
        }
      } else if (wasGranted) {
        _fid = null;
        _registrationRequested = false;
        await _queueWrite(null);
      }
    } catch (e) {
      _registrationRequested = false;
      if (generation == _generation) _error(e);
    } finally {
      if (!_closed && check == _permissionCheck) {
        requesting = false;
        notifyListeners();
      }
    }
  }

  Future<void> enableNotifications() async {
    if (_closed || _user == null || requesting || openingSettings) return;
    try {
      final status = await client.permission(false);
      if (status == AuthorizationStatus.deniedPermanently ||
          (status == AuthorizationStatus.denied &&
              !await client.canRequest())) {
        openingSettings = true;
        notifyListeners();
        await client.openSettings();
      } else {
        await checkPermission(request: true);
      }
    } catch (e) {
      _error(e);
    } finally {
      openingSettings = false;
      if (!_closed) notifyListeners();
    }
  }

  void _registered(String fid) {
    if (_closed ||
        granted != true ||
        _user == null ||
        fid.isEmpty ||
        _fid == fid)
      return;
    _fid = fid;
    unawaited(_queueWrite(fid));
  }

  Future<void> _queueWrite(String? fid) {
    final generation = _generation;
    final user = _user;
    return _writes = _writes.then((_) async {
      if (_closed ||
          user == null ||
          generation != _generation ||
          activeUser() != user ||
          fid != _fid)
        return;
      try {
        await write(user, fid);
      } catch (e) {
        if (generation == _generation) {
          _fid = null;
          _registrationRequested = false;
          _error(e);
        }
      }
    });
  }

  Future<void> beforeLogout() async {
    _loggingOut = true;
    _generation++;
    granted = false;
    _fid = null;
    consumeTap();
    await _queueWrite(null)
        .timeout(const Duration(seconds: 9), onTimeout: () {});
  }

  void logoutFailed() {
    _loggingOut = false;
    unawaited(checkPermission());
  }

  @override
  void dispose() {
    _closed = true;
    _lifecycle.dispose();
    unawaited(_registrations.cancel());
    unawaited(_opened.cancel());
    super.dispose();
  }
}

// Wait for the protected shell before pushing, so Back returns to the
// underlying page even after a cold start or a login redirect.
class PushNavigation extends StatefulWidget {
  const PushNavigation({
    super.key,
    required this.service,
    required this.router,
    required this.repository,
    required this.child,
  });
  final PushMessagingService service;
  final GoRouter router;
  final NotificationRepository repository;
  final Widget child;
  @override
  State<PushNavigation> createState() => _PushNavigationState();
}

class _PushNavigationState extends State<PushNavigation> {
  bool _processing = false;
  @override
  void initState() {
    super.initState();
    widget.service.addListener(_schedule);
    widget.router.routerDelegate.addListener(_schedule);
    _schedule();
  }

  void _schedule() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          _processing ||
          widget.service.pendingTap == null ||
          widget.service.activeUser() == null)
        return;
      final config = widget.router.routerDelegate.currentConfiguration;
      if (config.isEmpty) return;
      final path = widget.router.state.uri.path;
      if (![
            '/home',
            '/profile',
            '/manage-task',
            '/join',
            '/notifications',
          ].contains(path) &&
          !path.startsWith('/project/'))
        return;
      final id = widget.service.pendingTap!;
      final user = widget.service.activeUser()!;
      _processing = true;
      try {
        final item = await widget.repository.fetchById(id, user);
        if (!mounted || widget.service.activeUser() != user) return;
        final navigation = NotificationNavigation(widget.repository);
        final destination = item == null
            ? '/notifications'
            : await navigation.destination(item);
        if (!mounted || widget.service.activeUser() != user) return;
        widget.service.consumeTap(id);
        navigation.open(widget.router, destination);
      } catch (_) {
        if (mounted && widget.service.activeUser() == user) {
          widget.service.consumeTap(id);
          NotificationNavigation(widget.repository)
              .open(widget.router, '/notifications');
        }
      } finally {
        _processing = false;
        if (mounted && widget.service.hasTap) _schedule();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    widget.service.removeListener(_schedule);
    widget.router.routerDelegate.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
