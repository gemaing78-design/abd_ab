import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/pages/auth_page.dart';
import 'features/auth/services/auth_service.dart';
import 'features/figer/pages/figer_page.dart';
import 'features/figer/pages/wallet_page.dart';
import 'features/figer/widgets/support_fab.dart';
import 'features/profile/pages/tablighat_page.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

Future<void> _initializeFirebasePush() async {
  try {
    await Firebase.initializeApp();

    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    await FirebaseMessaging.instance.setAutoInitEnabled(true);

    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
  } catch (e) {
    debugPrint('Firebase push initialization failed: $e');
  }
}

final GlobalKey<NavigatorState> _rizqNavigatorKey = GlobalKey<NavigatorState>();

class _RizqPushTapRouter {
  static bool _isConfigured = false;
  static Map<String, dynamic>? _pendingPayload;

  static void configure() {
    if (_isConfigured) return;
    _isConfigured = true;

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleRemoteMessage(message);
    });

    unawaited(_loadInitialMessage());
  }

  static Future<void> _loadInitialMessage() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message == null) return;
      _handleRemoteMessage(message);
    } catch (e) {
      debugPrint('Failed to read initial notification message: $e');
    }
  }

  static void _handleRemoteMessage(RemoteMessage message) {
    final payload = Map<String, dynamic>.from(message.data);
    if (payload.isEmpty) return;

    final hasSession = Supabase.instance.client.auth.currentUser != null;
    if (!hasSession || _rizqNavigatorKey.currentState == null) {
      _pendingPayload = payload;
      return;
    }

    _openFromPayload(payload);
  }

  static Future<void> consumePendingIfPossible() async {
    final payload = _pendingPayload;
    if (payload == null || payload.isEmpty) return;
    if (Supabase.instance.client.auth.currentUser == null) return;
    if (_rizqNavigatorKey.currentState == null) return;

    _pendingPayload = null;
    await Future<void>.delayed(const Duration(milliseconds: 280));
    _openFromPayload(payload);
  }

  static void _openFromPayload(Map<String, dynamic> payload) {
    final navigator = _rizqNavigatorKey.currentState;
    if (navigator == null) {
      _pendingPayload = payload;
      return;
    }

    final type = _cleanPayloadValue(payload['type']);
    final screen = _cleanPayloadValue(payload['screen']);
    final orderId = _cleanPayloadValue(payload['order_id']);
    final orderStatus = _cleanPayloadValue(payload['order_status']);

    Widget? targetPage;

    if (_isWalletPayload(type, screen)) {
      targetPage = const WalletPage();
    } else if (_isSupportPayload(type, screen)) {
      targetPage = SupportPage(
        initialOrderId: orderId.isEmpty ? null : orderId,
        autoOpenTicket: false,
      );
    } else if (_isOrderOrShipmentPayload(type, screen, orderStatus)) {
      targetPage = const TablighatPage();
    } else if (_isProductPayload(type, screen)) {
      navigator.popUntil((route) => route.isFirst);
      return;
    } else {
      targetPage = const TablighatPage();
    }

    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => targetPage!,
      ),
    );
  }

  static bool _isWalletPayload(String type, String screen) {
    return screen == 'wallet' ||
        type.startsWith('wallet_') ||
        type == 'admin_topup' ||
        type == 'topup';
  }

  static bool _isSupportPayload(String type, String screen) {
    return screen == 'support' || type.contains('support');
  }

  static bool _isProductPayload(String type, String screen) {
    return screen == 'product' ||
        screen == 'products' ||
        type.startsWith('product_');
  }

  static bool _isOrderOrShipmentPayload(
    String type,
    String screen,
    String orderStatus,
  ) {
    if (screen == 'notifications' || screen == 'tablighat') return true;
    if (screen == 'order' || screen == 'orders') return true;
    if (screen == 'shipment' || screen == 'delivery') return true;
    if (type.startsWith('order_')) return true;
    if (type.contains('shipment')) return true;
    if (type.contains('tracking')) return true;
    return orderStatus.isNotEmpty &&
        orderStatus != 'general' &&
        orderStatus != 'wallet' &&
        orderStatus != 'support';
  }

  static String _cleanPayloadValue(Object? value) {
    return (value ?? '').toString().trim().toLowerCase();
  }
}

class _RizqForegroundPushPresenter {
  static const MethodChannel _nativeNotifications =
      MethodChannel('rizq/notifications');

  static StreamSubscription<RemoteMessage>? _subscription;
  static bool _isConfigured = false;
  static String? _lastFingerprint;
  static DateTime? _lastShownAt;

  static void configure() {
    if (_isConfigured) return;
    _isConfigured = true;

    _subscription = FirebaseMessaging.onMessage.listen((message) {
      unawaited(_handleForegroundMessage(message));
    });
  }

  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    try {
      final payload = Map<String, dynamic>.from(message.data);

      if (_isSilentOrderPayload(payload)) {
        return;
      }

      final title = (message.notification?.title ??
              payload['title'] ??
              payload['notification_title'] ??
              'رزق')
          .toString()
          .trim();

      final body = (message.notification?.body ??
              payload['body'] ??
              payload['notification_body'] ??
              '')
          .toString()
          .trim();

      if (title.isEmpty && body.isEmpty) return;

      final notificationId = (payload['notification_id'] ?? '').toString();
      final queueId = (payload['queue_id'] ?? '').toString();
      final fingerprint = notificationId.isNotEmpty
          ? notificationId
          : queueId.isNotEmpty
              ? queueId
              : '$title::$body';

      final now = DateTime.now();
      if (_lastFingerprint == fingerprint &&
          _lastShownAt != null &&
          now.difference(_lastShownAt!) < const Duration(seconds: 8)) {
        return;
      }

      _lastFingerprint = fingerprint;
      _lastShownAt = now;

      await _nativeNotifications.invokeMethod<bool>(
        'showNotification',
        <String, dynamic>{
          'title': title.isEmpty ? 'رزق' : title,
          'body': body,
          'badge': 1,
        },
      );
    } catch (e) {
      debugPrint('Failed to show foreground FCM notification: $e');
    }
  }

  static bool _isSilentOrderPayload(Map<String, dynamic> payload) {
    final type = _clean(payload['type']);
    final status = _clean(payload['order_status']);
    final orderId = _clean(payload['order_id']);

    if (type == 'order_created') return true;

    const silentStatuses = <String>{
      'reviewing',
      'preparing',
      'ready_for_courier',
      'delivering',
    };

    if (type == 'order_status' && silentStatuses.contains(status)) {
      return true;
    }

    if (orderId.isNotEmpty && silentStatuses.contains(status)) {
      return true;
    }

    return false;
  }

  static String _clean(Object? value) {
    return (value ?? '').toString().trim().toLowerCase();
  }
}

class _RizqPushTokenRegistrar {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static StreamSubscription<String>? _tokenRefreshSubscription;
  static bool _isConfigured = false;
  static bool _isSaving = false;
  static String? _lastSavedKey;
  static DateTime? _lastPermissionCheckAt;
  static AuthorizationStatus? _lastAuthorizationStatus;

  static void configure() {
    if (_isConfigured) return;
    _isConfigured = true;

    _tokenRefreshSubscription = _messaging.onTokenRefresh.listen((token) {
      unawaited(
        saveCurrentUserToken(
          tokenOverride: token,
          force: true,
        ),
      );
    });
  }

  static Future<void> _ensureNotificationPermission({
    bool force = false,
  }) async {
    final now = DateTime.now();

    if (!force &&
        _lastPermissionCheckAt != null &&
        now.difference(_lastPermissionCheckAt!) < const Duration(minutes: 8)) {
      return;
    }

    _lastPermissionCheckAt = now;

    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      _lastAuthorizationStatus = settings.authorizationStatus;
    } catch (e) {
      debugPrint('Notification permission check failed: $e');
    }
  }

  static Future<void> saveCurrentUserToken({
    String? tokenOverride,
    bool force = false,
  }) async {
    if (_isSaving) return;

    final user = Supabase.instance.client.auth.currentUser;
    final userId = (user?.id ?? '').trim();
    if (userId.isEmpty) return;

    _isSaving = true;

    try {
      await _ensureNotificationPermission(force: force);

      final token = (tokenOverride ?? await _messaging.getToken())?.trim();
      if (token == null || token.isEmpty) return;

      final saveKey = '$userId::$token';
      if (!force && _lastSavedKey == saveKey) return;

      final now = DateTime.now().toIso8601String();

      await Supabase.instance.client.from('user_fcm_tokens').upsert(
        <String, dynamic>{
          'user_id': userId,
          'account_user_id': userId,
          'fcm_token': token,
          'platform': _platformLabel(),
          'device_id': null,
          'device_name': null,
          'app_version': null,
          'is_active': true,
          'last_seen_at': now,
          'updated_at': now,
        },
        onConflict: 'fcm_token',
      );

      _lastSavedKey = saveKey;
    } catch (e) {
      debugPrint('Failed to save FCM token: $e');
    } finally {
      _isSaving = false;
    }
  }

  static String _platformLabel() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.linux:
        return 'linux';
      case TargetPlatform.fuchsia:
        return 'fuchsia';
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await _initializeFirebasePush();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFF070B14),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey,
  );

  _RizqPushTokenRegistrar.configure();
  _RizqPushTapRouter.configure();
  _RizqForegroundPushPresenter.configure();
  unawaited(_RizqPushTokenRegistrar.saveCurrentUserToken(force: true));

  runApp(const AbdAbApp());
}

class AbdAbApp extends StatelessWidget {
  const AbdAbApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _rizqNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'رزق',
      theme: AppTheme.light(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 0.9,
            maxScaleFactor: 1.1,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const _BootFlow(),
    );
  }
}

class _BootFlow extends StatefulWidget {
  const _BootFlow({super.key});

  @override
  State<_BootFlow> createState() => _BootFlowState();
}

class _BootFlowState extends State<_BootFlow> with WidgetsBindingObserver {
  Timer? _timer;
  bool _showIntro = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer(const Duration(milliseconds: 3400), () {
      if (!mounted) return;
      setState(() => _showIntro = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      unawaited(_RizqPushTokenRegistrar.saveCurrentUserToken(force: true));
      unawaited(_RizqPushTapRouter.consumePendingIfPossible());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 800),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final fade = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        final scale = Tween<double>(
          begin: 0.985,
          end: 1,
        ).animate(fade);

        return FadeTransition(
          opacity: fade,
          child: ScaleTransition(
            scale: scale,
            child: child,
          ),
        );
      },
      child: _showIntro
          ? const _RizqIntroScreen(key: ValueKey('rizq_intro'))
          : const _SessionGate(key: ValueKey('session_gate')),
    );
  }
}

class _RizqIntroScreen extends StatefulWidget {
  const _RizqIntroScreen({super.key});

  @override
  State<_RizqIntroScreen> createState() => _RizqIntroScreenState();
}

class _RizqIntroScreenState extends State<_RizqIntroScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _segment(double begin, double end, Curve curve) {
    final t = ((_controller.value - begin) / (end - begin)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF07111F);
    const accentGold = Color(0xFFF4C95D);
    const accentBlue = Color(0xFF52B6FF);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: bg,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: bg,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final screen = constraints.biggest;
            final scale =
                (math.min(screen.width, 430.0) / 430.0).clamp(0.82, 1.0);

            return AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final brandReveal =
                    _segment(0.08, 0.42, Curves.easeOutCubic);
                final pathReveal = _segment(0.10, 0.62, Curves.easeOutCubic);
                final textReveal = _segment(0.26, 0.78, Curves.easeOutCubic);
                final shine = _segment(0.68, 1.0, Curves.easeInOut);
                final pulse =
                    0.92 + (_segment(0.18, 0.58, Curves.easeOutBack) * 0.08);
                final contentRise = 24 * (1 - textReveal);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xFF08111E),
                            Color(0xFF0A1527),
                            Color(0xFF07111F),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: -110 * scale,
                      right: -70 * scale,
                      child: _SoftGlow(
                        size: 250 * scale,
                        color: accentBlue.withOpacity(0.16),
                      ),
                    ),
                    Positioned(
                      bottom: -120 * scale,
                      left: -30 * scale,
                      child: _SoftGlow(
                        size: 300 * scale,
                        color: accentGold.withOpacity(0.11),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _IntroParticlesPainter(
                            progress: _controller.value,
                            primary: accentGold,
                            secondary: accentBlue,
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Center(
                        child: Transform.translate(
                          offset: Offset(0, -10 * scale),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Transform.scale(
                                scale: pulse,
                                child: Opacity(
                                  opacity: brandReveal,
                                  child: _IntroBrandMark(
                                    scale: scale,
                                    gold: accentGold,
                                    blue: accentBlue,
                                  ),
                                ),
                              ),
                              SizedBox(height: 30 * scale),
                              SizedBox(
                                width: 290 * scale,
                                height: 120 * scale,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Positioned.fill(
                                      child: CustomPaint(
                                        painter: _ProfitPathPainter(
                                          reveal: pathReveal,
                                          glow: shine,
                                          lineColor: accentGold,
                                          accentColor: accentBlue,
                                        ),
                                      ),
                                    ),
                                    Transform.translate(
                                      offset: Offset(0, contentRise * scale),
                                      child: Opacity(
                                        opacity: textReveal,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Container(
                                              width: 190 * scale,
                                              height: 74 * scale,
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        28 * scale),
                                                gradient: LinearGradient(
                                                  colors: [
                                                    Colors.white
                                                        .withOpacity(0.06),
                                                    Colors.white
                                                        .withOpacity(0.015),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            ShaderMask(
                                              blendMode: BlendMode.srcIn,
                                              shaderCallback: (bounds) {
                                                return LinearGradient(
                                                  begin: Alignment.centerRight,
                                                  end: Alignment.centerLeft,
                                                  colors: [
                                                    Colors.white,
                                                    Color.lerp(
                                                          Colors.white,
                                                          accentGold,
                                                          0.22,
                                                        ) ??
                                                        Colors.white,
                                                  ],
                                                ).createShader(bounds);
                                              },
                                              child: Text(
                                                'رزق',
                                                style: TextStyle(
                                                  fontFamily: 'Tajawal',
                                                  fontSize: 64 * scale,
                                                  fontWeight: FontWeight.w800,
                                                  height: 1,
                                                  letterSpacing: 0.2,
                                                  shadows: [
                                                    Shadow(
                                                      color: accentGold
                                                          .withOpacity(0.18),
                                                      blurRadius: 24 * scale,
                                                      offset: Offset(
                                                          0, 10 * scale),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(height: 18 * scale),
                              Opacity(
                                opacity:
                                    (textReveal * 0.92).clamp(0.0, 1.0),
                                child: Container(
                                  width: 96 * scale,
                                  height: 5 * scale,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    gradient: LinearGradient(
                                      colors: [
                                        accentBlue.withOpacity(0.18),
                                        accentGold,
                                        accentBlue.withOpacity(0.95),
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: accentGold.withOpacity(0.24),
                                        blurRadius: 18 * scale,
                                        offset: Offset(0, 8 * scale),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _IntroBrandMark extends StatelessWidget {
  final double scale;
  final Color gold;
  final Color blue;

  const _IntroBrandMark({
    required this.scale,
    required this.gold,
    required this.blue,
  });

  @override
  Widget build(BuildContext context) {
    final size = 88 * scale;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  gold,
                  Color.lerp(gold, blue, 0.42) ?? blue,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: gold.withOpacity(0.24),
                  blurRadius: 22 * scale,
                  offset: Offset(0, 12 * scale),
                ),
              ],
            ),
          ),
          Container(
            width: 74 * scale,
            height: 74 * scale,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF091425).withOpacity(0.22),
              border: Border.all(
                color: Colors.white.withOpacity(0.12),
                width: math.max(1.2 * scale, 0.8),
              ),
            ),
            child: Icon(
              Icons.trending_up_rounded,
              size: 38 * scale,
              color: Colors.white,
            ),
          ),
          Positioned(
            top: 8 * scale,
            left: 10 * scale,
            child: Container(
              width: 16 * scale,
              height: 16 * scale,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.95),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftGlow extends StatelessWidget {
  final double size;
  final Color color;

  const _SoftGlow({
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          boxShadow: [
            BoxShadow(
              color: color,
              blurRadius: size * 0.45,
              spreadRadius: size * 0.03,
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroParticlesPainter extends CustomPainter {
  final double progress;
  final Color primary;
  final Color secondary;

  const _IntroParticlesPainter({
    required this.progress,
    required this.primary,
    required this.secondary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final particles = List.generate(16, (index) => index);

    for (final index in particles) {
      final baseX = size.width * (0.08 + ((index * 0.053) % 0.84));
      final seed = (index + 1) * 0.37;
      final drift =
          math.sin((progress * math.pi * 2) + seed) * (8 + index * 0.55);
      final rise = (size.height * 0.22) +
          ((progress * (54 + index * 8)) % (size.height * 0.80));
      final y = size.height - rise;
      final radius = 1.7 + ((index % 4) * 0.85);
      final pulse =
          ((math.sin((progress * math.pi * 3.1) + seed) + 1) / 2);
      final opacity = (0.04 + (pulse * 0.18)).clamp(0.0, 0.22);
      final color = index.isEven ? primary : secondary;

      final paint = Paint()
        ..color = color.withOpacity(opacity)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(baseX + drift, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _IntroParticlesPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary;
  }
}

class _ProfitPathPainter extends CustomPainter {
  final double reveal;
  final double glow;
  final Color lineColor;
  final Color accentColor;

  const _ProfitPathPainter({
    required this.reveal,
    required this.glow,
    required this.lineColor,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.72)
      ..cubicTo(
        size.width * 0.26,
        size.height * 0.76,
        size.width * 0.34,
        size.height * 0.56,
        size.width * 0.48,
        size.height * 0.58,
      )
      ..cubicTo(
        size.width * 0.60,
        size.height * 0.60,
        size.width * 0.70,
        size.height * 0.34,
        size.width * 0.86,
        size.height * 0.26,
      );

    final metric = path.computeMetrics().first;
    final extracted =
        metric.extractPath(0, metric.length * reveal.clamp(0.0, 1.0));

    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 16
      ..color = lineColor.withOpacity(0.06 + (glow * 0.14))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4.2
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          accentColor.withOpacity(0.82),
          lineColor,
          accentColor.withOpacity(0.98),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(extracted, glowPaint);
    canvas.drawPath(extracted, linePaint);

    if (reveal > 0.92) {
      final tangent =
          metric.getTangentForOffset(metric.length * reveal.clamp(0.0, 1.0));
      if (tangent != null) {
        final tip = tangent.position;
        final angle = tangent.angle;
        final arrowPaint = Paint()
          ..style = PaintingStyle.fill
          ..color = lineColor.withOpacity(0.98);

        final arrow = Path()
          ..moveTo(0, 0)
          ..lineTo(-12, -6)
          ..lineTo(-8, 0)
          ..lineTo(-12, 6)
          ..close();

        canvas.save();
        canvas.translate(tip.dx, tip.dy);
        canvas.rotate(angle);
        canvas.drawPath(arrow, arrowPaint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ProfitPathPainter oldDelegate) {
    return oldDelegate.reveal != reveal ||
        oldDelegate.glow != glow ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.accentColor != accentColor;
  }
}

class _SessionGate extends StatefulWidget {
  const _SessionGate({super.key});

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  late final SupabaseClient _supabase;
  StreamSubscription<AuthState>? _authSubscription;
  Timer? _sessionPoller;
  bool? _hasSession;

  @override
  void initState() {
    super.initState();
    _supabase = Supabase.instance.client;

    _authSubscription = _supabase.auth.onAuthStateChange.listen((_) {
      _refreshSession();
      unawaited(
        _RizqPushTokenRegistrar.saveCurrentUserToken(force: true),
      );
    });

    _sessionPoller = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => _refreshSession(),
    );

    _refreshSession();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _sessionPoller?.cancel();
    super.dispose();
  }

  Future<void> _refreshSession() async {
    try {
      final hasSession = AuthService.instance.isLoggedIn();
      if (hasSession) {
        unawaited(_RizqPushTokenRegistrar.saveCurrentUserToken());
      }
      if (!mounted) return;

      if (_hasSession != hasSession) {
        setState(() => _hasSession = hasSession);
        return;
      }

      if (_hasSession == null) {
        setState(() => _hasSession = hasSession);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _hasSession = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hasSession == null) {
      return const _AppSplashScreen();
    }

    if (_hasSession == false) {
      return const AuthPage();
    }

    return const _SecondFactorGate();
  }
}

class _SecondFactorGate extends StatefulWidget {
  const _SecondFactorGate({super.key});

  @override
  State<_SecondFactorGate> createState() => _SecondFactorGateState();
}

class _SecondFactorGateState extends State<_SecondFactorGate> {
  bool? _isVerified;
  Timer? _verificationPoller;

  @override
  void initState() {
    super.initState();
    _check();
    _verificationPoller = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _check(silent: true),
    );
  }

  @override
  void dispose() {
    _verificationPoller?.cancel();
    super.dispose();
  }

  Future<void> _check({bool silent = false}) async {
    try {
      final ok = await AuthService.instance.sessionIsFullyVerified();
      if (ok) {
        unawaited(_RizqPushTokenRegistrar.saveCurrentUserToken());
        unawaited(_RizqPushTapRouter.consumePendingIfPossible());
      }
      if (!mounted) return;

      if (_isVerified != ok || !silent) {
        setState(() => _isVerified = ok);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isVerified = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isVerified == null) {
      return const _AppSplashScreen();
    }

    if (_isVerified == false) {
      return const AuthPage();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_RizqPushTapRouter.consumePendingIfPossible());
    });

    return const FigerPage();
  }
}

class _AppSplashScreen extends StatelessWidget {
  const _AppSplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              primary.withOpacity(0.14),
              Colors.white,
              primary.withOpacity(0.06),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          primary,
                          primary.withOpacity(0.72),
                        ],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: primary.withOpacity(0.24),
                          blurRadius: 24,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.account_balance_wallet_rounded,
                      color: Colors.white,
                      size: 46,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'رزق',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF111827),
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'جاري تهيئة التطبيق والتحقق من الجلسة',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF6B7280),
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 26),
                  SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(
                      strokeWidth: 3.2,
                      color: primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}