import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../fav_page.dart' show FavoriteProductsService;

const List<String> _kQuickOrderBusinessSettingsTableCandidates = <String>[
  'app_business_settings',
  'business_settings',
  'owner_business_settings',
  'app_owner_settings',
];
const double _kQuickOrderDefaultDeliveryFee = 5000;
const double _kQuickOrderDefaultDeliveryProfitPerOrder = 2000;
const String _kQuickOrderStorePagesRpc = 'get_store_pages_for_current_account';
const String _kQuickOrderImageSearchFunction = 'search_product_by_image';
const int _kQuickOrderImageSearchLimit = 6;
const int _kQuickOrderInitialVisibleResults = 5;
const int _kQuickOrderSupabasePageSize = 1000;
const int _kQuickOrderWarmPrecacheImages = 8;
const int _kQuickOrderDialogPrecacheImages = 8;
const int _kQuickOrderMaxTotalPieces = 40;
const int _kQuickOrderThumbTransformSize = 180;
const double _kQuickOrderImageSearchMinSimilarity = 0.68;
const double _kQuickOrderStrongImageSimilarity = 0.70;
const String _kQuickOrderFavoritesTable = 'customer_favorites';
const String _kQuickOrderProfilesTable = 'profiles';
const String _kQuickOrderDeliveryStatesTable = 'delivery_states';
const String _kQuickOrderDeliveryDistrictsTable = 'delivery_districts';

const String _kQuickOrderImageDiskCacheFolder = 'rizq_quick_order_images_cache';
const int _kQuickOrderImageMemoryCacheEntries = 120;
const int _kQuickOrderImageMaxMemoryBytes = 18 * 1024 * 1024;
const int _kQuickOrderImageMaxSingleMemoryBytes = 2 * 1024 * 1024;
const int _kQuickOrderImageMaxDiskBytes = 260 * 1024 * 1024;

String? _quickOrderImageDiskCachePath;
Future<Directory?>? _quickOrderImageDiskCacheDirectoryFuture;
final Map<String, Uint8List> _quickOrderImageBytesCache = <String, Uint8List>{};
final Map<String, String> _quickOrderImageFilePathCache = <String, String>{};
final Map<String, Future<File?>> _quickOrderImageFileLoadFutures =
    <String, Future<File?>>{};

// كاش عام حتى لا تبقى المحافظات والمناطق تُجلب من Supabase بكل مرة يفتح زر الطلب السريع.
// هذا الكاش لا يلمس المنتجات ولا الكميات، فقط بيانات التوصيل المرجعية.
List<_QuickOrderGovernorateOption>? _quickOrderCachedGovernorates;
Future<List<_QuickOrderGovernorateOption>>? _quickOrderGovernoratesFuture;
final Map<String, List<_QuickOrderDistrictOption>> _quickOrderDistrictsCache =
    <String, List<_QuickOrderDistrictOption>>{};
final Map<String, Future<List<_QuickOrderDistrictOption>>>
    _quickOrderDistrictsFutures =
        <String, Future<List<_QuickOrderDistrictOption>>>{};


OverlayEntry? _rizqTopToastEntry;

void _removeRizqTopToastEntry(OverlayEntry entry) {
  if (_rizqTopToastEntry == entry) {
    _rizqTopToastEntry = null;
  }

  try {
    if (entry.mounted) entry.remove();
  } catch (_) {}
}

void _showRizqTopToast(
  BuildContext context,
  String message, {
  String? title,
  IconData icon = Icons.info_outline_rounded,
  Color? accentColor,
  Duration duration = const Duration(milliseconds: 2100),
  String? actionLabel,
  VoidCallback? onAction,
  VoidCallback? onTap,
  int? badgeCount,
}) {
  final cleanMessage = message.trim();
  final cleanTitle = title?.trim();
  if (cleanMessage.isEmpty && (cleanTitle == null || cleanTitle.isEmpty)) {
    return;
  }

  try {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  } catch (_) {}

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    try {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          duration: duration,
          behavior: SnackBarBehavior.floating,
          content: Text(
            cleanMessage.isEmpty ? (cleanTitle ?? '') : cleanMessage,
            textDirection: TextDirection.rtl,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    } catch (_) {}
    return;
  }

  try {
    _rizqTopToastEntry?.remove();
  } catch (_) {}
  _rizqTopToastEntry = null;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (overlayContext) {
      return _RizqTopToastOverlay(
        message: cleanMessage,
        title: cleanTitle,
        icon: icon,
        accentColor: accentColor ?? AppTheme.primary,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
        onTap: onTap,
        badgeCount: badgeCount,
        onDismissed: () => _removeRizqTopToastEntry(entry),
      );
    },
  );

  _rizqTopToastEntry = entry;
  overlay.insert(entry);
}

class _RizqTopToastOverlay extends StatefulWidget {
  final String message;
  final String? title;
  final IconData icon;
  final Color accentColor;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;
  final int? badgeCount;
  final VoidCallback onDismissed;

  const _RizqTopToastOverlay({
    required this.message,
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.duration,
    required this.actionLabel,
    required this.onAction,
    required this.onTap,
    required this.badgeCount,
    required this.onDismissed,
  });

  @override
  State<_RizqTopToastOverlay> createState() => _RizqTopToastOverlayState();
}

class _RizqTopToastOverlayState extends State<_RizqTopToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
      reverseDuration: const Duration(milliseconds: 150),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.22),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );

    _controller.forward();
    _timer = Timer(widget.duration, _close);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();

    try {
      if (mounted) {
        await _controller.reverse();
      }
    } catch (_) {}

    widget.onDismissed();
  }

  void _handleTap() {
    final callback = widget.onTap;
    if (callback == null) return;

    callback();
    unawaited(_close());
  }

  void _handleActionTap() {
    final callback = widget.onAction;
    if (callback == null) return;

    callback();
    unawaited(_close());
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.maybeOf(context);
    final topPadding = (mediaQuery?.padding.top ?? 0) + 10;
    final hasTitle = (widget.title ?? '').trim().isNotEmpty;
    final hasAction =
        (widget.actionLabel ?? '').trim().isNotEmpty && widget.onAction != null;
    final hasTap = widget.onTap != null;
    final badge = widget.badgeCount ?? 0;

    return Positioned(
      top: topPadding,
      left: 12,
      right: 12,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: IgnorePointer(
          ignoring: !hasTap && !hasAction,
          child: SlideTransition(
            position: _slideAnimation,
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: hasTap ? _handleTap : null,
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF241F25).withOpacity(0.96),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.09),
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x33000000),
                              blurRadius: 24,
                              offset: Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: widget.accentColor.withOpacity(0.20),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: widget.accentColor.withOpacity(0.30),
                                    ),
                                  ),
                                  child: Icon(
                                    widget.icon,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                                if (badge > 0)
                                  PositionedDirectional(
                                    top: -5,
                                    end: -5,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 18,
                                        minHeight: 18,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: widget.accentColor,
                                        borderRadius: BorderRadius.circular(30),
                                        border: Border.all(
                                          color: const Color(0xFF241F25),
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Text(
                                        badge > 99 ? '99+' : badge.toString(),
                                        style: const TextStyle(
                                          fontFamily: 'Tajawal',
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          height: 1,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    hasTitle ? widget.title!.trim() : widget.message,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Tajawal',
                                      color: Colors.white,
                                      fontSize: 13.2,
                                      height: 1.25,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  if (hasTitle && widget.message.trim().isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      widget.message,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Tajawal',
                                        color: Colors.white.withOpacity(0.78),
                                        fontSize: 11.8,
                                        height: 1.35,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (hasAction) ...[
                              const SizedBox(width: 10),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _handleActionTap,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(13),
                                    border: Border.all(
                                      color: Colors.white.withOpacity(0.10),
                                    ),
                                  ),
                                  child: Text(
                                    widget.actionLabel!.trim(),
                                    style: const TextStyle(
                                      fontFamily: 'Tajawal',
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef QuickOrderRequestSubmitter = FutureOr<void> Function(
  QuickOrderRequest request,
);

class QuickOrderFab extends StatefulWidget {
  final VoidCallback onTap;
  final QuickOrderRequestSubmitter? onSubmitted;
  final List<QuickOrderProduct> products;
  final bool useSupabase;
  final String productsTable;
  final bool onlyAvailableProducts;
  final String storePagesTable;
  final String? ownerUserId;
  final String? ownerPhone;
  final String? ownerFullName;
  final String? ownerEmail;

  const QuickOrderFab({
    super.key,
    required this.onTap,
    this.onSubmitted,
    this.products = _demoQuickOrderProducts,
    this.useSupabase = true,
    this.productsTable = 'products',
    this.onlyAvailableProducts = true,
    this.storePagesTable = 'stors_pages',
    this.ownerUserId,
    this.ownerPhone,
    this.ownerFullName,
    this.ownerEmail,
  });

  @override
  State<QuickOrderFab> createState() => _QuickOrderFabState();
}

class _QuickOrderFabState extends State<QuickOrderFab> {
  static const String _fontFamily = 'Tajawal';

  final SupabaseClient _sb = Supabase.instance.client;

  bool _isOpening = false;
  Future<List<QuickOrderProduct>>? _productsFuture;
  Future<List<QuickOrderStorePage>>? _storePagesFuture;
  List<QuickOrderProduct>? _cachedProducts;
  List<QuickOrderStorePage>? _cachedStorePages;

  bool get _hasCustomProductsFallback =>
      widget.products.isNotEmpty &&
      !identical(widget.products, _demoQuickOrderProducts);

  @override
  void initState() {
    super.initState();
    _quickOrderPrimeImageCacheDirectory();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _warmUpQuickOrderData();
    });
  }

  @override
  void didUpdateWidget(covariant QuickOrderFab oldWidget) {
    super.didUpdateWidget(oldWidget);

    final shouldRefreshCache =
        oldWidget.useSupabase != widget.useSupabase ||
        oldWidget.productsTable != widget.productsTable ||
        oldWidget.onlyAvailableProducts != widget.onlyAvailableProducts ||
        oldWidget.storePagesTable != widget.storePagesTable ||
        oldWidget.ownerUserId != widget.ownerUserId ||
        oldWidget.ownerPhone != widget.ownerPhone ||
        oldWidget.ownerFullName != widget.ownerFullName ||
        oldWidget.ownerEmail != widget.ownerEmail ||
        !identical(oldWidget.products, widget.products);

    if (!shouldRefreshCache) return;

    _invalidateQuickOrderCache();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _warmUpQuickOrderData();
    });
  }

  void _invalidateQuickOrderCache() {
    _productsFuture = null;
    _storePagesFuture = null;
    _cachedProducts = null;
    _cachedStorePages = null;
  }

  void _warmUpQuickOrderData() {
    final productsFuture = _primeProducts();
    _primeStorePages();

    unawaited(
      productsFuture
          .then(_precacheWarmProductThumbs)
          .catchError((_) {}),
    );
  }

  void _precacheWarmProductThumbs(List<QuickOrderProduct> products) {
    if (!mounted || products.isEmpty) return;

    final urls = <String>{};

    for (final product in products) {
      final mediaUrl = product.firstVisualMedia?.mediaUrl.trim() ?? '';
      final imageUrl = mediaUrl.isNotEmpty ? mediaUrl : product.imageUrl.trim();
      if (imageUrl.isEmpty || _quickOrderLooksLikeVideoUrl(imageUrl)) continue;

      urls.add(
        _quickOrderOptimizedImageUrl(
          imageUrl,
          width: _kQuickOrderThumbTransformSize,
          height: _kQuickOrderThumbTransformSize,
          quality: 62,
        ),
      );

      if (urls.length >= _kQuickOrderWarmPrecacheImages) break;
    }

    if (urls.isEmpty) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      for (final url in urls) {
        _quickOrderCacheImageInBackground(url, keepBytesInMemory: true);
        unawaited(
          precacheImage(NetworkImage(url), context).catchError((_) {}),
        );
      }
    });
  }

  String _normalizeFetchProductId(dynamic value) {
    return _toCleanString(value).toLowerCase();
  }

  Future<Set<String>> _loadFavoriteProductIdsForCurrentAccount() async {
    final accountUserId = FavoriteProductsService.effectiveAccountUserId;
    if (accountUserId == null || accountUserId.trim().isEmpty) {
      return const <String>{};
    }

    final favoriteIds = <String>{};
    int from = 0;

    try {
      while (true) {
        final response = await _sb
            .from(_kQuickOrderFavoritesTable)
            .select('product_id')
            .eq('account_user_id', accountUserId)
            .range(from, from + _kQuickOrderSupabasePageSize - 1);

        if (response is! List || response.isEmpty) break;

        for (final raw in response) {
          if (raw is! Map) continue;
          final id = _normalizeFetchProductId(raw['product_id']);
          if (id.isNotEmpty) {
            favoriteIds.add(id);
          }
        }

        if (response.length < _kQuickOrderSupabasePageSize) break;
        from += _kQuickOrderSupabasePageSize;
      }
    } catch (_) {
      return const <String>{};
    }

    return favoriteIds;
  }

  Future<Set<String>> _buildCurrentProductVisibilityKeys() async {
    final currentUser = _sb.auth.currentUser;
    final keys = <String>{};

    void add(dynamic value) {
      final text = value?.toString().trim();
      if (text == null || text.isEmpty) return;
      keys.add(text.toLowerCase());
    }

    if (currentUser != null) {
      // المنتج الخاص في الطلب السريع يعتمد على معرف المستخدم فقط.
      // لا نعتمد اسم/هاتف/إيميل حتى لا يظهر بالخطأ عند حساب ثاني.
      add(currentUser.id);

      final metadata = currentUser.userMetadata ?? <String, dynamic>{};
      add(metadata['id']);
      add(metadata['user_id']);
      add(metadata['account_user_id']);
      add(metadata['profile_id']);

      try {
        final row = await _sb
            .from(_kQuickOrderProfilesTable)
            .select('id, user_id, account_user_id, profile_id')
            .eq('id', currentUser.id)
            .maybeSingle();

        if (row is Map) {
          final profile = Map<String, dynamic>.from(row as Map);
          add(profile['id']);
          add(profile['user_id']);
          add(profile['account_user_id']);
          add(profile['profile_id']);
        }
      } catch (_) {}
    }

    keys.removeWhere((value) => value.trim().isEmpty);
    return keys;
  }

  bool _productRowVisibleForCurrentUser(
    Map<String, dynamic> row,
    Set<String> currentUserKeys,
  ) {
    if (_productRowIsHidden(row)) return false;

    final isPrivateProduct = _productRowHasPrivateMarker(row) ||
        _productRowHasStrictAssignmentValue(row);

    if (!isPrivateProduct) return true;
    if (currentUserKeys.isEmpty) return false;

    // خاص يعني للمعرّف المحدد فقط، بدون مطابقة اسم أو هاتف.
    return _strictProductAssignmentMatches(row, currentUserKeys);
  }

  bool _productRowIsPrivate(Map<String, dynamic> row) {
    return _productRowHasPrivateMarker(row) ||
        _productRowHasStrictAssignmentValue(row);
  }

  bool _productRowIsHidden(Map<String, dynamic> row) {
    if (_toBool(row['is_hidden'])) return true;
    if (_toBool(row['hidden'])) return true;

    final status = _normalizeProductVisibilityText(
      _firstNonEmpty([
        row['status'],
        row['product_status'],
      ]),
    );

    return status == 'hidden' ||
        status == 'inactive' ||
        status == 'disabled' ||
        status == 'محذوف' ||
        status == 'مخفي' ||
        status == 'غير فعال';
  }

  bool _productRowHasPrivateMarker(Map<String, dynamic> row) {
    const boolFields = <String>[
      'is_private',
      'private_product',
      'is_special',
      'special_product',
      'is_custom',
      'custom_product',
      'only_for_selected_users',
      'only_selected_users',
      'visible_for_selected_users',
      'has_private_users',
    ];

    for (final key in boolFields) {
      if (_toBool(row[key])) return true;

      final value = _normalizeProductVisibilityText(row[key]);
      if (value == 'خاص' ||
          value == 'خاصة' ||
          value == 'مخصص' ||
          value == 'مخصوص' ||
          value == 'private' ||
          value == 'special' ||
          value == 'selected') {
        return true;
      }
    }

    const textFields = <String>[
      'visibility',
      'product_visibility',
      'product_type',
      'audience',
      'scope',
      'show_type',
      'access_type',
      'target_type',
    ];

    for (final key in textFields) {
      final value = _normalizeProductVisibilityText(row[key]);
      if (value.isEmpty) continue;

      if (value.contains('private') ||
          value.contains('special') ||
          value.contains('selected') ||
          value.contains('custom') ||
          value.contains('specific') ||
          value.contains('vip') ||
          value.contains('خاص') ||
          value.contains('خاصة') ||
          value.contains('مخصص') ||
          value.contains('مخصوص')) {
        return true;
      }
    }

    return false;
  }

  bool _productRowHasStrictAssignmentValue(Map<String, dynamic> row) {
    const directKeys = <String>[
      'assigned_user_id',
      'assigned_to_user_id',
      'target_user_id',
      'private_user_id',
      'customer_user_id',
      'visible_to_user_id',
      'allowed_user_id',
      'special_user_id',
      'created_for_user_id',
      'profile_user_id',
      'selected_user_id',
      'receiver_user_id',
      'user_uid',
      'uid',
    ];

    const listKeys = <String>[
      'assigned_users',
      'allowed_users',
      'private_users',
      'selected_users',
      'visible_to_users',
      'target_users',
      'customers',
      'customer_users',
      'users',
      'user_ids',
      'account_user_ids',
      'private_user_ids',
      'allowed_user_ids',
      'visible_to_user_ids',
      'special_users',
      'special_user_ids',
      'private_for',
      'special_for',
      'assigned_to',
      'target_accounts',
      'target_customers',
      'allowed_accounts',
      'private_accounts',
      'customer_ids',
      'profile_ids',
    ];

    for (final key in <String>[...directKeys, ...listKeys]) {
      if (!row.containsKey(key)) continue;
      if (_productVisibilityValueHasContent(row[key])) return true;
    }

    return false;
  }

  bool _strictProductAssignmentMatches(
    Map<String, dynamic> row,
    Set<String> currentUserKeys,
  ) {
    if (currentUserKeys.isEmpty) return false;

    const directKeys = <String>[
      'assigned_user_id',
      'assigned_to_user_id',
      'target_user_id',
      'private_user_id',
      'customer_user_id',
      'visible_to_user_id',
      'allowed_user_id',
      'special_user_id',
      'created_for_user_id',
      'profile_user_id',
      'selected_user_id',
      'receiver_user_id',
      'user_uid',
      'uid',
    ];

    for (final key in directKeys) {
      if (!row.containsKey(key)) continue;
      if (_productValueMatchesCurrentUser(row[key], currentUserKeys)) {
        return true;
      }
    }

    const listKeys = <String>[
      'assigned_users',
      'allowed_users',
      'private_users',
      'selected_users',
      'visible_to_users',
      'target_users',
      'customers',
      'customer_users',
      'users',
      'user_ids',
      'account_user_ids',
      'private_user_ids',
      'allowed_user_ids',
      'visible_to_user_ids',
      'special_users',
      'special_user_ids',
      'private_for',
      'special_for',
      'assigned_to',
      'target_accounts',
      'target_customers',
      'allowed_accounts',
      'private_accounts',
      'customer_ids',
      'profile_ids',
    ];

    for (final key in listKeys) {
      if (!row.containsKey(key)) continue;
      if (_productValueMatchesCurrentUser(row[key], currentUserKeys)) {
        return true;
      }
    }

    const settingsKeys = <String>[
      'private_settings',
      'visibility_settings',
      'target_settings',
      'assignment',
      'assignments',
      'access',
      'access_rules',
      'permissions',
      'metadata',
    ];

    for (final key in settingsKeys) {
      if (!row.containsKey(key)) continue;
      if (_productValueMatchesCurrentUser(row[key], currentUserKeys)) {
        return true;
      }
    }

    return false;
  }

  bool _weakProductAssignmentMatches(
    Map<String, dynamic> row,
    Set<String> currentUserKeys,
  ) {
    if (currentUserKeys.isEmpty) return false;

    const weakKeys = <String>[
      'user_id',
      'account_user_id',
      'profile_id',
      'username',
      'user_name',
      'account_username',
      'phone',
      'user_phone',
      'customer_phone',
      'account_phone',
      'email',
      'user_email',
      'account_email',
      'full_name',
      'name',
      'customer_name',
      'account_full_name',
    ];

    for (final key in weakKeys) {
      if (!row.containsKey(key)) continue;
      if (_productValueMatchesCurrentUser(row[key], currentUserKeys)) {
        return true;
      }
    }

    return false;
  }

  bool _productValueMatchesCurrentUser(
    dynamic value,
    Set<String> currentUserKeys,
  ) {
    final decoded = _decodeProductVisibilityValue(value);

    if (!identical(decoded, value)) {
      return _productValueMatchesCurrentUser(decoded, currentUserKeys);
    }

    if (value == null) return false;

    if (value is List) {
      for (final item in value) {
        if (_productValueMatchesCurrentUser(item, currentUserKeys)) return true;
      }
      return false;
    }

    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key.toString().trim().toLowerCase();

        if (_productVisibilityKeyLooksRelevant(key) ||
            value.keys.length <= 8 ||
            key.contains('user') ||
            key.contains('phone') ||
            key.contains('email') ||
            key.contains('name') ||
            key.contains('account') ||
            key.contains('profile')) {
          if (_productValueMatchesCurrentUser(entry.value, currentUserKeys)) {
            return true;
          }
        }
      }
      return false;
    }

    final text = value.toString().trim();
    if (text.isEmpty) return false;

    final splitParts = _splitProductCompositeValue(text);
    if (splitParts.length > 1) {
      return splitParts.any(
        (part) => _productValueMatchesCurrentUser(part, currentUserKeys),
      );
    }

    final candidates = <String>{};

    void addCandidate(String raw) {
      final value = raw.trim();
      if (value.isEmpty) return;

      candidates.add(value.toLowerCase());
      candidates.add(_normalizeProductVisibilityText(value));

      for (final phone in _expandProductVisibilityPhoneCandidates(value)) {
        candidates.add(phone);
      }
    }

    addCandidate(text);

    return candidates.any(currentUserKeys.contains);
  }

  bool _productVisibilityKeyLooksRelevant(String key) {
    return key == 'id' ||
        key == 'uid' ||
        key == 'user_id' ||
        key == 'account_user_id' ||
        key == 'profile_id' ||
        key == 'username' ||
        key == 'user_name' ||
        key == 'full_name' ||
        key == 'name' ||
        key == 'phone' ||
        key == 'email';
  }

  void _addProductVisibilityLookupKey(Set<String> keys, dynamic value) {
    if (value == null) return;

    final decoded = _decodeProductVisibilityValue(value);
    if (!identical(decoded, value)) {
      _addProductVisibilityLookupKey(keys, decoded);
      return;
    }

    if (value is List) {
      for (final item in value) {
        _addProductVisibilityLookupKey(keys, item);
      }
      return;
    }

    if (value is Map) {
      for (final item in value.values) {
        _addProductVisibilityLookupKey(keys, item);
      }
      return;
    }

    final text = value.toString().trim();
    if (text.isEmpty) return;

    keys.add(text.toLowerCase());
    keys.add(_normalizeProductVisibilityText(text));

    for (final phone in _expandProductVisibilityPhoneCandidates(text)) {
      keys.add(phone);
    }
  }

  bool _productVisibilityValueHasContent(dynamic value) {
    final decoded = _decodeProductVisibilityValue(value);

    if (!identical(decoded, value)) {
      return _productVisibilityValueHasContent(decoded);
    }

    if (value == null) return false;
    if (value is bool) return value;
    if (value is num) return true;
    if (value is List) return value.any(_productVisibilityValueHasContent);
    if (value is Map) return value.values.any(_productVisibilityValueHasContent);

    final text = value.toString().trim();
    if (text.isEmpty) return false;

    final normalized = text.toLowerCase();
    return normalized != 'null' &&
        normalized != '[]' &&
        normalized != '{}' &&
        normalized != 'false';
  }

  List<String> _expandProductVisibilityPhoneCandidates(String value) {
    final normalized = _normalizeProductVisibilityPhone(value);
    if (normalized.isEmpty) return const <String>[];

    final candidates = <String>{
      normalized,
      '0$normalized',
      '964$normalized',
      '+964$normalized',
      '00964$normalized',
    };

    return candidates
        .where((item) => item.trim().isNotEmpty)
        .toList(growable: false);
  }

  String _normalizeProductVisibilityPhone(String value) {
    var digits = _normalizeProductVisibilityArabicDigits(value)
        .replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';

    if (digits.startsWith('00964')) {
      digits = digits.substring(5);
    } else if (digits.startsWith('964')) {
      digits = digits.substring(3);
    }

    while (digits.startsWith('0') && digits.length > 1) {
      digits = digits.substring(1);
    }

    return digits;
  }

  List<String> _splitProductCompositeValue(String value) {
    final text = value.trim();
    if (text.isEmpty) return const <String>[];

    if (!text.contains(',') &&
        !text.contains('|') &&
        !text.contains(';') &&
        !text.contains('\n') &&
        !text.contains('{') &&
        !text.contains('}')) {
      return <String>[text];
    }

    return text
        .replaceAll('{', '')
        .replaceAll('}', '')
        .split(RegExp(r'[,|;\n]'))
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }

  dynamic _decodeProductVisibilityValue(dynamic value) {
    if (value is! String) return value;

    final text = value.trim();
    if (text.isEmpty) return value;

    final looksJson = (text.startsWith('{') && text.endsWith('}')) ||
        (text.startsWith('[') && text.endsWith(']'));

    if (!looksJson) return value;

    try {
      return jsonDecode(text);
    } catch (_) {
      return value;
    }
  }

  String _normalizeProductVisibilityText(dynamic value) {
    var text = _normalizeProductVisibilityArabicDigits(value?.toString() ?? '')
        .trim()
        .toLowerCase();

    const replacements = <String, String>{
      'أ': 'ا',
      'إ': 'ا',
      'آ': 'ا',
      'ٱ': 'ا',
      'ى': 'ي',
      'ة': 'ه',
      'ؤ': 'و',
      'ئ': 'ي',
    };

    replacements.forEach((from, to) {
      text = text.replaceAll(from, to);
    });

    return text.replaceAll(RegExp(r'\s+'), ' ');
  }

  String _normalizeProductVisibilityArabicDigits(String value) {
    const digits = <String, String>{
      '٠': '0',
      '١': '1',
      '٢': '2',
      '٣': '3',
      '٤': '4',
      '٥': '5',
      '٦': '6',
      '٧': '7',
      '٨': '8',
      '٩': '9',
    };

    var result = value;
    digits.forEach((from, to) {
      result = result.replaceAll(from, to);
    });
    return result;
  }

  bool _rowHasAnyAvailableStock(Map<String, dynamic> row) {
    final productAvailableQty = _effectiveAvailableQtyFromStockRow(row);
    if (productAvailableQty != null && productAvailableQty > 0) return true;

    for (final item in _toMapList(row['media_items'])) {
      final mediaAvailableQty = _effectiveAvailableQtyFromStockRow(item);
      if (mediaAvailableQty != null && mediaAvailableQty > 0) return true;
      if (mediaAvailableQty == null && _toBool(item['is_available'])) return true;
    }

    for (final item in _toMapList(row['sizes'])) {
      final sizeAvailableQty = _effectiveAvailableQtyFromStockRow(item);
      if (sizeAvailableQty != null && sizeAvailableQty > 0) return true;
      if (sizeAvailableQty == null && _toBool(item['is_available'])) return true;
    }

    return productAvailableQty == null && _toBool(row['is_available']);
  }

  Future<List<QuickOrderProduct>> _fetchProductsFromSupabase() async {
    final items = <QuickOrderProduct>[];
    final favoriteProductIds = widget.onlyAvailableProducts
        ? await _loadFavoriteProductIdsForCurrentAccount()
        : const <String>{};
    final currentVisibilityKeys = await _buildCurrentProductVisibilityKeys();
    int from = 0;

    while (true) {
      dynamic response;
      try {
        if (widget.productsTable == 'products') {
          response = await _sb.rpc(
            'get_visible_products_for_current_user',
            params: <String, dynamic>{
              'p_limit': _kQuickOrderSupabasePageSize,
              'p_offset': from,
            },
          );
        } else {
          response = await _sb
              .from(widget.productsTable)
              .select()
              .order('added_date', ascending: false)
              .range(from, from + _kQuickOrderSupabasePageSize - 1);
        }
      } catch (_) {
        response = await _sb
            .from(widget.productsTable)
            .select()
            .order('added_date', ascending: false)
            .range(from, from + _kQuickOrderSupabasePageSize - 1);
      }

      if (response is! List || response.isEmpty) break;

      for (final raw in response) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);

        if (!_productRowVisibleForCurrentUser(row, currentVisibilityKeys)) {
          continue;
        }

        if (widget.onlyAvailableProducts) {
          final rowProductId = _normalizeFetchProductId(row['id']);
          final isFavoriteProduct = rowProductId.isNotEmpty &&
              favoriteProductIds.contains(rowProductId);

          if (!isFavoriteProduct && !_rowHasAnyAvailableStock(row)) {
            continue;
          }
        }

        items.add(_mapSupabaseRowToProduct(row));
      }

      if (response.length < _kQuickOrderSupabasePageSize) break;
      from += _kQuickOrderSupabasePageSize;
    }

    return items;
  }

  QuickOrderProduct _mapSupabaseRowToProduct(Map<String, dynamic> row) {
    final mediaItems = _toMapList(row['media_items']);
    final colors = _toMapList(row['colors']);
    final sizes = _toMapList(row['sizes']);

    final aliases = <String>{
      ..._toStringList(row['search_aliases']),
      _toCleanString(row['brand']),
      _toCleanString(row['material']),
      _toCleanString(row['source']),
      _toCleanString(row['category']),
      _toCleanString(row['title']),
    }..removeWhere((e) => e.trim().isEmpty);

    final relatedCodes = <String>{
      _toCleanString(row['product_code']),
      _toCleanString(row['sku']),
    }..removeWhere((e) => e.trim().isEmpty);

    final imageFingerprints = <String>{
      ..._toStringList(row['image_fingerprints']),
    }..removeWhere((e) => e.trim().isEmpty);

    final hasExplicitProductStock = _hasStockField(row);
    final productHasNetAvailableQty = _hasAvailableQtyField(row);
    final productStockQty = productHasNetAvailableQty
        ? (_effectiveAvailableQtyFromStockRow(row) ?? 0)
        : (_rawStockQtyFromStockRow(row) ?? 0);
    final productReservedQty = productHasNetAvailableQty
        ? 0
        : _reservedQtyFromStockRow(row);
    final productIsAvailable = row.containsKey('is_available')
        ? _toBool(row['is_available'])
        : (!hasExplicitProductStock ||
            (productStockQty - productReservedQty) > 0);

    final mappedMediaItems = <QuickOrderProductMedia>[];

    for (int index = 0; index < mediaItems.length; index++) {
      final item = mediaItems[index];
      final hasExplicitMediaStock = _hasStockField(item);
      final mediaHasNetAvailableQty = _hasAvailableQtyField(item);
      final mediaStockQty = mediaHasNetAvailableQty
          ? (_effectiveAvailableQtyFromStockRow(item) ?? 0)
          : (_rawStockQtyFromStockRow(item) ?? 0);
      final mediaReservedQty = mediaHasNetAvailableQty
          ? 0
          : _reservedQtyFromStockRow(item);
      final mediaIsAvailable = item.containsKey('is_available')
          ? _toBool(item['is_available'])
          : (!hasExplicitMediaStock ||
              (mediaStockQty - mediaReservedQty) > 0);

      final mediaAliases = <String>{
        _toCleanString(item['color_label']),
        _toCleanString(item['file_name']),
        _toCleanString(item['extension']),
        _toCleanString(item['label']),
        _toCleanString(item['alt']),
        _toCleanString(item['name']),
      }..removeWhere((e) => e.trim().isEmpty);

      final mediaCodes = <String>{
        _toCleanString(item['media_code']),
        _toCleanString(item['product_code']),
        _toCleanString(item['code']),
        _toCleanString(item['sku']),
      }..removeWhere((e) => e.trim().isEmpty);

      final mediaFingerprints = <String>{
        _toCleanString(item['fingerprint']),
        _toCleanString(item['image_fingerprint']),
        _toCleanString(item['visual_fingerprint']),
      }..removeWhere((e) => e.trim().isEmpty);

      aliases.addAll(mediaAliases);
      relatedCodes.addAll(mediaCodes);
      imageFingerprints.addAll(mediaFingerprints);

      final mediaUrl = _safeQuickOrderVisualUrlFromMediaMap(item);
      final mediaIsVideo = _quickOrderMediaMapIsVideo(item);

      mappedMediaItems.add(
        QuickOrderProductMedia(
          key: _firstNonEmpty([
            item['id'],
            item['media_code'],
            item['product_code'],
            item['file_name'],
            item['image_url'],
            item['storage_path'],
            mediaUrl,
            '${_toCleanString(row['id'])}_$index',
          ]),
          mediaUrl: mediaUrl,
          isVideo: mediaIsVideo,
          code: _firstNonEmpty([
            item['media_code'],
            item['product_code'],
            item['code'],
            item['sku'],
          ]),
          relatedCodes: mediaCodes.toList(),
          searchAliases: mediaAliases.toList(),
          imageFingerprints: mediaFingerprints.toList(),
          description: _firstNonEmpty([
            item['description'],
            item['desc'],
            item['details'],
            item['product_description'],
            row['description'],
          ]),
          measurements: _firstNonEmpty([
            item['measurements'],
            item['measurement'],
            item['dimensions'],
            item['size_label'],
            item['sizes'],
          ]),
          stockQty: mediaStockQty,
          reservedQty: mediaReservedQty,
          isAvailable: mediaIsAvailable,
          hasStockData: hasExplicitMediaStock,
        ),
      );
    }

    for (final item in colors) {
      aliases.add(_toCleanString(item['label']));
      aliases.add(_toCleanString(item['value']));
      relatedCodes.add(_toCleanString(item['code']));
    }

    final mappedSizes = <QuickOrderProductSizeOption>[];
    for (int index = 0; index < sizes.length; index++) {
      final item = sizes[index];
      final hasExplicitSizeStock = _hasStockField(item);
      final sizeHasNetAvailableQty = _hasAvailableQtyField(item);
      final stockQty = sizeHasNetAvailableQty
          ? (_effectiveAvailableQtyFromStockRow(item) ?? 0)
          : _rawStockQtyFromStockRow(item);
      final reservedQty = sizeHasNetAvailableQty
          ? 0
          : _reservedQtyFromStockRow(item);
      final resolvedAvailable = item.containsKey('is_available')
          ? _toBool(item['is_available'])
          : (!hasExplicitSizeStock || ((stockQty ?? 0) - reservedQty) > 0);

      mappedSizes.add(
        QuickOrderProductSizeOption(
          id: _firstNonEmpty([
            item['id'],
            item['value'],
            item['label'],
            item['name'],
            'size_${_toCleanString(row['id'])}_$index',
          ]),
          label: _firstNonEmpty([
            item['label'],
            item['name'],
            item['value'],
            'قياس',
          ]),
          value: _firstNonEmpty([
            item['value'],
            item['label'],
            item['name'],
          ]),
          isAvailable: resolvedAvailable,
          stockQty: stockQty ?? 0,
          reservedQty: reservedQty,
          hasStockData: hasExplicitSizeStock,
        ),
      );
    }

    final code = _toCleanString(row['product_code']).isNotEmpty
        ? _toCleanString(row['product_code'])
        : _toCleanString(row['sku']);

    final price = _toDouble(row['sale_price']) ??
        _toDouble(row['wholesale_price']) ??
        _toDouble(row['purchase_price']) ??
        0;
    final costPrice = _toDouble(row['purchase_price']) ??
        _toDouble(row['wholesale_price']) ??
        price;

    final imageUrl = _resolveProductImageUrl(row, mediaItems);
    final isFavorite = _readProductIsFavorite(row, mediaItems);
    final isPrivate = _productRowIsPrivate(row);

    return QuickOrderProduct(
      id: _toCleanString(row['id']).isNotEmpty
          ? _toCleanString(row['id'])
          : DateTime.now().microsecondsSinceEpoch.toString(),
      title: _toCleanString(row['title']).isNotEmpty
          ? _toCleanString(row['title'])
          : 'منتج بدون اسم',
      category: _toCleanString(row['category']).isNotEmpty
          ? _toCleanString(row['category'])
          : 'عام',
      code: code,
      relatedCodes: relatedCodes.toList(),
      price: price,
      costPrice: costPrice,
      imageUrl: imageUrl,
      mediaItems: mappedMediaItems,
      sizes: mappedSizes,
      searchAliases: aliases.toList(),
      imageFingerprints: imageFingerprints.toList(),
      isFavorite: isFavorite,
      isPrivate: isPrivate,
      stockQty: productStockQty,
      reservedQty: productReservedQty,
      isAvailable: productIsAvailable,
      hasStockData: hasExplicitProductStock,
    );
  }

  bool _readProductIsFavorite(
    Map<String, dynamic> row,
    List<Map<String, dynamic>> mediaItems,
  ) {
    final rowFlags = <dynamic>[
      row['is_favorite'],
      row['isFavorite'],
      row['favorite'],
      row['is_in_favorites'],
      row['in_favorites'],
      row['inFavorites'],
    ];

    for (final value in rowFlags) {
      if (_toBool(value)) return true;
    }

    for (final item in mediaItems) {
      final mediaFlags = <dynamic>[
        item['is_favorite'],
        item['isFavorite'],
        item['favorite'],
        item['is_in_favorites'],
        item['in_favorites'],
        item['inFavorites'],
      ];

      for (final value in mediaFlags) {
        if (_toBool(value)) return true;
      }
    }

    return false;
  }

  List<Map<String, dynamic>> _toMapList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<String> _toStringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  String _toCleanString(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  String _safeQuickOrderVisualUrlFromMediaMap(Map<String, dynamic> item) {
    final rawMediaUrl = _firstNonEmpty([
      item['media_url'],
      item['mediaUrl'],
      item['url'],
      item['image_url'],
      item['imageUrl'],
    ]);

    final itemIsVideo = _toBool(item['is_video']) ||
        _toBool(item['isVideo']) ||
        _quickOrderLooksLikeVideoUrl(rawMediaUrl);

    final candidates = itemIsVideo
        ? <dynamic>[
            item['poster_url'],
            item['posterUrl'],
            item['thumbnail_url'],
            item['thumbnailUrl'],
            item['thumb_url'],
            item['thumbUrl'],
            item['preview_url'],
            item['previewUrl'],
            item['image_url'],
            item['imageUrl'],
            item['url'],
          ]
        : <dynamic>[
            item['thumbnail_url'],
            item['thumbnailUrl'],
            item['thumb_url'],
            item['thumbUrl'],
            item['preview_url'],
            item['previewUrl'],
            item['image_url'],
            item['imageUrl'],
            item['url'],
            item['media_url'],
            item['mediaUrl'],
          ];

    for (final candidate in candidates) {
      final url = _toCleanString(candidate);
      if (url.isEmpty) continue;
      if (_quickOrderLooksLikeVideoUrl(url)) continue;
      return url;
    }

    if (itemIsVideo) return '';
    return _quickOrderLooksLikeVideoUrl(rawMediaUrl) ? '' : rawMediaUrl;
  }

  bool _quickOrderMediaMapIsVideo(Map<String, dynamic> item) {
    final rawMediaUrl = _firstNonEmpty([
      item['media_url'],
      item['mediaUrl'],
      item['url'],
      item['image_url'],
      item['imageUrl'],
    ]);

    return _toBool(item['is_video']) ||
        _toBool(item['isVideo']) ||
        _quickOrderLooksLikeVideoUrl(rawMediaUrl);
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().replaceAll(',', '').trim());
  }

  int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().replaceAll(',', '').trim());
  }

  bool _hasAnyStockKey(Map<String, dynamic> row, Iterable<String> keys) {
    for (final key in keys) {
      if (row.containsKey(key) && row[key] != null) return true;
    }
    return false;
  }

  bool _hasAvailableQtyField(Map<String, dynamic> row) {
    return _hasAnyStockKey(row, const [
      'available_qty',
      'availableQty',
      'available_quantity',
      'availableQuantity',
      'remaining_qty',
      'remainingQty',
    ]);
  }

  bool _hasStockField(Map<String, dynamic> row) {
    return _hasAnyStockKey(row, const [
      'available_qty',
      'availableQty',
      'available_quantity',
      'availableQuantity',
      'remaining_qty',
      'remainingQty',
      'stock_qty',
      'stockQty',
      'quantity',
      'qty',
      'stock',
      'count',
      'reserved_qty',
      'reservedQty',
      'reserved',
    ]);
  }

  int _reservedQtyFromStockRow(Map<String, dynamic> row) {
    return _toInt(
          row['reserved_qty'] ??
              row['reservedQty'] ??
              row['reserved'],
        ) ??
        0;
  }

  int? _rawStockQtyFromStockRow(Map<String, dynamic> row) {
    return _toInt(
      row['stock_qty'] ??
          row['stockQty'] ??
          row['quantity'] ??
          row['qty'] ??
          row['stock'] ??
          row['count'],
    );
  }

  int? _netAvailableQtyFromStockRow(Map<String, dynamic> row) {
    return _toInt(
      row['available_qty'] ??
          row['availableQty'] ??
          row['available_quantity'] ??
          row['availableQuantity'] ??
          row['remaining_qty'] ??
          row['remainingQty'],
    );
  }

  int? _effectiveAvailableQtyFromStockRow(Map<String, dynamic> row) {
    final netAvailableQty = _netAvailableQtyFromStockRow(row);
    if (netAvailableQty != null) {
      return math.max(netAvailableQty, 0);
    }

    final rawStockQty = _rawStockQtyFromStockRow(row);
    if (rawStockQty == null) return null;

    return math.max(rawStockQty - _reservedQtyFromStockRow(row), 0);
  }

  bool _toBool(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().trim().toLowerCase();
    return text == 'true' || text == '1';
  }

  String _resolveProductImageUrl(
    Map<String, dynamic> row,
    List<Map<String, dynamic>> mediaItems,
  ) {
    for (final item in mediaItems) {
      final url = _safeQuickOrderVisualUrlFromMediaMap(item);
      if (url.isNotEmpty) return url;
    }

    final imageUrls = _toStringList(row['image_urls']);
    for (final url in imageUrls) {
      final cleanUrl = url.trim();
      if (cleanUrl.isNotEmpty && !_quickOrderLooksLikeVideoUrl(cleanUrl)) {
        return cleanUrl;
      }
    }

    for (final candidate in <dynamic>[
      row['cover_image_url'],
      row['thumbnail_url'],
      row['thumbnailUrl'],
      row['preview_url'],
      row['previewUrl'],
      row['poster_url'],
      row['posterUrl'],
      row['image_url'],
      row['imageUrl'],
      row['media_url'],
      row['mediaUrl'],
    ]) {
      final url = _toCleanString(candidate);
      if (url.isNotEmpty && !_quickOrderLooksLikeVideoUrl(url)) {
        return url;
      }
    }

    return '';
  }

  String _normalizeLookupText(dynamic value) {
    if (value == null) return '';
    return value.toString().trim().toLowerCase();
  }

  String _normalizeLookupPhone(dynamic value) {
    final text = _toCleanString(value);
    if (text.isEmpty) return '';

    var digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('00964')) {
      digits = digits.substring(5);
    } else if (digits.startsWith('964')) {
      digits = digits.substring(3);
    }
    if (digits.startsWith('0') && digits.length > 1) {
      digits = digits.substring(1);
    }
    return digits;
  }

  Set<String> _expandLookupPhones(dynamic value) {
    final normalized = _normalizeLookupPhone(value);
    if (normalized.isEmpty) return const <String>{};
    return <String>{
      normalized,
      '0$normalized',
      '964$normalized',
      '+964$normalized',
      '00964$normalized',
    };
  }

  bool _rowMatchesOwnerContext(Map<String, dynamic> row) {
    final ownerId = _normalizeLookupText(widget.ownerUserId);
    final ownerTextKeys = <String>{
      _normalizeLookupText(widget.ownerFullName),
      _normalizeLookupText(widget.ownerEmail),
    }..removeWhere((e) => e.isEmpty);
    final ownerPhoneKeys = <String>{
      ..._expandLookupPhones(widget.ownerPhone),
    }..removeWhere((e) => e.isEmpty);

    final hasOwnerContext =
        ownerId.isNotEmpty || ownerTextKeys.isNotEmpty || ownerPhoneKeys.isNotEmpty;
    if (!hasOwnerContext) {
      return true;
    }

    final rowIdKeys = <String>{
      _normalizeLookupText(row['id']),
      _normalizeLookupText(row['user_id']),
      _normalizeLookupText(row['userId']),
      _normalizeLookupText(row['owner_id']),
      _normalizeLookupText(row['ownerId']),
      _normalizeLookupText(row['owner_user_id']),
      _normalizeLookupText(row['ownerUserId']),
      _normalizeLookupText(row['account_id']),
      _normalizeLookupText(row['accountId']),
      _normalizeLookupText(row['account_user_id']),
      _normalizeLookupText(row['accountUserId']),
      _normalizeLookupText(row['profile_id']),
      _normalizeLookupText(row['profileId']),
      _normalizeLookupText(row['owner_profile_id']),
      _normalizeLookupText(row['ownerProfileId']),
      _normalizeLookupText(row['created_by_user_id']),
      _normalizeLookupText(row['createdByUserId']),
      _normalizeLookupText(row['created_by']),
      _normalizeLookupText(row['admin_id']),
      _normalizeLookupText(row['adminId']),
    }..removeWhere((e) => e.isEmpty);

    if (ownerId.isNotEmpty && rowIdKeys.contains(ownerId)) {
      return true;
    }

    final rowTextKeys = <String>{
      _normalizeLookupText(row['full_name']),
      _normalizeLookupText(row['owner_full_name']),
      _normalizeLookupText(row['account_full_name']),
      _normalizeLookupText(row['email']),
      _normalizeLookupText(row['owner_email']),
      _normalizeLookupText(row['account_email']),
      _normalizeLookupText(row['username']),
      _normalizeLookupText(row['user_name']),
      _normalizeLookupText(row['username_or_link']),
      _normalizeLookupText(row['usernameOrLink']),
      _normalizeLookupText(row['page_handle']),
      _normalizeLookupText(row['pageHandle']),
      _normalizeLookupText(row['link']),
      _normalizeLookupText(row['url']),
      _normalizeLookupText(row['name']),
      _normalizeLookupText(row['label']),
      _normalizeLookupText(row['title']),
      _normalizeLookupText(row['page_name']),
      _normalizeLookupText(row['pageName']),
      _normalizeLookupText(row['store_name']),
      _normalizeLookupText(row['storeName']),
    }..removeWhere((e) => e.isEmpty);

    if (rowTextKeys.any(ownerTextKeys.contains)) {
      return true;
    }

    final rowPhoneKeys = <String>{
      ..._expandLookupPhones(row['phone']),
      ..._expandLookupPhones(row['owner_phone']),
      ..._expandLookupPhones(row['account_phone']),
      ..._expandLookupPhones(row['mobile']),
      ..._expandLookupPhones(row['username_or_link']),
      ..._expandLookupPhones(row['usernameOrLink']),
    }..removeWhere((e) => e.isEmpty);

    return rowPhoneKeys.any(ownerPhoneKeys.contains);
  }

  Future<List<QuickOrderStorePage>> _fetchStorePagesFromSupabase() async {
    final items = <QuickOrderStorePage>[];
    final seen = <String>{};

    final rows = await _loadStorePageRows();

    for (final raw in rows) {
      final row = Map<String, dynamic>.from(raw);
      if (!_rowMatchesOwnerContext(row)) continue;
      final item = _mapSupabaseRowToStorePage(row);
      if (item == null) continue;
      final key = '${item.id}::${item.name}'.trim();
      if (seen.contains(key)) continue;
      seen.add(key);
      items.add(item);
    }

    return items;
  }

  Future<List<Map<String, dynamic>>> _loadStorePageRowsViaRpc() async {
    try {
      final ownerUserId = _toCleanString(widget.ownerUserId);
      final ownerPhone = _toCleanString(widget.ownerPhone);
      final ownerFullName = _toCleanString(widget.ownerFullName);
      final ownerEmail = _toCleanString(widget.ownerEmail);

      final response = await _sb.rpc(
        _kQuickOrderStorePagesRpc,
        params: {
          'p_owner_user_id': ownerUserId.isEmpty ? null : ownerUserId,
          'p_owner_phone': ownerPhone.isEmpty ? null : ownerPhone,
          'p_owner_full_name': ownerFullName.isEmpty ? null : ownerFullName,
          'p_owner_email': ownerEmail.isEmpty ? null : ownerEmail,
        },
      );

      if (response is! List) return const [];

      return response
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> _loadStorePageRows() async {
    final ownerId = _normalizeLookupText(widget.ownerUserId);
    final ownerPhoneCandidates = <String>{
      ..._expandLookupPhones(widget.ownerPhone),
    }..removeWhere((e) => e.isEmpty);

    final rpcRows = await _loadStorePageRowsViaRpc();
    if (rpcRows.isNotEmpty) {
      return rpcRows;
    }

    final collected = <Map<String, dynamic>>[];
    final seen = <String>{};

    void addRows(dynamic response) {
      if (response is! List) return;
      for (final raw in response) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final key = _firstNonEmpty([
          row['id'],
          row['page_id'],
          row['store_id'],
          row['title'],
          row['page_name'],
          row['store_name'],
          row['username'],
        ]);
        if (key.isEmpty) continue;
        if (seen.add(key)) {
          collected.add(row);
        }
      }
    }

    Future<void> tryQuery(String filter) async {
      if (filter.trim().isEmpty) return;
      try {
        final response = await _sb
            .from(widget.storePagesTable)
            .select()
            .or(filter)
            .order('created_at', ascending: false);
        addRows(response);
      } catch (_) {}
    }

    if (ownerId.isNotEmpty) {
      await tryQuery(
        'id.eq.$ownerId,user_id.eq.$ownerId,owner_id.eq.$ownerId,owner_user_id.eq.$ownerId,account_id.eq.$ownerId,account_user_id.eq.$ownerId,profile_id.eq.$ownerId,owner_profile_id.eq.$ownerId,created_by_user_id.eq.$ownerId,created_by.eq.$ownerId,admin_id.eq.$ownerId',
      );
    }

    for (final phone in ownerPhoneCandidates) {
      await tryQuery(
        'phone.eq.$phone,owner_phone.eq.$phone,account_phone.eq.$phone,mobile.eq.$phone,username_or_link.eq.$phone',
      );
      if (collected.isNotEmpty) break;
    }

    if (collected.isNotEmpty) {
      return collected;
    }

    final response = await _sb
        .from(widget.storePagesTable)
        .select()
        .order('created_at', ascending: false);

    if (response is! List) return const [];

    return response
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  QuickOrderStorePage? _mapSupabaseRowToStorePage(Map<String, dynamic> row) {
    final id = _firstNonEmpty([
      row['id'],
      row['page_id'],
      row['store_id'],
    ]);

    final name = _firstNonEmpty([
      row['title'],
      row['name'],
      row['page_name'],
      row['store_name'],
      row['label'],
      row['username'],
      row['username_or_link'],
      row['page_handle'],
      row['link'],
      row['url'],
    ]);

    if (name.isEmpty) return null;

    return QuickOrderStorePage(
      id: id.isEmpty ? name : id,
      name: name,
    );
  }

  String _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = _toCleanString(value);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<List<QuickOrderProduct>> _resolveProducts() async {
    // إذا الأب مرر منتجات جاهزة، نعتبرها المصدر الوحيد للمنتجات والكميات.
    // بهذا الهوم والطلب السريع يقرؤون نفس النسخة، وما يصير مكان يعرض 15 ومكان 10.
    if (_hasCustomProductsFallback) {
      return widget.products;
    }

    if (!widget.useSupabase) {
      return widget.products;
    }

    try {
      final products = await _fetchProductsFromSupabase();
      if (products.isNotEmpty) {
        return products;
      }

      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<QuickOrderProduct>> _primeProducts({bool forceRefresh = false}) {
    if (forceRefresh) {
      _productsFuture = null;
      _cachedProducts = null;
    }

    final cached = _cachedProducts;
    if (cached != null) {
      return Future<List<QuickOrderProduct>>.value(cached);
    }

    return _productsFuture ??= () async {
      final products = await _resolveProducts().timeout(
        const Duration(seconds: 10),
        onTimeout: () => _hasCustomProductsFallback ? widget.products : const <QuickOrderProduct>[],
      );
      _cachedProducts = products;
      return products;
    }();
  }

  Future<List<QuickOrderStorePage>> _primeStorePages({
    bool forceRefresh = false,
  }) {
    if (forceRefresh) {
      _storePagesFuture = null;
      _cachedStorePages = null;
    }

    final cached = _cachedStorePages;
    if (cached != null) {
      return Future<List<QuickOrderStorePage>>.value(cached);
    }

    return _storePagesFuture ??= () async {
      final storePages = await _fetchStorePagesFromSupabase().timeout(
        const Duration(seconds: 3),
        onTimeout: () => const <QuickOrderStorePage>[],
      );
      _cachedStorePages = storePages;
      return storePages;
    }();
  }

  Future<void> _openQuickOrderPage(BuildContext context) async {
    if (_isOpening) return;

    setState(() => _isOpening = true);

    try {
      // لا نجبر تحديث المنتجات بكل ضغطة.
      // الكاش يتم تسخينه عند فتح الصفحة الرئيسية، والزر يفتح صفحة الطلب السريع بسلاسة.
      final productsFuture = _primeProducts();
      final storePagesFuture = _primeStorePages();

      final products = await productsFuture.timeout(
        const Duration(seconds: 6),
        onTimeout: () => _cachedProducts ??
            (_hasCustomProductsFallback ? widget.products : const <QuickOrderProduct>[]),
      );

      final storePages = await storePagesFuture.timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () => _cachedStorePages ?? const <QuickOrderStorePage>[],
      );

      if (!mounted) return;

      if (products.isEmpty) {
        _showRizqTopToast(context, 'ماكو منتجات ظاهرة من Supabase حالياً');
        return;
      }

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _QuickOrderPage(
            products: products,
            storePages: storePages,
            productsTable: widget.productsTable,
            productMapper: _mapSupabaseRowToProduct,
            onSubmitted: widget.onSubmitted,
            onAfterSubmitted: widget.onTap,
            ownerPhone: widget.ownerPhone,
            ownerUserId: widget.ownerUserId,
          ),
        ),
      );
    } catch (e) {
      _invalidateQuickOrderCache();

      if (!mounted) return;
      _showRizqTopToast(context, 'حدث خطأ أثناء جلب المنتجات: $e');
    } finally {
      if (mounted) {
        setState(() => _isOpening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isOpening ? null : () => _openQuickOrderPage(context),
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppTheme.primary,
            borderRadius: BorderRadius.circular(18),
            boxShadow: AppTheme.softShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _isOpening
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.1,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.flash_on_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
              const SizedBox(width: 8),
              Text(
                _isOpening ? 'جاري التحميل' : 'طلب سريع',
                style: const TextStyle(
                  fontFamily: _fontFamily,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _normalizeQuickOrderSharedCode(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('-', '')
      .replaceAll('_', '');
}

int _compareQuickOrderCodeText(String first, String second) {
  final a = _normalizeQuickOrderSharedCode(first);
  final b = _normalizeQuickOrderSharedCode(second);
  final pattern = RegExp(r'^([a-zA-Z]+)([0-9]+)$');
  final aMatch = pattern.firstMatch(a);
  final bMatch = pattern.firstMatch(b);

  if (aMatch != null && bMatch != null) {
    final aPrefix = aMatch.group(1) ?? '';
    final bPrefix = bMatch.group(1) ?? '';
    final prefixCompare = aPrefix.compareTo(bPrefix);
    if (prefixCompare != 0) return prefixCompare;

    final aNumber = int.tryParse(aMatch.group(2) ?? '') ?? 0;
    final bNumber = int.tryParse(bMatch.group(2) ?? '') ?? 0;
    final numberCompare = aNumber.compareTo(bNumber);
    if (numberCompare != 0) return numberCompare;
  }

  return a.compareTo(b);
}

bool _quickOrderMediaCodesIntersect(
  QuickOrderProductMedia first,
  QuickOrderProductMedia second,
) {
  final firstCodes = first.allCodes
      .map(_normalizeQuickOrderSharedCode)
      .where((e) => e.isNotEmpty)
      .toSet();
  if (firstCodes.isEmpty) return false;

  final secondCodes = second.allCodes
      .map(_normalizeQuickOrderSharedCode)
      .where((e) => e.isNotEmpty)
      .toSet();
  if (secondCodes.isEmpty) return false;

  for (final code in firstCodes) {
    if (secondCodes.contains(code)) return true;
  }

  return false;
}

class QuickOrderProductMedia {
  final String key;
  final String mediaUrl;
  final bool isVideo;
  final String code;
  final List<String> relatedCodes;
  final List<String> searchAliases;
  final List<String> imageFingerprints;
  final String description;
  final String measurements;
  final int stockQty;
  final int reservedQty;
  final bool isAvailable;
  final bool hasStockData;

  const QuickOrderProductMedia({
    required this.key,
    this.mediaUrl = '',
    this.isVideo = false,
    this.code = '',
    this.relatedCodes = const [],
    this.searchAliases = const [],
    this.imageFingerprints = const [],
    this.description = '',
    this.measurements = '',
    this.stockQty = 0,
    this.reservedQty = 0,
    this.isAvailable = true,
    this.hasStockData = false,
  });

  List<String> get allCodes {
    final set = <String>{};
    final primary = code.trim();
    if (primary.isNotEmpty) {
      set.add(primary);
    }
    for (final item in relatedCodes) {
      final value = item.trim();
      if (value.isNotEmpty) {
        set.add(value);
      }
    }
    return set.toList();
  }

  bool get hasImage => mediaUrl.trim().isNotEmpty && !_quickOrderLooksLikeVideoUrl(mediaUrl);
  bool get hasExplicitStock => hasStockData || stockQty > 0 || reservedQty > 0;
  int get availableQty => math.max(stockQty - reservedQty, 0);
  bool get hasAvailableStock => isAvailable && (!hasExplicitStock || availableQty > 0);
}

class QuickOrderProduct {
  final String id;
  final String title;
  final String category;
  final String code;
  final List<String> relatedCodes;
  final double price;
  final double costPrice;
  final String imageUrl;
  final List<QuickOrderProductMedia> mediaItems;
  final List<QuickOrderProductSizeOption> sizes;

  /// كلمات إضافية للبحث النصي.
  final List<String> searchAliases;

  /// بصمات صورية محفوظة للمنتج.
  /// الصيغة المقترحة: phashHex|ratioBucket|brightnessBucket
  final List<String> imageFingerprints;

  /// هل المنتج ضمن المفضلة للمستخدم الحالي.
  final bool isFavorite;

  /// هل المنتج خاص ومخصص لحساب محدد.
  final bool isPrivate;
  final int stockQty;
  final int reservedQty;
  final bool isAvailable;
  final bool hasStockData;

  const QuickOrderProduct({
    required this.id,
    required this.title,
    required this.category,
    required this.price,
    this.costPrice = 0,
    this.code = '',
    this.relatedCodes = const [],
    this.imageUrl = '',
    this.mediaItems = const [],
    this.sizes = const [],
    this.searchAliases = const [],
    this.imageFingerprints = const [],
    this.isFavorite = false,
    this.isPrivate = false,
    this.stockQty = 0,
    this.reservedQty = 0,
    this.isAvailable = true,
    this.hasStockData = false,
  });

  List<String> get allCodes {
    final set = <String>{};
    if (code.trim().isNotEmpty) {
      set.add(code.trim());
    }
    for (final item in relatedCodes) {
      final value = item.trim();
      if (value.isNotEmpty) {
        set.add(value);
      }
    }
    return set.toList();
  }

  QuickOrderProductMedia? get firstVisualMedia {
    for (final item in mediaItems) {
      if (item.hasImage) return item;
    }
    for (final item in mediaItems) {
      if (item.mediaUrl.trim().isNotEmpty) return item;
    }
    return null;
  }

  QuickOrderProductMedia? findLinkedImageForVideo(
    QuickOrderProductMedia media,
  ) {
    if (!media.isVideo) return media;

    for (final item in mediaItems) {
      if (identical(item, media) || item.isVideo || !item.hasImage) continue;
      if (_quickOrderMediaCodesIntersect(media, item)) {
        return item;
      }
    }

    for (final item in mediaItems) {
      if (identical(item, media) || item.isVideo) continue;
      if (_quickOrderMediaCodesIntersect(media, item)) {
        return item;
      }
    }

    return null;
  }

  QuickOrderProductMedia? resolveOrderMedia(
    QuickOrderProductMedia? media,
  ) {
    if (media == null) return firstVisualMedia;
    if (!media.isVideo) return media;

    return findLinkedImageForVideo(media) ?? firstVisualMedia ?? media;
  }

  bool get hasExplicitStock => hasStockData || stockQty > 0 || reservedQty > 0;
  int get availableQty => math.max(stockQty - reservedQty, 0);
  bool get hasAvailableStock => isAvailable && (!hasExplicitStock || availableQty > 0);
}

class QuickOrderProductSizeOption {
  final String id;
  final String label;
  final String value;
  final bool isAvailable;
  final int stockQty;
  final int reservedQty;
  final bool hasStockData;

  const QuickOrderProductSizeOption({
    required this.id,
    required this.label,
    this.value = '',
    this.isAvailable = true,
    this.stockQty = 0,
    this.reservedQty = 0,
    this.hasStockData = false,
  });

  String get displayText {
    final safeLabel = label.trim();
    final safeValue = value.trim();
    if (safeValue.isEmpty || safeValue == safeLabel) {
      return safeLabel;
    }
    if (safeLabel.isEmpty) {
      return safeValue;
    }
    return '$safeLabel - $safeValue';
  }

  bool get hasExplicitStock => hasStockData || stockQty > 0 || reservedQty > 0;
  int get availableQty => math.max(stockQty - reservedQty, 0);
  bool get hasAvailableStock => isAvailable && (!hasExplicitStock || availableQty > 0);
}

class _QuickOrderProductMatch {
  final QuickOrderProduct product;
  final QuickOrderProductMedia? media;

  const _QuickOrderProductMatch({
    required this.product,
    this.media,
  });
}

class _QuickOrderSearchResultItem {
  final QuickOrderProduct product;
  final QuickOrderProductMedia? media;

  /// مفتاح صف المفضلة الأصلي.
  /// مهم جداً لأن المستخدم قد يضيف أكثر من لون/كود من نفس المنتج إلى المفضلة.
  /// إذا فشل ربط media_key بالصورة الصحيحة، نبقي كل عنصر مفضلة كسطر مستقل
  /// ولا نختصره إلى منتج واحد فقط.
  final String? favoriteMediaKey;

  const _QuickOrderSearchResultItem({
    required this.product,
    this.media,
    this.favoriteMediaKey,
  });

  String get rowKey {
    final favoriteKey = favoriteMediaKey?.trim().toLowerCase() ?? '';
    if (favoriteKey.isNotEmpty) {
      return '${product.id}::favorite::$favoriteKey';
    }
    return '${product.id}::${product.resolveOrderMedia(media)?.key ?? 'product'}';
  }
}

class _QuickOrderCodePickerEntry {
  final String code;
  final String normalizedCode;
  final String rowKey;
  final _QuickOrderSearchResultItem result;
  final int maxAdditional;

  const _QuickOrderCodePickerEntry({
    required this.code,
    required this.normalizedCode,
    required this.rowKey,
    required this.result,
    required this.maxAdditional,
  });

  bool get hasLimitedStock => maxAdditional < (1 << 28);
}

class _QuickOrderFavoriteResultData {
  final String id;
  final String productId;
  final String lookupKey;
  final String mediaKey;
  final String mediaUrl;
  final String imageUrlCache;
  final String productCode;
  final String titleCache;
  final double? salePriceCache;
  final int? stockQtyCache;
  final bool? isAvailableCache;

  const _QuickOrderFavoriteResultData({
    required this.id,
    required this.productId,
    required this.lookupKey,
    required this.mediaKey,
    required this.mediaUrl,
    required this.imageUrlCache,
    required this.productCode,
    required this.titleCache,
    required this.salePriceCache,
    required this.stockQtyCache,
    required this.isAvailableCache,
  });

  String get uniqueKey {
    final safeId = id.trim();
    if (safeId.isNotEmpty) return safeId;

    final safeLookup = lookupKey.trim();
    if (safeLookup.isNotEmpty) return safeLookup;

    final safeCode = productCode.trim();
    if (safeCode.isNotEmpty) return safeCode;

    final safeUrl = mediaUrl.trim();
    if (safeUrl.isNotEmpty) return safeUrl;

    return productId.trim();
  }

  String get preferredImageUrl {
    final safeMediaUrl = mediaUrl.trim();
    if (safeMediaUrl.isNotEmpty) return safeMediaUrl;

    final safeImageCache = imageUrlCache.trim();
    if (safeImageCache.isNotEmpty) return safeImageCache;

    return '';
  }
}

class QuickOrderStorePage {
  final String id;
  final String name;

  const QuickOrderStorePage({
    required this.id,
    required this.name,
  });
}

class _QuickOrderGovernorateOption {
  final String code;
  final String name;

  const _QuickOrderGovernorateOption({
    required this.code,
    required this.name,
  });
}

class _QuickOrderDistrictOption {
  final String stateCode;
  final String id;
  final String name;

  const _QuickOrderDistrictOption({
    required this.stateCode,
    required this.id,
    required this.name,
  });

  String get displayLabel => '$name - $id';
}

class QuickOrderSelectedItem {
  final QuickOrderProduct product;
  final int quantity;
  final String? selectedSizeId;
  final String? selectedSizeLabel;
  final String? selectedMediaKey;
  final String? selectedMediaCode;
  final double unitCost;

  const QuickOrderSelectedItem({
    required this.product,
    required this.quantity,
    this.selectedSizeId,
    this.selectedSizeLabel,
    this.selectedMediaKey,
    this.selectedMediaCode,
    this.unitCost = 0,
  });
}

enum QuickOrderPaymentMethod {
  cashOnDelivery,
  fullWallet,
  partialWallet,
}


class _QuickOrderPaymentSelection {
  final QuickOrderPaymentMethod method;
  final double walletAmount;
  final String partialAmountText;

  const _QuickOrderPaymentSelection({
    required this.method,
    required this.walletAmount,
    required this.partialAmountText,
  });
}


class QuickOrderRequest {
  final List<QuickOrderSelectedItem> items;
  final String customerName;
  final String phone;
  final String? alternatePhone;
  final String? sourcePageId;
  final String sourcePageName;
  final String governorate;
  final String city;
  final String? landmark;
  final String? processingNumber;
  final String? notes;
  final double finalPrice;
  final double deliveryFee;
  final double deliveryProfitPerOrder;
  final double finalTotal;
  final QuickOrderPaymentMethod paymentMethod;
  final String paymentMethodLabel;
  final double walletPaymentAmount;
  final double cashOnDeliveryAmount;
  final double walletAvailableBalance;

  const QuickOrderRequest({
    required this.items,
    required this.customerName,
    required this.phone,
    required this.alternatePhone,
    required this.sourcePageId,
    required this.sourcePageName,
    required this.governorate,
    required this.city,
    required this.landmark,
    required this.processingNumber,
    required this.notes,
    required this.finalPrice,
    required this.deliveryFee,
    required this.deliveryProfitPerOrder,
    required this.finalTotal,
    this.paymentMethod = QuickOrderPaymentMethod.cashOnDelivery,
    this.paymentMethodLabel = 'نقداً عند الاستلام',
    this.walletPaymentAmount = 0,
    this.cashOnDeliveryAmount = 0,
    this.walletAvailableBalance = 0,
  });
}


class _QuickOrderPaymentMethodSheet extends StatefulWidget {
  final QuickOrderPaymentMethod initialMethod;
  final double initialPartialAmount;
  final double finalTotal;
  final double walletBalance;
  final bool isLoadingWalletBalance;
  final String Function(double value) formatPrice;
  final void Function(String message) onValidationMessage;

  const _QuickOrderPaymentMethodSheet({
    required this.initialMethod,
    required this.initialPartialAmount,
    required this.finalTotal,
    required this.walletBalance,
    required this.isLoadingWalletBalance,
    required this.formatPrice,
    required this.onValidationMessage,
  });

  @override
  State<_QuickOrderPaymentMethodSheet> createState() =>
      _QuickOrderPaymentMethodSheetState();
}

class _QuickOrderPaymentMethodSheetState
    extends State<_QuickOrderPaymentMethodSheet> {
  static const String _fontFamily = 'Tajawal';

  late QuickOrderPaymentMethod _method;
  late final TextEditingController _partialController;

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod;
    _partialController = TextEditingController(
      text: widget.initialPartialAmount > 0
          ? widget.formatPrice(widget.initialPartialAmount)
          : '',
    );
  }

  @override
  void dispose() {
    _partialController.dispose();
    super.dispose();
  }

  double get _partialAmount {
    return double.tryParse(
          _partialController.text.replaceAll(',', '').trim(),
        ) ??
        0;
  }

  double get _walletAmount {
    if (widget.finalTotal <= 0) return 0;

    switch (_method) {
      case QuickOrderPaymentMethod.fullWallet:
        return widget.finalTotal;
      case QuickOrderPaymentMethod.partialWallet:
        return math.min(_partialAmount, widget.finalTotal);
      case QuickOrderPaymentMethod.cashOnDelivery:
      default:
        return 0;
    }
  }

  double get _cashAmount {
    final value = widget.finalTotal - _walletAmount;
    return value < 0 ? 0 : value;
  }

  void _confirm() {
    if (_method == QuickOrderPaymentMethod.fullWallet) {
      if (widget.finalTotal <= 0) {
        widget.onValidationMessage('أدخل مبلغ الطلب أولاً');
        return;
      }
      if (widget.walletBalance < widget.finalTotal) {
        widget.onValidationMessage('رصيد المحفظة لا يكفي');
        return;
      }
    }

    if (_method == QuickOrderPaymentMethod.partialWallet) {
      final amount = _partialAmount;
      if (widget.finalTotal <= 0) {
        widget.onValidationMessage('أدخل مبلغ الطلب أولاً');
        return;
      }
      if (amount <= 0) {
        widget.onValidationMessage('أدخل مبلغ من المحفظة');
        return;
      }
      if (amount > widget.walletBalance) {
        widget.onValidationMessage('المبلغ أكبر من رصيد المحفظة');
        return;
      }
      if (amount >= widget.finalTotal) {
        widget.onValidationMessage('اختَر دفع كامل من المحفظة');
        return;
      }
    }

    Navigator.of(context).pop(
      _QuickOrderPaymentSelection(
        method: _method,
        walletAmount:
            _method == QuickOrderPaymentMethod.partialWallet ? _partialAmount : 0,
        partialAmountText: _method == QuickOrderPaymentMethod.partialWallet
            ? _partialController.text
            : '',
      ),
    );
  }

  Widget _methodTile({
    required QuickOrderPaymentMethod method,
    required String title,
    required IconData icon,
  }) {
    final selected = _method == method;

    return InkWell(
      onTap: () => setState(() => _method = method),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary.withOpacity(0.10) : AppTheme.surfaceSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppTheme.primary : AppTheme.border,
            width: selected ? 1.2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: selected ? AppTheme.primary : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? AppTheme.primary : AppTheme.border,
                ),
              ),
              child: Icon(
                selected ? Icons.check_rounded : icon,
                size: 16,
                color: selected ? Colors.white : AppTheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: _fontFamily,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _greenLine(String text) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontFamily: _fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w900,
        color: Color(0xFF059669),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(
            left: 12,
            right: 12,
            bottom: bottomInset + 12,
          ),
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppTheme.border),
                boxShadow: AppTheme.softShadow,
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'طريقة الدفع',
                            style: TextStyle(
                              fontFamily: _fontFamily,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${widget.formatPrice(widget.finalTotal)} د.ع',
                          style: const TextStyle(
                            fontFamily: _fontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _methodTile(
                      method: QuickOrderPaymentMethod.cashOnDelivery,
                      title: 'نقداً عند الاستلام',
                      icon: Icons.payments_outlined,
                    ),
                    const SizedBox(height: 7),
                    _methodTile(
                      method: QuickOrderPaymentMethod.fullWallet,
                      title: 'دفع كامل من المحفظة',
                      icon: Icons.account_balance_wallet_rounded,
                    ),
                    const SizedBox(height: 7),
                    _methodTile(
                      method: QuickOrderPaymentMethod.partialWallet,
                      title: 'دفع جزئي من المحفظة',
                      icon: Icons.pie_chart_outline_rounded,
                    ),
                    if (_method == QuickOrderPaymentMethod.fullWallet) ...[
                      const SizedBox(height: 8),
                      _greenLine(
                        widget.isLoadingWalletBalance
                            ? 'جاري قراءة الرصيد...'
                            : 'رصيد المحفظة: ${widget.formatPrice(widget.walletBalance)} د.ع',
                      ),
                    ],
                    if (_method == QuickOrderPaymentMethod.partialWallet) ...[
                      const SizedBox(height: 9),
                      TextField(
                        controller: _partialController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          const _ThousandsSeparatorInputFormatter(),
                        ],
                        style: const TextStyle(
                          fontFamily: _fontFamily,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                        ),
                        decoration: InputDecoration(
                          hintText: 'المبلغ من المحفظة',
                          suffixText: 'د.ع',
                          isDense: true,
                          filled: true,
                          fillColor: AppTheme.surfaceSoft,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: AppTheme.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: AppTheme.primary,
                              width: 1.2,
                            ),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 7),
                      _greenLine(
                        'الرصيد ${widget.formatPrice(widget.walletBalance)} • الباقي ${widget.formatPrice(_cashAmount)}',
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(42),
                              side: BorderSide(color: AppTheme.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'إلغاء',
                              style: TextStyle(
                                fontFamily: _fontFamily,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _confirm,
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size.fromHeight(42),
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'اعتماد',
                              style: TextStyle(
                                fontFamily: _fontFamily,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickOrderPage extends StatefulWidget {
  final List<QuickOrderProduct> products;
  final List<QuickOrderStorePage> storePages;
  final String productsTable;
  final QuickOrderProduct Function(Map<String, dynamic> row) productMapper;
  final QuickOrderRequestSubmitter? onSubmitted;
  final VoidCallback? onAfterSubmitted;
  final String? ownerPhone;
  final String? ownerUserId;

  const _QuickOrderPage({
    required this.products,
    required this.storePages,
    required this.productsTable,
    required this.productMapper,
    this.onSubmitted,
    this.onAfterSubmitted,
    this.ownerPhone,
    this.ownerUserId,
  });

  @override
  State<_QuickOrderPage> createState() => _QuickOrderPageState();
}

class _QuickOrderPageState extends State<_QuickOrderPage> {
  static const String _fontFamily = 'Tajawal';

  final SupabaseClient _sb = Supabase.instance.client;

  final _formKey = GlobalKey<FormState>();

  final _searchController = TextEditingController();
  final _customerNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _alternatePhoneController = TextEditingController();
  final _cityController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _processingNumberController = TextEditingController();
  final _notesController = TextEditingController();
  final _finalPriceController = TextEditingController();
  final _partialWalletPaymentController = TextEditingController();

  String _selectedFilter = 'الكل';
  String? _selectedStorePageId;
  String? _selectedGovernorate;
  String? _selectedGovernorateCode;
  String? _selectedDistrictId;
  String? _selectedDistrictName;
  bool _showFavoritesOnly = false;
  bool _isSubmittingOrder = false;
  bool _isProcessingNumberEditable = false;
  bool _processingNumberWasChanged = false;
  bool _isLoadingWalletBalance = false;
  QuickOrderPaymentMethod _paymentMethod = QuickOrderPaymentMethod.cashOnDelivery;
  bool _isOrderDetailsStep = false;
  double _walletAvailableBalance = 0;
  double _walletPaymentAmount = 0;

  bool _isLoadingDeliveryReference = false;
  bool _isLoadingDistricts = false;
  List<_QuickOrderGovernorateOption> _deliveryGovernorates =
      const <_QuickOrderGovernorateOption>[];
  List<_QuickOrderDistrictOption> _availableDistrictOptions =
      const <_QuickOrderDistrictOption>[];

  late final Map<String, int> _quantities;
  final Map<String, int> _submittedProductQtyAdjustments = <String, int>{};
  final Map<String, int> _submittedMediaQtyAdjustments = <String, int>{};
  final Map<String, int> _submittedSizeQtyAdjustments = <String, int>{};
  late final Map<String, String?> _selectedMediaKeys;
  double _deliveryFee = _kQuickOrderDefaultDeliveryFee;
  double _deliveryProfitPerOrder = _kQuickOrderDefaultDeliveryProfitPerOrder;

  bool _isAnalyzingImage = false;
  final Set<String> _favoriteProductIds = <String>{};
  final Set<String> _favoriteExactRowKeys = <String>{};
  final Map<String, Set<String>> _favoriteMediaKeysByProduct = <String, Set<String>>{};
  final Map<String, List<_QuickOrderFavoriteResultData>>
      _favoriteResultDataByProduct = <String, List<_QuickOrderFavoriteResultData>>{};
  bool _isLoadingFavorites = false;
  String? _pickedImageName;
  String? _recognizedCode;
  String? _recognizedFingerprint;
  String? _imageSearchMessage;
  String? _lastMatchedProductId;
  String? _lastMatchedMediaKey;
  List<_QuickOrderSearchResultItem>? _imageLockedResults;

  Timer? _searchDebounce;
  String _lastFinalPriceText = '';
  List<_QuickOrderSearchResultItem>? _cachedAllSelectableResults;
  Map<String, _QuickOrderSearchResultItem>? _cachedSelectableByKey;
  String _lastPrecacheImageFingerprint = '';

  @override
  void initState() {
    super.initState();
    _quantities = <String, int>{};
    _selectedMediaKeys = {
      for (final product in widget.products) product.id: null,
    };
    if (widget.storePages.length == 1) {
      _selectedStorePageId = widget.storePages.first.id;
    }
    final cachedGovernorates = _quickOrderCachedGovernorates;
    if (cachedGovernorates != null && cachedGovernorates.isNotEmpty) {
      _deliveryGovernorates = cachedGovernorates;
    }
    _lastFinalPriceText = _finalPriceController.text;
    _finalPriceController.addListener(_handleFinalPriceChanged);
    _setProcessingNumberText(_defaultProcessingNumber());
    _loadBusinessSettings();
    _loadWalletBalance();
    _loadFavoriteSelections();
    _loadDeliveryReference();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _finalPriceController.removeListener(_handleFinalPriceChanged);
    _searchController.dispose();
    _customerNameController.dispose();
    _phoneController.dispose();
    _alternatePhoneController.dispose();
    _cityController.dispose();
    _landmarkController.dispose();
    _processingNumberController.dispose();
    _notesController.dispose();
    _finalPriceController.dispose();
    _partialWalletPaymentController.dispose();
    super.dispose();
  }

  String _defaultProcessingNumber() {
    final ownerPhone = _normalizeSubmittedPhone(widget.ownerPhone ?? '');
    if (ownerPhone.isNotEmpty) return ownerPhone;

    final currentUser = _sb.auth.currentUser;
    final meta = currentUser?.userMetadata ?? const <String, dynamic>{};

    for (final value in <Object?>[
      currentUser?.phone,
      meta['phone'],
      meta['phone_number'],
      meta['mobile'],
    ]) {
      final normalized = _normalizeSubmittedPhone(value?.toString() ?? '');
      if (normalized.isNotEmpty) return normalized;
    }

    return '';
  }

  void _setProcessingNumberText(String value) {
    final next = _normalizeSubmittedPhone(value);
    if (_processingNumberController.text == next) return;

    _processingNumberController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _toggleProcessingNumberEdit() {
    final defaultNumber = _defaultProcessingNumber();

    if (_isProcessingNumberEditable) {
      final current = _normalizeSubmittedPhone(_processingNumberController.text);
      if (current.isEmpty) {
        _setProcessingNumberText(defaultNumber);
        _processingNumberWasChanged = false;
      } else {
        _setProcessingNumberText(current);
        _processingNumberWasChanged = current != defaultNumber;
      }

      setState(() => _isProcessingNumberEditable = false);
      return;
    }

    setState(() {
      _isProcessingNumberEditable = true;
      _processingNumberWasChanged = true;
      if (_processingNumberController.text.trim().isEmpty) {
        _setProcessingNumberText(defaultNumber);
      }
    });
  }

  void _invalidateSelectableResultsCache() {
    _cachedAllSelectableResults = null;
    _cachedSelectableByKey = null;
  }

  void _handleSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      setState(() {
        _lastMatchedProductId = null;
        _lastMatchedMediaKey = null;
        _imageLockedResults = null;
      });
    });
  }

  void _clearSearchText() {
    _searchDebounce?.cancel();
    _searchController.clear();
    if (!mounted) return;
    setState(() {
      _lastMatchedProductId = null;
      _lastMatchedMediaKey = null;
      _imageLockedResults = null;
    });
  }

  _QuickOrderGovernorateOption? _findGovernorateOptionByName(String? value) {
    final target = (value ?? '').trim();
    if (target.isEmpty) return null;

    for (final item in _deliveryGovernorates) {
      if (item.name == target) {
        return item;
      }
    }
    return null;
  }

  _QuickOrderDistrictOption? _findDistrictOptionById(String? value) {
    final target = (value ?? '').trim();
    if (target.isEmpty) return null;

    for (final item in _availableDistrictOptions) {
      if (item.id == target) {
        return item;
      }
    }
    return null;
  }

  Future<List<_QuickOrderGovernorateOption>> _fetchDeliveryGovernorates() async {
    final response = await _sb
        .from(_kQuickOrderDeliveryStatesTable)
        .select('state_code, state_name')
        .eq('is_active', true)
        .order('state_name', ascending: true)
        .timeout(const Duration(seconds: 4));

    final rows = (response as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);

    final governorates = <_QuickOrderGovernorateOption>[];
    final seen = <String>{};

    for (final row in rows) {
      final code = _dialogCleanString(row['state_code']);
      final name = _dialogCleanString(row['state_name']);
      if (code.isEmpty || name.isEmpty) continue;
      final key = '$code::$name';
      if (!seen.add(key)) continue;
      governorates.add(
        _QuickOrderGovernorateOption(
          code: code,
          name: name,
        ),
      );
    }

    return governorates;
  }

  Future<List<_QuickOrderGovernorateOption>> _getDeliveryGovernoratesFast() async {
    final cached = _quickOrderCachedGovernorates;
    if (cached != null && cached.isNotEmpty) return cached;

    final future = _quickOrderGovernoratesFuture ??= _fetchDeliveryGovernorates();

    try {
      final governorates = await future;
      if (governorates.isNotEmpty) {
        _quickOrderCachedGovernorates = governorates;
      }
      return governorates;
    } catch (_) {
      if (identical(_quickOrderGovernoratesFuture, future)) {
        _quickOrderGovernoratesFuture = null;
      }
      return const <_QuickOrderGovernorateOption>[];
    }
  }

  Future<List<_QuickOrderDistrictOption>> _fetchDistrictsForStateCode(
    String stateCode,
  ) async {
    final safeCode = stateCode.trim();
    if (safeCode.isEmpty) return const <_QuickOrderDistrictOption>[];

    final response = await _sb
        .from(_kQuickOrderDeliveryDistrictsTable)
        .select('state_code, district_id, district_name')
        .eq('state_code', safeCode)
        .eq('is_active', true)
        .order('district_name', ascending: true)
        .timeout(const Duration(seconds: 4));

    final rows = (response as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);

    final districts = <_QuickOrderDistrictOption>[];
    final seen = <String>{};

    for (final row in rows) {
      final districtId = _dialogCleanString(row['district_id']);
      final districtName = _dialogCleanString(row['district_name']);
      final rowStateCode = _dialogCleanString(row['state_code']);
      if (districtId.isEmpty || districtName.isEmpty) continue;
      final key = '$rowStateCode::$districtId';
      if (!seen.add(key)) continue;
      districts.add(
        _QuickOrderDistrictOption(
          stateCode: rowStateCode,
          id: districtId,
          name: districtName,
        ),
      );
    }

    return districts;
  }

  Future<List<_QuickOrderDistrictOption>> _getDistrictsForGovernorateFast(
    String stateCode,
  ) async {
    final safeCode = stateCode.trim();
    if (safeCode.isEmpty) return const <_QuickOrderDistrictOption>[];

    final cached = _quickOrderDistrictsCache[safeCode];
    if (cached != null) return cached;

    final future = _quickOrderDistrictsFutures[safeCode] ??=
        _fetchDistrictsForStateCode(safeCode);

    try {
      final districts = await future;
      _quickOrderDistrictsCache[safeCode] = districts;
      return districts;
    } catch (_) {
      if (identical(_quickOrderDistrictsFutures[safeCode], future)) {
        _quickOrderDistrictsFutures.remove(safeCode);
      }
      return const <_QuickOrderDistrictOption>[];
    }
  }

  void _applyDistrictOptions(
    String safeCode,
    List<_QuickOrderDistrictOption> districts, {
    required bool preserveSelection,
  }) {
    String? nextDistrictId;
    String? nextDistrictName;

    if (preserveSelection) {
      final currentId = (_selectedDistrictId ?? '').trim();
      for (final item in districts) {
        if (item.stateCode == safeCode && item.id == currentId) {
          nextDistrictId = item.id;
          nextDistrictName = item.name;
          break;
        }
      }
    }

    setState(() {
      _availableDistrictOptions = districts;
      _selectedDistrictId = nextDistrictId;
      _selectedDistrictName = nextDistrictName;
      _cityController.text = nextDistrictId ?? '';
    });
  }

  Future<void> _loadDeliveryReference() async {
    if (!mounted) return;

    final cached = _quickOrderCachedGovernorates;
    if (cached != null && cached.isNotEmpty) {
      setState(() {
        _deliveryGovernorates = cached;
        _isLoadingDeliveryReference = false;
      });
      return;
    }

    setState(() => _isLoadingDeliveryReference = true);

    try {
      final governorates = await _getDeliveryGovernoratesFast();
      if (!mounted) return;

      setState(() {
        _deliveryGovernorates = governorates;
      });

      final selectedOption = _findGovernorateOptionByName(_selectedGovernorate);
      if (selectedOption != null) {
        _selectedGovernorateCode = selectedOption.code;
        unawaited(
          _loadDistrictsForGovernorate(
            selectedOption.code,
            preserveSelection: true,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deliveryGovernorates = const <_QuickOrderGovernorateOption>[];
        _availableDistrictOptions = const <_QuickOrderDistrictOption>[];
        _selectedGovernorateCode = null;
        _selectedDistrictId = null;
        _selectedDistrictName = null;
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingDeliveryReference = false);
      }
    }
  }

  Future<void> _loadDistrictsForGovernorate(
    String stateCode, {
    required bool preserveSelection,
  }) async {
    final safeCode = stateCode.trim();
    if (safeCode.isEmpty) {
      if (!mounted) return;
      setState(() {
        _availableDistrictOptions = const <_QuickOrderDistrictOption>[];
        _selectedDistrictId = null;
        _selectedDistrictName = null;
        _cityController.clear();
        _isLoadingDistricts = false;
      });
      return;
    }

    final cached = _quickOrderDistrictsCache[safeCode];
    if (cached != null) {
      if (!mounted) return;
      _applyDistrictOptions(
        safeCode,
        cached,
        preserveSelection: preserveSelection,
      );
      return;
    }

    if (mounted) {
      setState(() => _isLoadingDistricts = true);
    }

    try {
      final districts = await _getDistrictsForGovernorateFast(safeCode);
      if (!mounted) return;

      _applyDistrictOptions(
        safeCode,
        districts,
        preserveSelection: preserveSelection,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _availableDistrictOptions = const <_QuickOrderDistrictOption>[];
        _selectedDistrictId = null;
        _selectedDistrictName = null;
        _cityController.clear();
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingDistricts = false);
      }
    }
  }

  Future<void> _handleGovernorateChanged(String? value) async {
    final option = _findGovernorateOptionByName(value);

    setState(() {
      _selectedGovernorate = value;
      _selectedGovernorateCode = option?.code;
      _selectedDistrictId = null;
      _selectedDistrictName = null;
      _availableDistrictOptions = const <_QuickOrderDistrictOption>[];
      _cityController.clear();
    });

    if (option != null) {
      await _loadDistrictsForGovernorate(
        option.code,
        preserveSelection: false,
      );
      return;
    }

    // إذا المستخدم اختار المحافظة من القائمة الاحتياطية قبل اكتمال تحميل أكواد المحافظات،
    // نكمل تحميل الأكواد بالخلفية ثم نجيب المناطق بدون تجميد الواجهة.
    final selectedName = (value ?? '').trim();
    if (selectedName.isEmpty) return;

    final governorates = await _getDeliveryGovernoratesFast();
    if (!mounted) return;

    if (governorates.isNotEmpty && _deliveryGovernorates.isEmpty) {
      setState(() => _deliveryGovernorates = governorates);
    }

    final loadedOption = _findGovernorateOptionByName(selectedName);
    if (loadedOption == null) return;

    setState(() => _selectedGovernorateCode = loadedOption.code);
    await _loadDistrictsForGovernorate(
      loadedOption.code,
      preserveSelection: false,
    );
  }

  void _handleDistrictChanged(String? value) {
    final option = _findDistrictOptionById(value);

    setState(() {
      _selectedDistrictId = option?.id;
      _selectedDistrictName = option?.name;
      _cityController.text = option?.id ?? '';
    });
  }

  List<String> get _governorateNames {
    if (_deliveryGovernorates.isNotEmpty) {
      return _deliveryGovernorates.map((e) => e.name).toList(growable: false);
    }
    return _iraqGovernorates;
  }

  List<String> get _districtDropdownValues {
    return _availableDistrictOptions.map((e) => e.id).toList(growable: false);
  }

  List<String> get _filterItems {
    final set = <String>{'الكل'};
    for (final product in widget.products) {
      set.add(product.category);
    }
    return set.toList();
  }

  void _handleFinalPriceChanged() {
    if (!mounted) return;

    final currentText = _finalPriceController.text;
    if (currentText == _lastFinalPriceText) return;

    _lastFinalPriceText = currentText;
    setState(() {});
  }

  String _normalizeFavoriteProductId(String value) {
    return value.trim().toLowerCase();
  }

  String _normalizeFavoriteMediaKey(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  Set<String> _favoriteKeyVariants(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty) return const <String>{};

    final variants = <String>{};

    void addVariant(String? item) {
      final cleaned = (item ?? '').trim();
      if (cleaned.isEmpty) return;

      final normalized = _normalizeFavoriteMediaKey(cleaned);
      if (normalized.isNotEmpty) {
        variants.add(normalized);
      }

      final sharedCode = _normalizeQuickOrderSharedCode(cleaned);
      if (sharedCode.isNotEmpty) {
        variants.add(sharedCode);
      }
    }

    addVariant(raw);

    try {
      addVariant(Uri.decodeComponent(raw));
    } catch (_) {}

    final withoutQuery = raw.split('?').first.split('#').first;
    addVariant(withoutQuery);

    final doubleColonParts = raw.split('::');
    if (doubleColonParts.length > 1) {
      addVariant(doubleColonParts.last);
    }

    final slashParts = withoutQuery.split(RegExp(r'[\\/]+'));
    if (slashParts.isNotEmpty) {
      addVariant(slashParts.last);
    }

    final colonParts = raw.split(':');
    if (colonParts.length > 1) {
      addVariant(colonParts.last);
    }

    return variants;
  }

  String _favoriteRowKeyFor(String productId, String? mediaKey) {
    return '${_normalizeFavoriteProductId(productId)}::${_normalizeFavoriteMediaKey(mediaKey)}';
  }

  String _favoriteLookupKeyFromRow(Map<String, dynamic> row) {
    final values = <dynamic>[
      row['media_key'],
      row['product_code'],
      row['media_url'],
      row['image_url_cache'],
      row['id'],
    ];

    for (final value in values) {
      final text = _dialogCleanString(value);
      if (text.isNotEmpty) return text;
    }

    return '';
  }

  Future<void> _loadFavoriteSelections() async {
    final accountUserId = FavoriteProductsService.effectiveAccountUserId;
    if (accountUserId == null || accountUserId.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _invalidateSelectableResultsCache();
        _favoriteProductIds.clear();
        _favoriteExactRowKeys.clear();
        _favoriteMediaKeysByProduct.clear();
        _favoriteResultDataByProduct.clear();
        _isLoadingFavorites = false;
      });
      return;
    }

    if (mounted) {
      setState(() => _isLoadingFavorites = true);
    }

    try {
      final rows = <Map<String, dynamic>>[];
      int from = 0;

      while (true) {
        final response = await _sb
            .from(_kQuickOrderFavoritesTable)
            .select('id, product_id, media_key, media_url, product_code, image_url_cache, title_cache, sale_price_cache, stock_qty_cache, is_available_cache')
            .eq('account_user_id', accountUserId)
            .order('created_at', ascending: false)
            .range(from, from + _kQuickOrderSupabasePageSize - 1);

        if (response is! List || response.isEmpty) break;

        rows.addAll(
          response
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );

        if (response.length < _kQuickOrderSupabasePageSize) break;
        from += _kQuickOrderSupabasePageSize;
      }

      final favoriteProductIds = <String>{};
      final favoriteExactRowKeys = <String>{};
      final favoriteMediaKeysByProduct = <String, Set<String>>{};
      final favoriteResultDataByProduct =
          <String, List<_QuickOrderFavoriteResultData>>{};

      for (final row in rows) {
        final productId = _dialogCleanString(row['product_id']);
        if (productId.isEmpty) continue;

        final normalizedProductId = _normalizeFavoriteProductId(productId);
        final lookupKey = _favoriteLookupKeyFromRow(row);
        final normalizedMediaKey = _normalizeFavoriteMediaKey(lookupKey);
        final favoriteData = _QuickOrderFavoriteResultData(
          id: _dialogCleanString(row['id']),
          productId: productId,
          lookupKey: lookupKey,
          mediaKey: _dialogCleanString(row['media_key']),
          mediaUrl: _dialogCleanString(row['media_url']),
          imageUrlCache: _dialogCleanString(row['image_url_cache']),
          productCode: _dialogCleanString(row['product_code']),
          titleCache: _dialogCleanString(row['title_cache']),
          salePriceCache: _toDouble(row['sale_price_cache']),
          stockQtyCache: _dialogToInt(row['stock_qty_cache']),
          isAvailableCache: _dialogToBoolNullable(row['is_available_cache']),
        );

        favoriteProductIds.add(normalizedProductId);
        favoriteExactRowKeys.add(_favoriteRowKeyFor(productId, normalizedMediaKey));
        favoriteMediaKeysByProduct
            .putIfAbsent(normalizedProductId, () => <String>{})
            .add(normalizedMediaKey);
        favoriteResultDataByProduct
            .putIfAbsent(
              normalizedProductId,
              () => <_QuickOrderFavoriteResultData>[],
            )
            .add(favoriteData);
      }

      if (!mounted) return;
      setState(() {
        _invalidateSelectableResultsCache();
        _favoriteProductIds
          ..clear()
          ..addAll(favoriteProductIds);
        _favoriteExactRowKeys
          ..clear()
          ..addAll(favoriteExactRowKeys);
        _favoriteMediaKeysByProduct
          ..clear()
          ..addAll(
            favoriteMediaKeysByProduct.map(
              (key, value) => MapEntry(key, Set<String>.from(value)),
            ),
          );
        _favoriteResultDataByProduct
          ..clear()
          ..addAll(
            favoriteResultDataByProduct.map(
              (key, value) => MapEntry(
                key,
                List<_QuickOrderFavoriteResultData>.from(value),
              ),
            ),
          );
        _isLoadingFavorites = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _invalidateSelectableResultsCache();
        _favoriteProductIds.clear();
        _favoriteExactRowKeys.clear();
        _favoriteMediaKeysByProduct.clear();
        _favoriteResultDataByProduct.clear();
        _isLoadingFavorites = false;
      });
    }
  }

  Future<void> _toggleFavoritesOnly() async {
    final willShowFavoritesOnly = !_showFavoritesOnly;

    if (willShowFavoritesOnly) {
      await _loadFavoriteSelections();
    }

    if (!mounted) return;
    setState(() {
      _showFavoritesOnly = willShowFavoritesOnly;
      if (willShowFavoritesOnly) {
        _searchController.clear();
        _selectedFilter = 'الكل';
        _imageLockedResults = null;
      }
      _lastMatchedProductId = null;
      _lastMatchedMediaKey = null;
    });
  }

  Set<String> _favoriteMediaCandidatesFor(
    QuickOrderProduct product,
    QuickOrderProductMedia? media,
  ) {
    final candidates = <String>{};

    void add(dynamic value) {
      candidates.addAll(_favoriteKeyVariants(value?.toString()));
    }

    void addCombined(dynamic value) {
      final cleanValue = value?.toString().trim() ?? '';
      if (cleanValue.isEmpty) return;
      add('${product.id}::$cleanValue');
    }

    add(product.id);
    add(product.code);
    for (final code in product.relatedCodes) {
      add(code);
    }

    if (media != null) {
      add(media.key);
      add(media.code);
      add(media.mediaUrl);
      addCombined(media.key);
      addCombined(media.code);
      addCombined(media.mediaUrl);

      for (final code in media.relatedCodes) {
        add(code);
        addCombined(code);
      }
      for (final code in media.allCodes) {
        add(code);
        addCombined(code);
      }
    }

    return candidates;
  }

  QuickOrderProductMedia _favoriteSyntheticMediaForProduct(
    QuickOrderProduct product,
    _QuickOrderFavoriteResultData favoriteData,
  ) {
    // المفضلة قديمة أحياناً وتحتفظ بكمية كاش قديمة مثل 4.
    // هنا نربط صف المفضلة بالميديا الحية داخل المنتج أولاً، حتى تظهر
    // نفس كمية شريط البحث بالكود مثل A8 = 6.
    final matchedMedia =
        _findFavoriteMediaForProduct(
          product,
          favoriteData.lookupKey,
          fallbackToFirstVisual: false,
        ) ??
            _findFavoriteMediaForProduct(
              product,
              favoriteData.mediaKey,
              fallbackToFirstVisual: false,
            ) ??
            _findFavoriteMediaForProduct(
              product,
              favoriteData.productCode,
              fallbackToFirstVisual: false,
            ) ??
            _findFavoriteMediaForProduct(
              product,
              favoriteData.mediaUrl,
              fallbackToFirstVisual: false,
            ) ??
            _findFavoriteMediaForProduct(
              product,
              favoriteData.imageUrlCache,
              fallbackToFirstVisual: false,
            ) ??
            product.firstVisualMedia;

    final productHasMediaLevelStock =
        product.mediaItems.any((media) => media.hasExplicitStock);
    final useLiveMediaStock = matchedMedia?.hasExplicitStock ?? false;
    final useLiveProductStock =
        !useLiveMediaStock && !productHasMediaLevelStock && product.hasExplicitStock;
    final useFavoriteCacheStock =
        !useLiveMediaStock && !useLiveProductStock && matchedMedia == null;

    final imageUrl = _firstNonEmpty([
      matchedMedia?.mediaUrl,
      favoriteData.preferredImageUrl,
      product.imageUrl,
    ]);
    final code = _firstNonEmpty([
      matchedMedia?.code,
      favoriteData.productCode,
      product.code,
    ]);
    final key = _firstNonEmpty([
      matchedMedia?.key,
      favoriteData.mediaKey,
      favoriteData.lookupKey,
      favoriteData.productCode,
      code,
      favoriteData.uniqueKey,
    ]);
    final stockQty = useLiveMediaStock
        ? (matchedMedia?.stockQty ?? 0)
        : (useLiveProductStock
            ? product.stockQty
            : (useFavoriteCacheStock ? (favoriteData.stockQtyCache ?? 0) : 0));
    final reservedQty = useLiveMediaStock
        ? (matchedMedia?.reservedQty ?? 0)
        : (useLiveProductStock ? product.reservedQty : 0);
    final isAvailable = useLiveMediaStock
        ? (matchedMedia?.isAvailable ?? product.isAvailable)
        : (useLiveProductStock
            ? product.isAvailable
            : (matchedMedia?.isAvailable ??
                favoriteData.isAvailableCache ??
                product.isAvailable));
    final hasStockData = useLiveMediaStock ||
        useLiveProductStock ||
        (useFavoriteCacheStock && favoriteData.stockQtyCache != null);

    return QuickOrderProductMedia(
      key: key,
      mediaUrl: imageUrl,
      isVideo: false,
      code: code,
      relatedCodes: <String>[
        if (favoriteData.lookupKey.trim().isNotEmpty) favoriteData.lookupKey.trim(),
        if (favoriteData.mediaKey.trim().isNotEmpty) favoriteData.mediaKey.trim(),
        if (favoriteData.productCode.trim().isNotEmpty) favoriteData.productCode.trim(),
        ...product.relatedCodes,
      ],
      searchAliases: <String>[
        ...product.searchAliases,
        ...?matchedMedia?.searchAliases,
      ],
      imageFingerprints: product.imageFingerprints,
      description: matchedMedia?.description ?? '',
      measurements: matchedMedia?.measurements ?? '',
      stockQty: stockQty,
      reservedQty: reservedQty,
      isAvailable: isAvailable,
      hasStockData: hasStockData,
    );
  }

  QuickOrderProduct _favoriteProductForResult(
    QuickOrderProduct product,
    _QuickOrderFavoriteResultData favoriteData,
    QuickOrderProductMedia favoriteMedia,
  ) {
    final title = _firstNonEmpty([
      favoriteData.titleCache,
      product.title,
    ]);
    final price = (favoriteData.salePriceCache != null &&
            favoriteData.salePriceCache! > 0)
        ? favoriteData.salePriceCache!
        : product.price;
    final imageUrl = _firstNonEmpty([
      favoriteMedia.mediaUrl,
      product.imageUrl,
    ]);
    final code = _firstNonEmpty([
      favoriteMedia.code,
      favoriteData.productCode,
      product.code,
    ]);
    final mediaItems = <QuickOrderProductMedia>[
      favoriteMedia,
      ...product.mediaItems.where(
        (item) => item.key.trim().toLowerCase() !=
            favoriteMedia.key.trim().toLowerCase(),
      ),
    ];

    return QuickOrderProduct(
      id: product.id,
      title: title.isEmpty ? product.title : title,
      category: product.category,
      code: code,
      relatedCodes: <String>[
        if (favoriteData.lookupKey.trim().isNotEmpty) favoriteData.lookupKey.trim(),
        if (favoriteData.mediaKey.trim().isNotEmpty) favoriteData.mediaKey.trim(),
        ...product.relatedCodes,
      ],
      price: price,
      costPrice: product.costPrice,
      imageUrl: imageUrl,
      mediaItems: mediaItems,
      sizes: product.sizes,
      searchAliases: product.searchAliases,
      imageFingerprints: product.imageFingerprints,
      isFavorite: true,
      isPrivate: product.isPrivate,
      stockQty: product.stockQty,
      reservedQty: product.reservedQty,
      isAvailable: product.isAvailable,
      hasStockData: product.hasStockData,
    );
  }

  QuickOrderProductMedia? _findFavoriteMediaForProduct(
    QuickOrderProduct product,
    String favoriteMediaKey, {
    bool fallbackToFirstVisual = true,
  }) {
    final favoriteVariants = _favoriteKeyVariants(favoriteMediaKey);
    if (favoriteVariants.isEmpty) {
      return fallbackToFirstVisual ? product.firstVisualMedia : null;
    }

    for (final media in product.mediaItems) {
      final candidates = _favoriteMediaCandidatesFor(product, media);
      if (candidates.any(favoriteVariants.contains)) {
        return product.resolveOrderMedia(media);
      }
    }

    return fallbackToFirstVisual ? product.firstVisualMedia : null;
  }

  List<_QuickOrderSearchResultItem> _favoriteOnlyResultItems() {
    final results = <_QuickOrderSearchResultItem>[];

    for (final product in widget.products) {
      final productId = _normalizeFavoriteProductId(product.id);
      if (!_favoriteProductIds.contains(productId)) continue;

      final favoriteRows = _favoriteResultDataByProduct[productId];
      if (favoriteRows != null && favoriteRows.isNotEmpty) {
        for (final favoriteData in favoriteRows) {
          final favoriteMedia = _favoriteSyntheticMediaForProduct(
            product,
            favoriteData,
          );
          final favoriteProduct = _favoriteProductForResult(
            product,
            favoriteData,
            favoriteMedia,
          );

          results.add(
            _QuickOrderSearchResultItem(
              product: favoriteProduct,
              media: favoriteMedia,
              favoriteMediaKey: favoriteData.uniqueKey,
            ),
          );
        }
        continue;
      }

      final favoriteMediaKeys = _favoriteMediaKeysByProduct[productId] ?? const <String>{};
      if (favoriteMediaKeys.isEmpty) {
        results.add(
          _QuickOrderSearchResultItem(
            product: product,
            media: product.firstVisualMedia,
            favoriteMediaKey: null,
          ),
        );
        continue;
      }

      for (final favoriteMediaKey in favoriteMediaKeys) {
        results.add(
          _QuickOrderSearchResultItem(
            product: product,
            media: _findFavoriteMediaForProduct(product, favoriteMediaKey),
            favoriteMediaKey: favoriteMediaKey,
          ),
        );
      }
    }

    return _dedupeSearchResultItems(results);
  }

  bool _passesFavoritesFilter(_QuickOrderSearchResultItem item) {
    if (!_showFavoritesOnly) return true;

    final productId = _normalizeFavoriteProductId(item.product.id);
    if (productId.isEmpty || !_favoriteProductIds.contains(productId)) {
      return false;
    }

    final favoriteMediaKeys = _favoriteMediaKeysByProduct[productId] ?? const <String>{};
    if (favoriteMediaKeys.isEmpty || favoriteMediaKeys.contains('')) {
      return true;
    }

    final itemFavoriteKey = _normalizeFavoriteMediaKey(item.favoriteMediaKey);
    if (itemFavoriteKey.isNotEmpty && favoriteMediaKeys.contains(itemFavoriteKey)) {
      return true;
    }

    final candidates = _favoriteMediaCandidatesFor(item.product, item.media);
    for (final favoriteMediaKey in favoriteMediaKeys) {
      final favoriteVariants = _favoriteKeyVariants(favoriteMediaKey);
      if (favoriteVariants.isEmpty || candidates.any(favoriteVariants.contains)) {
        return true;
      }
    }

    return false;
  }

  Future<void> _handleFavoriteFilterTap() async {
    await _toggleFavoritesOnly();
  }

  List<_QuickOrderCodePickerEntry> _buildCodePickerEntries() {
    final entries = <_QuickOrderCodePickerEntry>[];
    final seenCodes = <String>{};

    for (final product in widget.products) {
      final productResults = _productResultItems(
        product,
        rawQuery: '',
      );

      for (final result in productResults) {
        final displayMedia = _resolvePreferredMedia(
          result.product,
          preferredMedia: result.media,
          preferExplicitSelection: true,
        );
        final code = _resolveProductDisplayCode(
          result.product,
          preferredMedia: displayMedia,
        ).trim();
        final normalizedCode = _normalizeQuickOrderSharedCode(code);

        if (code.isEmpty || normalizedCode.isEmpty) continue;
        if (!seenCodes.add(normalizedCode)) continue;

        final currentQty = _qtyForResult(result);
        final maxAllowed = _maxAllowedQtyForResult(result);
        final maxAdditional = math.max(maxAllowed - currentQty, 0).toInt();

        entries.add(
          _QuickOrderCodePickerEntry(
            code: code,
            normalizedCode: normalizedCode,
            rowKey: result.rowKey,
            result: result,
            maxAdditional: maxAdditional,
          ),
        );
      }
    }

    entries.sort((a, b) => _compareQuickOrderCodeText(a.code, b.code));
    return entries;
  }

  Future<void> _openCodePickerPage() async {
    FocusScope.of(context).unfocus();

    final entries = _buildCodePickerEntries();
    if (entries.isEmpty) {
      _showRizqTopToast(context, 'ماكو أكواد منتجات متاحة حالياً');
      return;
    }

    final selectedCounts = await Navigator.of(context).push<Map<String, int>>(
      MaterialPageRoute(
        builder: (_) => _QuickOrderCodePickerPage(entries: entries),
      ),
    );

    if (!mounted || selectedCounts == null || selectedCounts.isEmpty) return;

    final matchedResults = <_QuickOrderSearchResultItem>[];
    int addedCount = 0;
    int skippedCount = 0;

    setState(() {
      final selectableByKey = _selectableResultsByKey;

      for (final selection in selectedCounts.entries) {
        final requestedQty = selection.value;
        if (requestedQty <= 0) continue;

        final result = selectableByKey[selection.key];
        if (result == null) continue;

        final rowKey = result.rowKey;
        final currentQty = _quantities[rowKey] ?? 0;
        final maxAllowed = _maxAllowedQtyForResult(result);
        final nextQty = math.min(currentQty + requestedQty, maxAllowed).toInt();
        final appliedQty = math.max(nextQty - currentQty, 0).toInt();

        if (appliedQty <= 0) {
          skippedCount += requestedQty;
          continue;
        }

        _quantities[rowKey] = nextQty;
        addedCount += appliedQty;
        if (appliedQty < requestedQty) {
          skippedCount += requestedQty - appliedQty;
        }

        final preferredMedia = _resolveRealStockMediaForResult(result) ??
            result.product.resolveOrderMedia(result.media);
        final mediaKey = preferredMedia?.key.trim() ?? '';
        if (mediaKey.isNotEmpty) {
          _selectedMediaKeys[result.product.id] = mediaKey;
        }

        matchedResults.add(result);
      }

      if (matchedResults.isNotEmpty) {
        _invalidateSelectableResultsCache();
        final deduped = _dedupeSearchResultItems(matchedResults);
        _searchController.clear();
        _selectedFilter = 'الكل';
        _showFavoritesOnly = false;
        _imageLockedResults = deduped;
        _lastMatchedProductId = deduped.first.product.id;
        final firstMedia = _resolveRealStockMediaForResult(deduped.first) ??
            deduped.first.product.resolveOrderMedia(deduped.first.media);
        _lastMatchedMediaKey = firstMedia?.key;
      }
    });

    if (!mounted) return;

    if (addedCount <= 0) {
      _showRizqTopToast(context, 'ماكو كمية متاحة للأكواد المختارة');
      return;
    }
    _showRizqTopToast(context, skippedCount > 0
              ? 'تمت إضافة $addedCount قطعة، وتجاوزت بعض الأكواد الكمية المتاحة'
              : 'تمت إضافة $addedCount قطعة من الأكواد المختارة');
  }

  Future<void> _loadBusinessSettings() async {
    double resolvedDeliveryFee = _kQuickOrderDefaultDeliveryFee;
    double resolvedDeliveryProfit = _kQuickOrderDefaultDeliveryProfitPerOrder;

    for (final table in _kQuickOrderBusinessSettingsTableCandidates) {
      try {
        final dynamic row = await _sb.from(table).select().limit(1).maybeSingle();
        if (row != null && row is Map) {
          final data = Map<String, dynamic>.from(row as Map);
          final storedDeliveryFee = _toDouble(
            data['delivery_fee_to_customer'] ??
                data['delivery_fee'] ??
                data['customer_delivery_fee'],
          );
          final storedDeliveryProfit = _toDouble(
            data['delivery_profit_per_order'] ??
                data['delivery_profit'] ??
                data['owner_delivery_profit'],
          );

          if (storedDeliveryFee != null && storedDeliveryFee > 0) {
            resolvedDeliveryFee = storedDeliveryFee;
          }
          if (storedDeliveryProfit != null && storedDeliveryProfit > 0) {
            resolvedDeliveryProfit = storedDeliveryProfit;
          }
          break;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _deliveryFee = resolvedDeliveryFee;
      _deliveryProfitPerOrder = resolvedDeliveryProfit;
    });
  }

  Future<void> _loadWalletBalance() async {
    if (!mounted) return;

    setState(() => _isLoadingWalletBalance = true);

    try {
      final fallbackUserId = _sb.auth.currentUser?.id ?? '';
      final walletUserId = _dialogCleanString(widget.ownerUserId).isNotEmpty
          ? _dialogCleanString(widget.ownerUserId)
          : fallbackUserId;

      if (walletUserId.trim().isEmpty) {
        if (!mounted) return;
        setState(() => _walletAvailableBalance = 0);
        return;
      }

      final row = await _sb
          .from('wallet_accounts')
          .select('available_balance, balance')
          .eq('user_id', walletUserId)
          .maybeSingle();

      if (!mounted) return;

      if (row == null) {
        setState(() => _walletAvailableBalance = 0);
        return;
      }

      final data = Map<String, dynamic>.from(row as Map);
      final available = _toDouble(data['available_balance']) ??
          _toDouble(data['balance']) ??
          0;

      setState(() => _walletAvailableBalance = available < 0 ? 0 : available);
    } catch (_) {
      if (!mounted) return;
      setState(() => _walletAvailableBalance = 0);
    } finally {
      if (mounted) {
        setState(() => _isLoadingWalletBalance = false);
      }
    }
  }

  String _paymentMethodLabel(QuickOrderPaymentMethod method) {
    switch (method) {
      case QuickOrderPaymentMethod.fullWallet:
        return 'دفع كامل من المحفظة';
      case QuickOrderPaymentMethod.partialWallet:
        return 'دفع جزئي من المحفظة';
      case QuickOrderPaymentMethod.cashOnDelivery:
      default:
        return 'نقداً عند الاستلام';
    }
  }

  IconData _paymentMethodIcon(QuickOrderPaymentMethod method) {
    switch (method) {
      case QuickOrderPaymentMethod.fullWallet:
        return Icons.account_balance_wallet_rounded;
      case QuickOrderPaymentMethod.partialWallet:
        return Icons.pie_chart_outline_rounded;
      case QuickOrderPaymentMethod.cashOnDelivery:
      default:
        return Icons.payments_outlined;
    }
  }

  double _resolvedWalletPaymentAmount(double finalTotal) {
    if (finalTotal <= 0) return 0;

    switch (_paymentMethod) {
      case QuickOrderPaymentMethod.fullWallet:
        return finalTotal;
      case QuickOrderPaymentMethod.partialWallet:
        return math.min(_walletPaymentAmount, finalTotal);
      case QuickOrderPaymentMethod.cashOnDelivery:
      default:
        return 0;
    }
  }

  double _resolvedCashOnDeliveryAmount(double finalTotal) {
    final remaining = finalTotal - _resolvedWalletPaymentAmount(finalTotal);
    return remaining < 0 ? 0 : remaining;
  }

  String _paymentSummaryText(double finalTotal) {
    final walletAmount = _resolvedWalletPaymentAmount(finalTotal);
    final cashAmount = _resolvedCashOnDeliveryAmount(finalTotal);

    switch (_paymentMethod) {
      case QuickOrderPaymentMethod.fullWallet:
        return 'مدفوع من المحفظة';
      case QuickOrderPaymentMethod.partialWallet:
        return 'محفظة ${_formatPrice(walletAmount)} • نقداً ${_formatPrice(cashAmount)}';
      case QuickOrderPaymentMethod.cashOnDelivery:
      default:
        return 'نقداً عند الاستلام';
    }
  }

  String _composeOrderNotesWithPayment({
    required double finalTotal,
    required double walletAmount,
    required double cashAmount,
  }) {
    final userNotes = _notesController.text.trim();
    final buffer = StringBuffer();

    if (userNotes.isNotEmpty) {
      buffer.writeln(userNotes);
    }

    buffer.write('طريقة الدفع: ${_paymentMethodLabel(_paymentMethod)}');

    if (_paymentMethod != QuickOrderPaymentMethod.cashOnDelivery) {
      buffer.write(' - مدفوع من المحفظة: ${_formatPrice(walletAmount)} د.ع');
      buffer.write(' - المتبقي عند الاستلام: ${_formatPrice(cashAmount)} د.ع');
      buffer.write(' - إجمالي الطلب: ${_formatPrice(finalTotal)} د.ع');
    }

    return buffer.toString().trim();
  }

  void _showQuickOrderSnack(String message) {
    if (!mounted) return;
    _showRizqTopToast(context, message);
  }

  void _openOrderDetailsStep() {
    FocusScope.of(context).unfocus();

    if (_selectedItemsCount() <= 0) {
      _showQuickOrderSnack('اختر منتج واحد على الأقل قبل متابعة بيانات الزبون');
    }
  }

  void _backToProductStep() {
    FocusScope.of(context).unfocus();
  }

  bool _validatePaymentSelection(double finalTotal) {
    if (_paymentMethod == QuickOrderPaymentMethod.cashOnDelivery) return true;

    if (finalTotal <= 0) {
      _showQuickOrderSnack('أدخل مبلغ الطلب قبل اختيار الدفع من المحفظة');
      return false;
    }

    if (_paymentMethod == QuickOrderPaymentMethod.fullWallet) {
      if (_walletAvailableBalance < finalTotal) {
        _showQuickOrderSnack('رصيد المحفظة لا يغطي مبلغ الطلب الكامل');
        return false;
      }
      return true;
    }

    final walletAmount = _walletPaymentAmount;
    if (walletAmount <= 0) {
      _showQuickOrderSnack('أدخل مبلغ الدفع الجزئي من المحفظة');
      return false;
    }

    if (walletAmount > _walletAvailableBalance) {
      _showQuickOrderSnack('مبلغ الدفع الجزئي أكبر من رصيد المحفظة');
      return false;
    }

    if (walletAmount >= finalTotal) {
      _showQuickOrderSnack('للدفع الكامل اختَر دفع كامل من المحفظة');
      return false;
    }

    return true;
  }

  Future<void> _openPaymentMethodSheet(double finalTotal) async {
    FocusScope.of(context).unfocus();

    if (_walletAvailableBalance <= 0 && !_isLoadingWalletBalance) {
      await _loadWalletBalance();
      if (!mounted) return;
    }

    final result = await showModalBottomSheet<_QuickOrderPaymentSelection>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return _QuickOrderPaymentMethodSheet(
          initialMethod: _paymentMethod,
          initialPartialAmount: _walletPaymentAmount,
          finalTotal: finalTotal,
          walletBalance: _walletAvailableBalance,
          isLoadingWalletBalance: _isLoadingWalletBalance,
          formatPrice: _formatPrice,
          onValidationMessage: _showQuickOrderSnack,
        );
      },
    );

    if (!mounted || result == null) return;

    setState(() {
      _paymentMethod = result.method;
      _walletPaymentAmount = result.method == QuickOrderPaymentMethod.partialWallet
          ? result.walletAmount
          : 0;
      _partialWalletPaymentController.text =
          result.method == QuickOrderPaymentMethod.partialWallet
              ? result.partialAmountText
              : '';
    });
  }


  Widget _buildPaymentMethodSelector(double finalTotal) {
    final walletAmount = _resolvedWalletPaymentAmount(finalTotal);
    final cashAmount = _resolvedCashOnDeliveryAmount(finalTotal);
    final hasWalletPayment =
        _paymentMethod != QuickOrderPaymentMethod.cashOnDelivery;

    return InkWell(
      onTap: () => _openPaymentMethodSheet(finalTotal),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.softShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                _paymentMethodIcon(_paymentMethod),
                color: AppTheme.primary,
                size: 18,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'طريقة الدفع',
                    style: TextStyle(
                      fontFamily: _fontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _paymentMethodLabel(_paymentMethod),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: _fontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  if (hasWalletPayment) ...[
                    const SizedBox(height: 3),
                    Text(
                      _paymentMethod == QuickOrderPaymentMethod.fullWallet
                          ? 'محفظة: ${_formatPrice(walletAmount)} د.ع'
                          : 'محفظة: ${_formatPrice(walletAmount)} د.ع • نقداً: ${_formatPrice(cashAmount)} د.ع',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 10.8,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: AppTheme.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }


  double get _effectiveDeliveryFee =>
      _deliveryFee > 0 ? _deliveryFee : _kQuickOrderDefaultDeliveryFee;

  double get _effectiveDeliveryProfitPerOrder => _deliveryProfitPerOrder > 0
      ? _deliveryProfitPerOrder
      : _kQuickOrderDefaultDeliveryProfitPerOrder;

  double get _typedFinalTotalWithDelivery =>
      double.tryParse(_finalPriceController.text.replaceAll(',', '').trim()) ?? 0;

  double _effectiveSubtotalWithoutDelivery(double baseTotal) {
    final typedTotalWithDelivery = _typedFinalTotalWithDelivery;
    if (typedTotalWithDelivery > 0) {
      final subtotal = typedTotalWithDelivery - _effectiveDeliveryFee;
      return subtotal > 0 ? subtotal : 0;
    }

    return baseTotal;
  }

  double _finalTotalWithDelivery(double baseTotal) {
    final typedTotalWithDelivery = _typedFinalTotalWithDelivery;
    if (typedTotalWithDelivery > 0) return typedTotalWithDelivery;

    return baseTotal + _effectiveDeliveryFee;
  }

  double _selectedProductsCostTotal() {
    double total = 0;

    for (final result in _selectedResults) {
      final qty = _qtyForResult(result);
      if (qty <= 0) continue;
      final unitCost = result.product.costPrice > 0
          ? result.product.costPrice
          : result.product.price;
      total += unitCost * qty;
    }

    return total;
  }

  double _merchantProfitPreview(double baseTotal) {
    final subtotalWithoutDelivery = _effectiveSubtotalWithoutDelivery(baseTotal);
    final profit = subtotalWithoutDelivery - baseTotal;
    return profit < 0 ? 0 : profit;
  }

  String _selectionRowKey(
    QuickOrderProduct product, [
    QuickOrderProductMedia? media,
  ]) {
    return '${product.id}::${product.resolveOrderMedia(media)?.key ?? 'product'}';
  }

  int _selectedQtyForProduct(
    String productId, {
    String? excludingRowKey,
  }) {
    int total = 0;

    for (final entry in _quantities.entries) {
      if (entry.value <= 0) continue;
      if (excludingRowKey != null && entry.key == excludingRowKey) continue;
      if (entry.key.startsWith('$productId::')) {
        total += entry.value;
      }
    }

    return total;
  }

  int _selectedQtyForSizeOption(
    String productId,
    String sizeId, {
    String? excludingRowKey,
  }) {
    final normalizedSizeId = sizeId.trim().toLowerCase();
    if (normalizedSizeId.isEmpty) return 0;

    int total = 0;
    final selectableByKey = _selectableResultsByKey;

    for (final entry in _quantities.entries) {
      if (entry.value <= 0) continue;
      if (excludingRowKey != null && entry.key == excludingRowKey) continue;

      final selectedResult = selectableByKey[entry.key];
      if (selectedResult == null || selectedResult.product.id != productId) {
        continue;
      }

      final selectedSize = _resolveAutoSelectedSizeOption(selectedResult.product);
      final selectedSizeId = selectedSize?.id.trim().toLowerCase() ?? '';
      if (selectedSizeId == normalizedSizeId) {
        total += entry.value;
      }
    }

    return total;
  }

  String _stockAdjustmentProductKey(String productId) {
    return productId.trim().toLowerCase();
  }

  String _stockAdjustmentVariantKey(String productId, String variantId) {
    final safeProductId = productId.trim().toLowerCase();
    final safeVariantId = variantId.trim().toLowerCase();
    if (safeProductId.isEmpty || safeVariantId.isEmpty) return '';
    return '$safeProductId::$safeVariantId';
  }

  void _addSubmittedQtyAdjustment(
    Map<String, int> target,
    String key,
    int quantity,
  ) {
    if (key.trim().isEmpty || quantity <= 0) return;
    target[key] = (target[key] ?? 0) + quantity;
  }

  int _submittedProductQtyAdjustment(String productId) {
    final key = _stockAdjustmentProductKey(productId);
    if (key.isEmpty) return 0;
    return _submittedProductQtyAdjustments[key] ?? 0;
  }

  int _submittedMediaQtyAdjustment(String productId, String mediaKey) {
    final key = _stockAdjustmentVariantKey(productId, mediaKey);
    if (key.isEmpty) return 0;
    return _submittedMediaQtyAdjustments[key] ?? 0;
  }

  int _submittedSizeQtyAdjustment(String productId, String sizeId) {
    final key = _stockAdjustmentVariantKey(productId, sizeId);
    if (key.isEmpty) return 0;
    return _submittedSizeQtyAdjustments[key] ?? 0;
  }

  void _applySuccessfulSubmitStockAdjustments() {
    for (final result in _selectedResults) {
      final quantity = _qtyForResult(result);
      if (quantity <= 0) continue;

      final product = result.product;
      final productKey = _stockAdjustmentProductKey(product.id);
      if (productKey.isNotEmpty) {
        _addSubmittedQtyAdjustment(
          _submittedProductQtyAdjustments,
          productKey,
          quantity,
        );
      }

      final stockMedia = _resolveRealStockMediaForResult(result) ??
          product.resolveOrderMedia(result.media);
      final mediaKey = stockMedia?.key.trim() ?? '';
      if (mediaKey.isNotEmpty) {
        _addSubmittedQtyAdjustment(
          _submittedMediaQtyAdjustments,
          _stockAdjustmentVariantKey(product.id, mediaKey),
          quantity,
        );
      }

      final selectedSize = _resolveAutoSelectedSizeOption(product);
      final sizeId = selectedSize?.id.trim() ?? '';
      if (sizeId.isNotEmpty) {
        _addSubmittedQtyAdjustment(
          _submittedSizeQtyAdjustments,
          _stockAdjustmentVariantKey(product.id, sizeId),
          quantity,
        );
      }
    }

    _invalidateSelectableResultsCache();
  }

  bool _looksLikeStockCode(String value) {
    final normalized = _normalizeQuickOrderSharedCode(value);
    if (normalized.length < 2) return false;
    return RegExp(r'[0-9]').hasMatch(normalized);
  }

  QuickOrderProductMedia? _resolveRealStockMediaForResult(
    _QuickOrderSearchResultItem result,
  ) {
    final product = result.product;
    final preferredMedia = product.resolveOrderMedia(result.media);

    if (preferredMedia != null && preferredMedia.hasExplicitStock) {
      return preferredMedia;
    }

    final candidates = <String>{};

    void addCandidate(dynamic value, {bool requireCodeLike = false}) {
      final raw = (value ?? '').toString().trim();
      if (raw.isEmpty) return;
      if (requireCodeLike && !_looksLikeStockCode(raw)) return;

      candidates.add(raw);
      candidates.addAll(_favoriteKeyVariants(raw));
      final shared = _normalizeQuickOrderSharedCode(raw);
      if (shared.isNotEmpty) candidates.add(shared);
    }

    addCandidate(result.favoriteMediaKey);
    addCandidate(_lastMatchedMediaKey);
    addCandidate(_selectedMediaKeys[product.id]);

    if (_looksLikeStockCode(_searchController.text)) {
      addCandidate(_searchController.text, requireCodeLike: true);
    }

    if (preferredMedia != null) {
      addCandidate(preferredMedia.key);
      addCandidate(preferredMedia.code);
      addCandidate(preferredMedia.mediaUrl);
      for (final code in preferredMedia.allCodes) {
        addCandidate(code);
      }
      for (final alias in preferredMedia.searchAliases) {
        addCandidate(alias, requireCodeLike: true);
      }
    }

    QuickOrderProductMedia? firstMatchedMedia;

    for (final candidate in candidates) {
      final matched = _findMediaByKey(product, candidate);
      if (matched == null) continue;

      final resolved = product.resolveOrderMedia(matched) ?? matched;
      firstMatchedMedia ??= resolved;

      if (resolved.hasExplicitStock) {
        return resolved;
      }
    }

    return firstMatchedMedia ?? preferredMedia;
  }

  int? _availableQtyForResult(_QuickOrderSearchResultItem result) {
    final constraints = <int>[];
    final product = result.product;
    final stockMedia = _resolveRealStockMediaForResult(result);
    final selectedSize = _resolveAutoSelectedSizeOption(product);
    final hasMediaStock = stockMedia != null && stockMedia.hasExplicitStock;
    final productHasMediaLevelStock =
        product.mediaItems.any((media) => media.hasExplicitStock);

    // كمية الكود/الصورة هي الأصل. إذا الكارد يمثل A8 مثلاً، لا نعتمد
    // على كمية المنتج العامة لأنها مجموع كل الصور وقد تسمح بإضافة كود منتهي.
    if (hasMediaStock) {
      final submittedMediaQty = _submittedMediaQtyAdjustment(
        product.id,
        stockMedia.key,
      );
      constraints.add(
        math.max(stockMedia.availableQty - submittedMediaQty, 0),
      );
    } else if (!productHasMediaLevelStock && product.hasExplicitStock) {
      final submittedProductQty = _submittedProductQtyAdjustment(product.id);
      constraints.add(
        math.max(product.availableQty - submittedProductQty, 0),
      );
    }

    if (selectedSize != null && selectedSize.hasExplicitStock) {
      final submittedSizeQty = _submittedSizeQtyAdjustment(
        product.id,
        selectedSize.id,
      );
      constraints.add(
        math.max(selectedSize.availableQty - submittedSizeQty, 0),
      );
    }

    if (constraints.isEmpty) return null;
    return constraints.reduce(math.min);
  }

  int _selectedQtyForStockMedia(
    String productId,
    String mediaKey, {
    String? excludingRowKey,
  }) {
    final normalizedMediaKey = mediaKey.trim().toLowerCase();
    if (normalizedMediaKey.isEmpty) return 0;

    int total = 0;
    final selectableByKey = _selectableResultsByKey;

    for (final entry in _quantities.entries) {
      if (entry.value <= 0) continue;
      if (excludingRowKey != null && entry.key == excludingRowKey) continue;

      final selectedResult = selectableByKey[entry.key];
      if (selectedResult == null || selectedResult.product.id != productId) {
        continue;
      }

      final selectedMedia = _resolveRealStockMediaForResult(selectedResult) ??
          selectedResult.product.resolveOrderMedia(selectedResult.media);
      final selectedMediaKey = selectedMedia?.key.trim().toLowerCase() ?? '';

      if (selectedMediaKey == normalizedMediaKey) {
        total += entry.value;
      }
    }

    return total;
  }

  bool _hasKnownStockForResult(_QuickOrderSearchResultItem result) {
    return _availableQtyForResult(result) != null;
  }

  int _maxAllowedQtyForResult(_QuickOrderSearchResultItem result) {
    final constraints = <int>[];
    final rowKey = result.rowKey;
    final product = result.product;
    final stockMedia = _resolveRealStockMediaForResult(result);
    final selectedSize = _resolveAutoSelectedSizeOption(product);
    final hasMediaStock = stockMedia != null && stockMedia.hasExplicitStock;
    final productHasMediaLevelStock =
        product.mediaItems.any((media) => media.hasExplicitStock);

    if (hasMediaStock) {
      final mediaKey = stockMedia.key.trim();
      final alreadySelectedFromSameMedia = _selectedQtyForStockMedia(
        product.id,
        mediaKey,
        excludingRowKey: rowKey,
      );
      final submittedMediaQty = _submittedMediaQtyAdjustment(
        product.id,
        mediaKey,
      );

      constraints.add(
        math.max(
          stockMedia.availableQty - submittedMediaQty - alreadySelectedFromSameMedia,
          0,
        ),
      );
    } else if (!productHasMediaLevelStock && product.hasExplicitStock) {
      final submittedProductQty = _submittedProductQtyAdjustment(product.id);
      final remainingForProduct = math.max(
        product.availableQty -
            submittedProductQty -
            _selectedQtyForProduct(product.id, excludingRowKey: rowKey),
        0,
      );
      constraints.add(remainingForProduct);
    }

    if (selectedSize != null && selectedSize.hasExplicitStock) {
      final alreadySelectedFromSameSize = _selectedQtyForSizeOption(
        product.id,
        selectedSize.id,
        excludingRowKey: rowKey,
      );
      final submittedSizeQty = _submittedSizeQtyAdjustment(
        product.id,
        selectedSize.id,
      );
      constraints.add(
        math.max(
          selectedSize.availableQty - submittedSizeQty - alreadySelectedFromSameSize,
          0,
        ),
      );
    }

    if (constraints.isEmpty) {
      return 1 << 30;
    }

    return constraints.reduce(math.min);
  }

  int _remainingQtyForResult(_QuickOrderSearchResultItem result) {
    final remaining = _maxAllowedQtyForResult(result) - _qtyForResult(result);
    return remaining < 0 ? 0 : remaining;
  }

  int? _liveAvailableQtyForResult(_QuickOrderSearchResultItem result) {
    if (!_hasKnownStockForResult(result)) return null;
    return _remainingQtyForResult(result);
  }

  String? _liveAvailableLabelForResult(_QuickOrderSearchResultItem result) {
    final available = _liveAvailableQtyForResult(result);
    if (available == null) return null;

    return 'المتاح: $available';
  }

  void _showNoMoreStockMessage(_QuickOrderSearchResultItem result) {
    final product = result.product;
    final remaining = _remainingQtyForResult(result);
    _showRizqTopToast(context, 'الكمية المتاحة من ${product.title} هي $remaining فقط');
  }

  void _showMaxOrderPiecesMessage() {
    _showRizqTopToast(context, 'لا يمكن إنشاء طلب يحتوي على أكثر من 40 قطعة.');
  }

  List<_QuickOrderSearchResultItem> _dedupeSearchResultItems(
    Iterable<_QuickOrderSearchResultItem> items,
  ) {
    final seen = <String>{};
    final results = <_QuickOrderSearchResultItem>[];

    for (final item in items) {
      if (seen.add(item.rowKey)) {
        results.add(item);
      }
    }

    return results;
  }

  int _mediaSearchScore(QuickOrderProductMedia media, String rawQuery) {
    final q = _normalizeText(rawQuery);
    if (q.isEmpty) return 0;

    int score = 0;
    final qTokens = _tokenize(q);
    final codes =
        media.allCodes.map(_normalizeText).where((e) => e.isNotEmpty).toList();
    final aliases = media.searchAliases
        .map(_normalizeText)
        .where((e) => e.isNotEmpty)
        .toList();

    if (codes.any((item) => item == q)) score += 10000;
    if (codes.any((item) => item.startsWith(q))) score += 7000;
    if (codes.any((item) => item.contains(q) || q.contains(item))) {
      score += 5200;
    }

    if (aliases.any((item) => item == q)) score += 3400;
    if (aliases.any((item) => item.contains(q) || q.contains(item))) {
      score += 1800;
    }

    for (final token in qTokens) {
      if (token.isEmpty) continue;
      if (codes.any((item) => item == token)) {
        score += 1200;
      }
      if (aliases.any((item) => item.contains(token))) {
        score += 260;
      }
    }

    if (media.hasImage) {
      score += 25;
    } else if (media.mediaUrl.trim().isNotEmpty) {
      score += 10;
    }

    return score;
  }

  bool _mediaMatchesQuery(QuickOrderProductMedia media, String rawQuery) {
    return _mediaSearchScore(media, rawQuery) > 0;
  }

  List<QuickOrderProductMedia> _findMatchingMediaForProductQuery(
    QuickOrderProduct product,
    String rawQuery,
  ) {
    if (rawQuery.trim().isEmpty) return const <QuickOrderProductMedia>[];

    final matches = product.mediaItems
        .where((media) => _mediaMatchesQuery(media, rawQuery))
        .toList(growable: false);

    if (matches.isEmpty) return const <QuickOrderProductMedia>[];

    final sorted = matches.toList(growable: true)
      ..sort(
        (a, b) => _mediaSearchScore(b, rawQuery).compareTo(
          _mediaSearchScore(a, rawQuery),
        ),
      );

    return sorted;
  }

  List<_QuickOrderSearchResultItem> _productResultItems(
    QuickOrderProduct product, {
    required String rawQuery,
  }) {
    final mediaItems = product.mediaItems;
    if (mediaItems.isEmpty) {
      return [
        _QuickOrderSearchResultItem(
          product: product,
          media: null,
        ),
      ];
    }

    if (rawQuery.trim().isEmpty) {
      return mediaItems
          .map(
            (media) => _QuickOrderSearchResultItem(
              product: product,
              media: media,
            ),
          )
          .toList(growable: false);
    }

    final mediaMatches = _findMatchingMediaForProductQuery(product, rawQuery);
    if (mediaMatches.isNotEmpty) {
      return mediaMatches
          .map(
            (media) => _QuickOrderSearchResultItem(
              product: product,
              media: media,
            ),
          )
          .toList(growable: false);
    }

    return mediaItems
        .map(
          (media) => _QuickOrderSearchResultItem(
            product: product,
            media: media,
          ),
        )
        .toList(growable: false);
  }

  List<_QuickOrderSearchResultItem> get _allSelectableResults {
    final cached = _cachedAllSelectableResults;
    if (cached != null) return cached;

    final results = <_QuickOrderSearchResultItem>[];

    if (_favoriteResultDataByProduct.isNotEmpty) {
      results.addAll(_favoriteOnlyResultItems());
    }

    for (final product in widget.products) {
      results.addAll(
        _productResultItems(
          product,
          rawQuery: '',
        ),
      );
    }

    final deduped = _dedupeSearchResultItems(results);
    _cachedAllSelectableResults = deduped;
    _cachedSelectableByKey = {
      for (final item in deduped) item.rowKey: item,
    };

    return deduped;
  }

  Map<String, _QuickOrderSearchResultItem> get _selectableResultsByKey {
    final cached = _cachedSelectableByKey;
    if (cached != null) return cached;

    final allResults = _allSelectableResults;
    return _cachedSelectableByKey = {
      for (final item in allResults) item.rowKey: item,
    };
  }

  List<_QuickOrderSearchResultItem> get _filteredResults {
    final imageLockedResults = _imageLockedResults;
    if (imageLockedResults != null) {
      if (!_showFavoritesOnly) {
        return imageLockedResults;
      }

      return imageLockedResults
          .where(_passesFavoritesFilter)
          .toList(growable: false);
    }

    final rawQuery = _searchController.text.trim();
    final q = _normalizeText(rawQuery);

    if (_showFavoritesOnly && q.isEmpty) {
      return _favoriteOnlyResultItems();
    }

    if (q.isEmpty) {
      final initialResults = <_QuickOrderSearchResultItem>[];

      for (final product in widget.products) {
        final matchFilter =
            _selectedFilter == 'الكل' || product.category == _selectedFilter;
        if (!matchFilter) continue;

        if (_showFavoritesOnly) {
          initialResults.addAll(
            _productResultItems(
              product,
              rawQuery: '',
            ).where(_passesFavoritesFilter),
          );
          continue;
        }

        initialResults.addAll(
          _productResultItems(
            product,
            rawQuery: '',
          ),
        );
      }

      return _dedupeSearchResultItems(initialResults)
          .take(_kQuickOrderInitialVisibleResults)
          .toList(growable: false);
    }

    if (_isPreciseCodeSearchQuery(rawQuery)) {
      return _findExactCodeSearchResults(rawQuery)
          .where(_passesFavoritesFilter)
          .toList(growable: false);
    }

    final results = <_QuickOrderSearchResultItem>[];

    for (final product in widget.products) {
      final matchFilter =
          _selectedFilter == 'الكل' || product.category == _selectedFilter;
      if (!matchFilter) continue;

      final mediaMatches = _findMatchingMediaForProductQuery(product, rawQuery);
      final productMatches = _matchesProductQuery(product, q);

      if (!productMatches && mediaMatches.isEmpty) {
        continue;
      }

      if (mediaMatches.isNotEmpty) {
        results.addAll(
          mediaMatches
              .map(
                (media) => _QuickOrderSearchResultItem(
                  product: product,
                  media: media,
                ),
              )
              .where(_passesFavoritesFilter),
        );
        continue;
      }

      results.addAll(
        _productResultItems(
          product,
          rawQuery: rawQuery,
        ).where(_passesFavoritesFilter),
      );
    }

    final deduped = _dedupeSearchResultItems(results);
    deduped.sort((a, b) {
      final aBoost = _searchResultPriority(a);
      final bBoost = _searchResultPriority(b);
      return bBoost.compareTo(aBoost);
    });

    return deduped;
  }

  int _searchResultPriority(_QuickOrderSearchResultItem result) {
    final product = result.product;
    final matchedMedia = result.media;

    int score = 0;

    final q = _normalizeText(_searchController.text.trim());
    final title = _normalizeText(product.title);
    final codes =
        product.allCodes.map(_normalizeText).where((e) => e.isNotEmpty).toList();

    if (_lastMatchedProductId == product.id) {
      score += 10000;
    }

    if (_lastMatchedMediaKey != null &&
        matchedMedia != null &&
        matchedMedia.key == _lastMatchedMediaKey) {
      score += 5000;
    }

    if (matchedMedia != null) {
      score += _mediaSearchScore(matchedMedia, _searchController.text.trim());
    }

    if (q.isNotEmpty) {
      final mediaCodes = matchedMedia == null
          ? const <String>[]
          : matchedMedia.allCodes
              .map(_normalizeText)
              .where((e) => e.isNotEmpty)
              .toList();
      final mediaAliases = matchedMedia == null
          ? const <String>[]
          : matchedMedia.searchAliases
              .map(_normalizeText)
              .where((e) => e.isNotEmpty)
              .toList();

      if (mediaCodes.any((code) => code == q)) score += 12000;
      if (codes.any((code) => code == q)) score += 7000;
      if (title == q) score += 6000;
      if (mediaCodes.any((code) => code.startsWith(q))) score += 6500;
      if (codes.any((code) => code.startsWith(q))) score += 4500;
      if (title.startsWith(q)) score += 3500;
      if (title.contains(q)) score += 2500;
      if (mediaCodes.any((code) => code.contains(q))) score += 3200;
      if (codes.any((code) => code.contains(q))) score += 2400;
      if (mediaAliases.any((alias) => alias == q)) score += 2200;
      if (mediaAliases.any((alias) => alias.contains(q) || q.contains(alias))) {
        score += 1500;
      }
    }

    return score;
  }

  QuickOrderProductMedia? _resolveSearchResultMedia(
    QuickOrderProduct product, {
    required String rawQuery,
  }) {
    final explicitlySelectedMedia =
        _findMediaByKey(product, _selectedMediaKeys[product.id]);

    if (_lastMatchedProductId == product.id && _lastMatchedMediaKey != null) {
      final matched = _findMediaByKey(product, _lastMatchedMediaKey);
      if (matched != null) {
        return product.resolveOrderMedia(matched);
      }
    }

    if (rawQuery.trim().isNotEmpty) {
      final queryMedia = _findBestMediaForProductQuery(product, rawQuery);
      if (queryMedia != null) {
        return product.resolveOrderMedia(queryMedia);
      }
    }

    if (explicitlySelectedMedia != null) {
      return product.resolveOrderMedia(explicitlySelectedMedia);
    }

    return product.firstVisualMedia;
  }

  bool _matchesProductQuery(QuickOrderProduct product, String q) {
    final title = _normalizeText(product.title);
    final category = _normalizeText(product.category);
    final primaryCode = _normalizeText(product.code);
    final relatedCodes = product.allCodes.map(_normalizeText).join(' ');
    final aliases = product.searchAliases.map(_normalizeText).join(' ');
    final mediaCodes = product.mediaItems
        .expand((item) => item.allCodes)
        .map(_normalizeText)
        .join(' ');
    final mediaAliases = product.mediaItems
        .expand((item) => item.searchAliases)
        .map(_normalizeText)
        .join(' ');
    final haystack =
        '$title $category $primaryCode $relatedCodes $aliases $mediaCodes $mediaAliases';

    if (primaryCode == q || title == q) return true;
    if (haystack.contains(q)) return true;

    final matchedMedia = _findBestMediaForProductQuery(product, q);
    if (matchedMedia != null) return true;

    final qTokens = _tokenize(q);
    if (qTokens.isEmpty) return false;

    int matchedTokens = 0;
    for (final token in qTokens) {
      if (token.isEmpty) continue;
      if (haystack.contains(token)) {
        matchedTokens++;
      }
    }

    return matchedTokens == qTokens.length || matchedTokens >= 2;
  }

  List<String> _uniqueExactSearchTokens(Iterable<String> tokens) {
    final seen = <String>{};
    final uniqueTokens = <String>[];

    for (final token in tokens) {
      final normalized = _normalizeQuickOrderSharedCode(token);
      if (normalized.length < 2) continue;
      if (seen.add(normalized)) {
        uniqueTokens.add(normalized);
      }
    }

    return uniqueTokens;
  }

  List<String> _knownExactVisibleCodeTokens() {
    final codes = <String>{};

    for (final product in widget.products) {
      final productCode = _normalizeQuickOrderSharedCode(product.code);
      if (productCode.length >= 2) {
        codes.add(productCode);
      }

      for (final media in product.mediaItems) {
        final mediaCode = _normalizeQuickOrderSharedCode(media.code);
        if (mediaCode.length >= 2) {
          codes.add(mediaCode);
        }
      }
    }

    final sorted = codes.toList(growable: true)
      ..sort((a, b) {
        final lengthCompare = b.length.compareTo(a.length);
        if (lengthCompare != 0) return lengthCompare;
        return a.compareTo(b);
      });

    return sorted;
  }

  List<String> _splitPackedExactCodeQuery(String normalizedQuery) {
    if (normalizedQuery.length < 2) return const <String>[];

    final knownCodes = _knownExactVisibleCodeTokens();
    if (knownCodes.isEmpty) return const <String>[];

    final memo = <int, List<String>?>{};

    List<String>? solve(int index) {
      if (index == normalizedQuery.length) return <String>[];
      if (memo.containsKey(index)) return memo[index];

      for (final code in knownCodes) {
        if (!normalizedQuery.startsWith(code, index)) continue;

        final rest = solve(index + code.length);
        if (rest == null) continue;

        final result = <String>[code, ...rest];
        memo[index] = result;
        return result;
      }

      memo[index] = null;
      return null;
    }

    return solve(0) ?? const <String>[];
  }

  List<String> _exactSearchCodeTokens(String rawQuery) {
    final raw = rawQuery.trim().toLowerCase();
    if (raw.isEmpty) return const <String>[];

    final hasSpaces = RegExp(r'\s+').hasMatch(rawQuery);
    if (hasSpaces) {
      return _uniqueExactSearchTokens(raw.split(RegExp(r'\s+')));
    }

    final normalized = _normalizeQuickOrderSharedCode(rawQuery);
    if (normalized.length < 2) return const <String>[];

    final knownCodes = _knownExactVisibleCodeTokens();
    if (knownCodes.contains(normalized)) {
      return <String>[normalized];
    }

    final packedTokens = _splitPackedExactCodeQuery(normalized);
    if (packedTokens.isNotEmpty) {
      return _uniqueExactSearchTokens(packedTokens);
    }

    return <String>[normalized];
  }

  bool _visibleCodeMatchesExactSearchValue(
    String code,
    String normalizedQuery,
  ) {
    if (normalizedQuery.isEmpty) return false;

    final normalizedCode = _normalizeQuickOrderSharedCode(code);
    if (normalizedCode.isEmpty || normalizedCode.length < 2) {
      return false;
    }

    return normalizedCode == normalizedQuery;
  }

  bool _isPreciseCodeSearchQuery(String rawQuery) {
    final codeTokens = _exactSearchCodeTokens(rawQuery);
    if (codeTokens.isEmpty) return false;

    return codeTokens.every(
          (token) => RegExp(r'^[a-z0-9]+$').hasMatch(token),
        ) &&
        codeTokens.any((token) => RegExp(r'[0-9]').hasMatch(token));
  }

  List<_QuickOrderSearchResultItem> _findExactCodeSearchResults(
    String rawQuery, {
    bool ignoreFilter = false,
  }) {
    final codeTokens = _exactSearchCodeTokens(rawQuery);
    if (codeTokens.isEmpty) return const <_QuickOrderSearchResultItem>[];

    final results = <_QuickOrderSearchResultItem>[];

    for (final codeToken in codeTokens) {
      for (final product in widget.products) {
        final matchFilter = ignoreFilter ||
            _selectedFilter == 'الكل' || product.category == _selectedFilter;
        if (!matchFilter) continue;

        bool matchedMedia = false;
        for (final media in product.mediaItems) {
          if (_visibleCodeMatchesExactSearchValue(media.code, codeToken)) {
            results.add(
              _QuickOrderSearchResultItem(
                product: product,
                media: media,
              ),
            );
            matchedMedia = true;
          }
        }

        if (matchedMedia) continue;

        if (!_visibleCodeMatchesExactSearchValue(product.code, codeToken)) {
          continue;
        }

        results.add(
          _QuickOrderSearchResultItem(
            product: product,
            media: product.firstVisualMedia,
          ),
        );
      }
    }

    return _dedupeSearchResultItems(results);
  }

  _QuickOrderSearchResultItem? _findExactCodeSearchResult(
    String rawQuery, {
    bool ignoreFilter = false,
  }) {
    final results = _findExactCodeSearchResults(
      rawQuery,
      ignoreFilter: ignoreFilter,
    );
    return results.isEmpty ? null : results.first;
  }

  void _applyExactCodeSearchAutoQuantity(String rawQuery) {
    // البحث بالكود لازم يعرض النتيجة فقط، بدون إضافة تلقائية للسلة.
    // الإضافة تبقى من زر + وبعد فحص المتاح للكود/الصورة نفسها.
    return;
  }

  QuickOrderProductMedia? _findMediaByKey(
    QuickOrderProduct product,
    String? key,
  ) {
    final target = key?.trim() ?? '';
    if (target.isEmpty) return null;

    final normalizedTarget = _normalizeText(target);
    final targetVariants = _favoriteKeyVariants(target);

    bool matches(dynamic value) {
      final raw = value?.toString().trim() ?? '';
      if (raw.isEmpty) return false;

      if (raw == target) return true;

      final normalizedRaw = _normalizeText(raw);
      if (normalizedRaw.isNotEmpty && normalizedRaw == normalizedTarget) {
        return true;
      }

      final rawVariants = _favoriteKeyVariants(raw);
      if (rawVariants.any(targetVariants.contains)) {
        return true;
      }

      final rawShared = _normalizeQuickOrderSharedCode(raw);
      final targetShared = _normalizeQuickOrderSharedCode(target);
      return rawShared.isNotEmpty && rawShared == targetShared;
    }

    for (final item in product.mediaItems) {
      if (matches(item.key) ||
          matches(item.code) ||
          matches(item.mediaUrl) ||
          item.allCodes.any(matches)) {
        return item;
      }
    }

    return null;
  }

  QuickOrderProductMedia? _findBestMediaForProductQuery(
    QuickOrderProduct product,
    String rawQuery,
  ) {
    final matches = _findMatchingMediaForProductQuery(product, rawQuery);
    if (matches.isEmpty) return null;
    return matches.first;
  }

  QuickOrderProductMedia? _resolvePreferredMedia(
    QuickOrderProduct product, {
    QuickOrderProductMedia? preferredMedia,
    bool preferExplicitSelection = false,
  }) {
    if (preferredMedia != null) {
      return product.resolveOrderMedia(preferredMedia);
    }

    final explicitlySelectedMedia =
        _findMediaByKey(product, _selectedMediaKeys[product.id]);

    if (preferExplicitSelection && explicitlySelectedMedia != null) {
      return product.resolveOrderMedia(explicitlySelectedMedia);
    }

    if (_lastMatchedProductId == product.id && _lastMatchedMediaKey != null) {
      final matched = _findMediaByKey(product, _lastMatchedMediaKey);
      if (matched != null) {
        return product.resolveOrderMedia(matched);
      }
    }

    final queryMedia = _findBestMediaForProductQuery(
      product,
      _searchController.text.trim(),
    );
    if (queryMedia != null) {
      return product.resolveOrderMedia(queryMedia);
    }

    if (explicitlySelectedMedia != null) {
      return product.resolveOrderMedia(explicitlySelectedMedia);
    }

    return product.firstVisualMedia;
  }

  String _resolveProductThumbUrl(
    QuickOrderProduct product, {
    QuickOrderProductMedia? preferredMedia,
  }) {
    final media = _resolvePreferredMedia(
      product,
      preferredMedia: preferredMedia,
    );
    if (media != null && media.hasImage) {
      return media.mediaUrl;
    }

    if (product.imageUrl.trim().isNotEmpty) {
      return product.imageUrl;
    }

    if (media != null && media.mediaUrl.trim().isNotEmpty) {
      return media.mediaUrl;
    }

    return '';
  }

  String _resolveProductDisplayCode(
    QuickOrderProduct product, {
    QuickOrderProductMedia? preferredMedia,
  }) {
    final media = _resolvePreferredMedia(
      product,
      preferredMedia: preferredMedia,
    );
    final mediaCode = media?.code.trim() ?? '';
    if (mediaCode.isNotEmpty) {
      return mediaCode;
    }

    return product.code.trim();
  }

  String _resolveProductDisplayDetails(
    QuickOrderProduct product, {
    QuickOrderProductMedia? preferredMedia,
  }) {
    final media = _resolvePreferredMedia(
      product,
      preferredMedia: preferredMedia,
    );

    final parts = <String>[];
    final description = media?.description.trim() ?? '';
    final measurements = media?.measurements.trim() ?? '';

    if (description.isNotEmpty) {
      parts.add(description);
    }
    if (measurements.isNotEmpty) {
      parts.add(measurements);
    }

    return parts.join(' • ');
  }

  int _qtyForResult(_QuickOrderSearchResultItem result) {
    return _quantities[result.rowKey] ?? 0;
  }

  int _selectedItemsCount() {
    int count = 0;
    for (final entry in _quantities.entries) {
      count += entry.value;
    }
    return count;
  }

  List<_QuickOrderSearchResultItem> get _selectedResults {
    final selectableByKey = _selectableResultsByKey;
    final results = <_QuickOrderSearchResultItem>[];

    for (final entry in _quantities.entries) {
      if (entry.value <= 0) continue;
      final item = selectableByKey[entry.key];
      if (item != null) {
        results.add(item);
      }
    }

    return results;
  }

  double _selectedProductsBaseTotal() {
    double total = 0;

    for (final result in _selectedResults) {
      final qty = _qtyForResult(result);
      if (qty > 0) {
        total += result.product.price * qty;
      }
    }

    return total;
  }

  String _formatPrice(double value) {
    final text = value.toStringAsFixed(0);
    final chars = text.split('').reversed.toList();
    final buffer = StringBuffer();

    for (int i = 0; i < chars.length; i++) {
      if (i != 0 && i % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(chars[i]);
    }

    return buffer.toString().split('').reversed.join();
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().replaceAll(',', '').trim());
  }

  String _normalizeText(String value) {
    var text = value.trim().toLowerCase();

    const map = {
      'أ': 'ا',
      'إ': 'ا',
      'آ': 'ا',
      'ٱ': 'ا',
      'ى': 'ي',
      'ة': 'ه',
      'ؤ': 'و',
      'ئ': 'ي',
      '-': ' ',
      '_': ' ',
      '/': ' ',
      '\\': ' ',
      '.': ' ',
      ',': ' ',
      '،': ' ',
      '(': ' ',
      ')': ' ',
      '[': ' ',
      ']': ' ',
    };

    map.forEach((from, to) {
      text = text.replaceAll(from, to);
    });

    text = text.replaceAll(RegExp(r'\s+'), ' ');
    return text;
  }

  List<String> _tokenize(String value) {
    return _normalizeText(value)
        .split(' ')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  void _increaseQty(_QuickOrderSearchResultItem result) {
    final rowKey = result.rowKey;
    final product = result.product;
    final preferredMedia = _resolveRealStockMediaForResult(result) ??
        product.resolveOrderMedia(result.media);

    if (_selectedItemsCount() >= _kQuickOrderMaxTotalPieces) {
      _showMaxOrderPiecesMessage();
      return;
    }

    if (_hasKnownStockForResult(result)) {
      final currentQty = _qtyForResult(result);
      final maxAllowed = _maxAllowedQtyForResult(result);
      if (maxAllowed <= 0 || currentQty >= maxAllowed) {
        _showNoMoreStockMessage(result);
        return;
      }
    }

    setState(() {
      _quantities[rowKey] = (_quantities[rowKey] ?? 0) + 1;
      final mediaKey = preferredMedia?.key.trim() ?? '';
      if (mediaKey.isNotEmpty) {
        _selectedMediaKeys[product.id] = mediaKey;
      }
      _invalidateSelectableResultsCache();
    });
  }

  void _decreaseQty(_QuickOrderSearchResultItem result) {
    final rowKey = result.rowKey;
    final current = _quantities[rowKey] ?? 0;
    if (current <= 0) return;

    setState(() {
      final next = current - 1;
      if (next <= 0) {
        _quantities.remove(rowKey);
      } else {
        _quantities[rowKey] = next;
      }
      _invalidateSelectableResultsCache();
    });
  }

  QuickOrderProductSizeOption? _resolveAutoSelectedSizeOption(
    QuickOrderProduct product,
  ) {
    for (final size in product.sizes) {
      if (size.hasAvailableStock) return size;
    }
    for (final size in product.sizes) {
      if (size.isAvailable) return size;
    }
    return product.sizes.isNotEmpty ? product.sizes.first : null;
  }

  List<QuickOrderSelectedItem> _buildSelectedItems() {
    final items = <QuickOrderSelectedItem>[];

    for (final result in _selectedResults) {
      final qty = _qtyForResult(result);
      if (qty <= 0) continue;

      final product = result.product;
      final selectedMedia = _resolveRealStockMediaForResult(result) ??
          _resolvePreferredMedia(
            product,
            preferredMedia: result.media,
            preferExplicitSelection: true,
          );
      final autoSelectedSize = _resolveAutoSelectedSizeOption(product);

      items.add(
        QuickOrderSelectedItem(
          product: product,
          quantity: qty,
          selectedSizeId: autoSelectedSize?.id,
          selectedSizeLabel: autoSelectedSize?.displayText,
          selectedMediaKey: selectedMedia?.key,
          selectedMediaCode: (selectedMedia?.code.trim().isNotEmpty ?? false)
              ? selectedMedia!.code.trim()
              : null,
          unitCost: product.price,
        ),
      );
    }

    return items;
  }

  bool _isGrantedPermissionStatus(PermissionStatus status) {
    return status.isGranted || status.isLimited;
  }

  bool _isBlockedPermissionStatus(PermissionStatus status) {
    return status.isPermanentlyDenied || status.isRestricted;
  }

  Future<bool> _ensureGalleryPermission() async {
    if (Platform.isIOS) {
      final photosStatus = await Permission.photos.request();
      return _isGrantedPermissionStatus(photosStatus);
    }

    if (Platform.isAndroid) {
      final photosStatus = await Permission.photos.request();
      if (_isGrantedPermissionStatus(photosStatus)) {
        return true;
      }

      final storageStatus = await Permission.storage.request();
      if (_isGrantedPermissionStatus(storageStatus)) {
        return true;
      }

      return false;
    }

    return true;
  }

  Future<void> _showGalleryPermissionDeniedMessage() async {
    if (!mounted) return;

    final photosStatus = await Permission.photos.status;
    final storageStatus = Platform.isAndroid
        ? await Permission.storage.status
        : PermissionStatus.denied;

    final isBlocked = _isBlockedPermissionStatus(photosStatus) ||
        _isBlockedPermissionStatus(storageStatus);

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    _showRizqTopToast(
      context,
      isBlocked
              ? 'تم رفض صلاحية الصور والوسائط. فعّلها من الإعدادات حتى يفتح الاستوديو.'
              : 'لازم توافق على صلاحية الصور والوسائط حتى يفتح الاستوديو.',
      icon: Icons.photo_library_outlined,
      actionLabel: isBlocked ? 'الإعدادات' : null,
      onAction: isBlocked ? openAppSettings : null,
    );
  }

  Future<void> _pickAndAnalyzeImage() async {
    final isSupportedPlatform = Platform.isAndroid || Platform.isIOS;

    if (!isSupportedPlatform) {
      if (!mounted) return;
      _showRizqTopToast(context, 'إضافة الصورة من الاستوديو متاحة على الهاتف فقط حالياً');
      return;
    }

    final hasPermission = await _ensureGalleryPermission();
    if (!hasPermission) {
      await _showGalleryPermissionDeniedMessage();
      return;
    }

    try {
      final picker = ImagePicker();
      final XFile? pickedFile = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 72,
      );

      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      await _analyzePickedImage(
        fileName: pickedFile.name,
        filePath: pickedFile.path,
        bytes: bytes,
      );
    } catch (_) {
      if (!mounted) return;
      _showRizqTopToast(context, 'تعذر فتح الاستوديو. تأكد من منح صلاحية الصور والوسائط للتطبيق.');
    }
  }

  Future<void> _analyzePickedImage({
    required String fileName,
    required String? filePath,
    required Uint8List? bytes,
  }) async {
    if (bytes == null || bytes.isEmpty) {
      if (!mounted) return;
      _showRizqTopToast(context, 'تعذر قراءة الصورة');
      return;
    }

    setState(() {
      _isAnalyzingImage = true;
      _pickedImageName = fileName;
      _recognizedCode = null;
      _recognizedFingerprint = null;
      _imageSearchMessage = 'جاري تجهيز الصورة والبحث عن أقرب منتج...';
      _lastMatchedProductId = null;
      _lastMatchedMediaKey = null;
      _imageLockedResults = null;
    });

    try {
      final match = await _findBySupabaseImageSearch(
        bytes,
        fileName: fileName,
        filePath: filePath,
      );

      if (!mounted) return;

      if (match == null) {
        setState(() {
          _recognizedCode = null;
          _recognizedFingerprint = null;
          _imageSearchMessage = 'ما حصلنا تطابق قوي من البحث المعتمد بالصورة.';
          _lastMatchedProductId = null;
          _lastMatchedMediaKey = null;
          _imageLockedResults = const <_QuickOrderSearchResultItem>[];
        });
        return;
      }

      final rawFoundProduct = match.product;
      final rawFoundMedia = match.media;

      final preferredSearchValue =
          (rawFoundMedia?.code.trim().isNotEmpty ?? false)
              ? rawFoundMedia!.code
              : (rawFoundProduct.code.trim().isNotEmpty
                  ? rawFoundProduct.code
                  : rawFoundProduct.title);

      final exactSearchResult = _findExactCodeSearchResult(
        preferredSearchValue,
        ignoreFilter: true,
      );
      final foundProduct = exactSearchResult?.product ?? rawFoundProduct;
      final foundMedia = exactSearchResult?.media ?? rawFoundMedia;

      _searchController.text = preferredSearchValue;

      final matchedResult = _QuickOrderSearchResultItem(
        product: foundProduct,
        media: foundMedia,
      );
      final matchedRowKey = matchedResult.rowKey;
      final canReserveFromImage =
          !_hasKnownStockForResult(matchedResult) ||
              _remainingQtyForResult(matchedResult) > 0;

      setState(() {
        _selectedFilter = 'الكل';
        if (canReserveFromImage) {
          _quantities[matchedRowKey] = (_quantities[matchedRowKey] ?? 0) > 0
              ? _quantities[matchedRowKey]!
              : 1;
        }
        _recognizedCode = foundMedia?.code.trim().isNotEmpty == true
            ? foundMedia!.code.trim()
            : foundProduct.code.trim();
        _recognizedFingerprint = null;
        _imageSearchMessage = canReserveFromImage
            ? 'تمت إضافة المنتج: ${foundProduct.title}${(foundMedia?.code.trim().isNotEmpty ?? false) ? ' • الكود: ${foundMedia!.code}' : ''}'
            : 'تم العثور على المنتج لكن الكمية المتاحة منه انتهت حالياً';
        _lastMatchedProductId = foundProduct.id;
        _lastMatchedMediaKey = foundMedia?.key;
        _imageLockedResults = <_QuickOrderSearchResultItem>[
          matchedResult,
        ];
        if (foundMedia != null) {
          _selectedMediaKeys[foundProduct.id] = foundMedia.key;
        }
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _recognizedCode = null;
        _recognizedFingerprint = null;
        _imageSearchMessage = 'الاتصال تأخر أثناء البحث بالصورة، لكن ما تم إيقاف البحث من داخل التطبيق.';
        _lastMatchedProductId = null;
        _lastMatchedMediaKey = null;
        _imageLockedResults = const <_QuickOrderSearchResultItem>[];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _recognizedCode = null;
        _recognizedFingerprint = null;
        _imageSearchMessage = 'تعذر البحث بالصورة من السيرفر: $e';
        _lastMatchedProductId = null;
        _lastMatchedMediaKey = null;
        _imageLockedResults = const <_QuickOrderSearchResultItem>[];
      });
    } finally {
      if (mounted) {
        setState(() {
          _isAnalyzingImage = false;
        });
      }
    }
  }

  String _dialogCleanString(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  String _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = _dialogCleanString(value);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  int? _dialogToInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().replaceAll(',', '').trim());
  }

  bool? _dialogToBoolNullable(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().trim().toLowerCase();
    if (text == 'true' || text == '1' || text == 'yes') return true;
    if (text == 'false' || text == '0' || text == 'no') return false;
    return null;
  }

  String _resolveImageMimeType({
    required String fileName,
    String? filePath,
  }) {
    String source = fileName.trim();

    if (source.isEmpty && filePath != null && filePath.trim().isNotEmpty) {
      source = filePath.trim();
    }

    final lower = source.toLowerCase();

    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    if (lower.endsWith('.bmp')) {
      return 'image/bmp';
    }

    return 'image/png';
  }

  QuickOrderProductMedia? _findMediaByCode(
    QuickOrderProduct product,
    String? rawCode,
  ) {
    final code = _normalizeText(rawCode ?? '');
    if (code.isEmpty) return null;

    for (final media in product.mediaItems) {
      final mediaCodes = media.allCodes
          .map(_normalizeText)
          .where((e) => e.isNotEmpty)
          .toList();

      if (mediaCodes.any((item) => item == code)) {
        return media;
      }
    }

    for (final media in product.mediaItems) {
      final mediaCodes = media.allCodes
          .map(_normalizeText)
          .where((e) => e.isNotEmpty)
          .toList();

      if (mediaCodes.any((item) => item.contains(code) || code.contains(item))) {
        return media;
      }
    }

    return null;
  }

  double? _readNumericSearchValue(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final text = value.toString().replaceAll(',', '.').trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  double _normalizeScoreToUnit(double value) {
    if (value.isNaN || value.isInfinite) return 0;
    if (value > 1 && value <= 100) return (value / 100).clamp(0, 1);
    return value.clamp(0, 1);
  }

  double? _readRawSimilarityValue(Map<String, dynamic> row) {
    final similarityKeys = <String>[
      'similarity',
      'score',
      'match_score',
      'matchScore',
      'confidence',
      'confidence_score',
      'confidenceScore',
      'probability',
    ];

    for (final key in similarityKeys) {
      final value = _readNumericSearchValue(row[key]);
      if (value != null) return _normalizeScoreToUnit(value);
    }

    final nested = row['match'];
    if (nested is Map) {
      final nestedMap = Map<String, dynamic>.from(nested);
      for (final key in similarityKeys) {
        final value = _readNumericSearchValue(nestedMap[key]);
        if (value != null) return _normalizeScoreToUnit(value);
      }
    }

    return null;
  }

  double? _readRawDistanceValue(Map<String, dynamic> row) {
    final distanceKeys = <String>[
      'distance',
      'embedding_distance',
      'embeddingDistance',
      'cosine_distance',
      'cosineDistance',
      'match_distance',
      'matchDistance',
    ];

    for (final key in distanceKeys) {
      final value = _readNumericSearchValue(row[key]);
      if (value != null) return value;
    }

    final nested = row['match'];
    if (nested is Map) {
      final nestedMap = Map<String, dynamic>.from(nested);
      for (final key in distanceKeys) {
        final value = _readNumericSearchValue(nestedMap[key]);
        if (value != null) return value;
      }
    }

    return null;
  }

  double _readSimilarityValue(Map<String, dynamic> row) {
    final directSimilarity = _readRawSimilarityValue(row);
    if (directSimilarity != null) return directSimilarity;

    final distance = _readRawDistanceValue(row);
    if (distance != null) {
      return (1 - distance).clamp(0, 1);
    }

    return 0;
  }

  String _normalizeImageSearchId(dynamic value) {
    return (value ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  Map<String, dynamic>? _asSearchMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  dynamic _deepSearchValue(
    Map<String, dynamic> row,
    List<String> keys, {
    int depth = 0,
  }) {
    for (final key in keys) {
      if (row.containsKey(key) && row[key] != null) return row[key];
    }

    if (depth >= 2) return null;

    for (final value in row.values) {
      if (value is Map) {
        final found = _deepSearchValue(
          Map<String, dynamic>.from(value),
          keys,
          depth: depth + 1,
        );
        if (found != null) return found;
      }
    }

    return null;
  }

  String _imageSearchProductIdFromRow(Map<String, dynamic> row) {
    final nestedProduct = _asSearchMap(row['product']) ??
        _asSearchMap(row['matched_product']) ??
        _asSearchMap(row['matchedProduct']);

    return _firstNonEmpty([
      _deepSearchValue(row, const [
        'product_id',
        'productId',
        'matched_product_id',
        'matchedProductId',
        'product_uuid',
        'productUuid',
      ]),
      if (nestedProduct != null)
        _deepSearchValue(nestedProduct, const [
          'id',
          'product_id',
          'productId',
        ]),
    ]);
  }

  String _imageSearchMediaKeyFromRow(Map<String, dynamic> row) {
    final nestedMedia = _asSearchMap(row['media']) ??
        _asSearchMap(row['matched_media']) ??
        _asSearchMap(row['matchedMedia']) ??
        _asSearchMap(row['image']);

    return _firstNonEmpty([
      _deepSearchValue(row, const [
        'media_key',
        'mediaKey',
        'media_id',
        'mediaId',
        'image_key',
        'imageKey',
        'storage_path',
        'storagePath',
        'media_url',
        'mediaUrl',
        'image_url',
        'imageUrl',
        'url',
      ]),
      if (nestedMedia != null)
        _deepSearchValue(nestedMedia, const [
          'id',
          'key',
          'media_key',
          'mediaKey',
          'media_id',
          'mediaId',
          'storage_path',
          'storagePath',
          'media_url',
          'mediaUrl',
          'image_url',
          'imageUrl',
          'url',
        ]),
    ]);
  }

  String _imageSearchCodeFromRow(Map<String, dynamic> row) {
    final nestedProduct = _asSearchMap(row['product']) ??
        _asSearchMap(row['matched_product']) ??
        _asSearchMap(row['matchedProduct']);
    final nestedMedia = _asSearchMap(row['media']) ??
        _asSearchMap(row['matched_media']) ??
        _asSearchMap(row['matchedMedia']) ??
        _asSearchMap(row['image']);

    return _firstNonEmpty([
      _deepSearchValue(row, const [
        'media_code',
        'mediaCode',
        'product_code',
        'productCode',
        'code',
        'sku',
      ]),
      if (nestedMedia != null)
        _deepSearchValue(nestedMedia, const [
          'media_code',
          'mediaCode',
          'product_code',
          'productCode',
          'code',
          'sku',
        ]),
      if (nestedProduct != null)
        _deepSearchValue(nestedProduct, const [
          'product_code',
          'productCode',
          'code',
          'sku',
        ]),
    ]);
  }

  _QuickOrderProductMatch? _resolveSupabaseMatchedProduct(
    Map<String, dynamic> row,
  ) {
    final matchedProductId = _imageSearchProductIdFromRow(row);
    final normalizedMatchedProductId = _normalizeImageSearchId(matchedProductId);
    final matchedMediaKey = _imageSearchMediaKeyFromRow(row);
    final matchedCode = _imageSearchCodeFromRow(row);
    final normalizedMatchedCode = _normalizeText(matchedCode);
    final sharedMatchedCode = _normalizeQuickOrderSharedCode(matchedCode);

    _QuickOrderProductMatch buildMatch(QuickOrderProduct product) {
      final matchedMedia = product.resolveOrderMedia(
        _findMediaByKey(product, matchedMediaKey) ??
            _findMediaByCode(product, matchedCode) ??
            product.firstVisualMedia,
      );

      return _QuickOrderProductMatch(
        product: product,
        media: matchedMedia,
      );
    }

    if (normalizedMatchedProductId.isNotEmpty) {
      for (final product in widget.products) {
        final productId = _normalizeImageSearchId(product.id);
        if (productId.isNotEmpty && productId == normalizedMatchedProductId) {
          return buildMatch(product);
        }
      }
    }

    if (matchedMediaKey.trim().isNotEmpty) {
      for (final product in widget.products) {
        final media = _findMediaByKey(product, matchedMediaKey);
        if (media != null) {
          return _QuickOrderProductMatch(
            product: product,
            media: product.resolveOrderMedia(media),
          );
        }
      }
    }

    if (normalizedMatchedCode.isNotEmpty || sharedMatchedCode.isNotEmpty) {
      for (final product in widget.products) {
        final productCodes = <String>{
          product.code,
          ...product.relatedCodes,
          ...product.mediaItems.expand((media) => media.allCodes),
        };

        final hasCodeMatch = productCodes.any((code) {
          final normalizedCode = _normalizeText(code);
          final sharedCode = _normalizeQuickOrderSharedCode(code);

          return (normalizedMatchedCode.isNotEmpty &&
                  normalizedCode == normalizedMatchedCode) ||
              (sharedMatchedCode.isNotEmpty && sharedCode == sharedMatchedCode);
        });

        if (hasCodeMatch) {
          return buildMatch(product);
        }
      }
    }

    return null;
  }

  Future<_QuickOrderProductMatch?> _resolveSupabaseMatchedProductFromTable(
    Map<String, dynamic> row,
  ) async {
    final matchedProductId = _imageSearchProductIdFromRow(row);
    if (matchedProductId.trim().isEmpty) return null;

    try {
      final Object? response = await _sb
          .from(widget.productsTable)
          .select()
          .eq('id', matchedProductId.trim())
          .maybeSingle();

      if (response == null) return null;

      final productRow = Map<String, dynamic>.from(
        response as Map<dynamic, dynamic>,
      );
      final product = widget.productMapper(productRow);
      final matchedMediaKey = _imageSearchMediaKeyFromRow(row);
      final matchedCode = _imageSearchCodeFromRow(row);
      final matchedMedia = product.resolveOrderMedia(
        _findMediaByKey(product, matchedMediaKey) ??
            _findMediaByCode(product, matchedCode) ??
            product.firstVisualMedia,
      );

      return _QuickOrderProductMatch(
        product: product,
        media: matchedMedia,
      );
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> _extractImageSearchMatches(
    Map<String, dynamic> data,
  ) {
    dynamic rawMatches = data['matches'] ??
        data['results'] ??
        data['items'] ??
        data['rows'] ??
        data['data'];

    if (rawMatches is Map) {
      final nested = Map<String, dynamic>.from(rawMatches);
      rawMatches = nested['matches'] ??
          nested['results'] ??
          nested['items'] ??
          nested['rows'] ??
          nested['data'];
    }

    if (rawMatches is! List) return const <Map<String, dynamic>>[];

    return rawMatches
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  img.Image _resizeImageForSearch(
    img.Image source, {
    int maxSide = 720,
  }) {
    if (source.width <= 0 || source.height <= 0) return source;
    if (source.width <= maxSide && source.height <= maxSide) return source;

    if (source.width >= source.height) {
      return img.copyResize(
        source,
        width: maxSide,
        interpolation: img.Interpolation.average,
      );
    }

    return img.copyResize(
      source,
      height: maxSide,
      interpolation: img.Interpolation.average,
    );
  }

  img.Image _safeCropImage(
    img.Image source, {
    required double left,
    required double top,
    required double width,
    required double height,
  }) {
    final imageWidth = source.width;
    final imageHeight = source.height;

    if (imageWidth <= 1 || imageHeight <= 1) return source;

    final cropWidth =
        math.max(1, math.min(imageWidth, (imageWidth * width).round()));
    final cropHeight =
        math.max(1, math.min(imageHeight, (imageHeight * height).round()));
    final maxX = math.max(0, imageWidth - cropWidth);
    final maxY = math.max(0, imageHeight - cropHeight);
    final cropX = math.max(0, math.min(maxX, (imageWidth * left).round()));
    final cropY = math.max(0, math.min(maxY, (imageHeight * top).round()));

    return img.copyCrop(
      source,
      x: cropX,
      y: cropY,
      width: cropWidth,
      height: cropHeight,
    );
  }

  Map<String, String>? _encodeImageSearchVariant(
    String label,
    img.Image source,
  ) {
    try {
      final resized = _resizeImageForSearch(source);
      final encoded = img.encodeJpg(resized, quality: 78);
      if (encoded.isEmpty) return null;

      return <String, String>{
        'label': label,
        'base64': base64Encode(Uint8List.fromList(encoded)),
        'mime_type': 'image/jpeg',
      };
    } catch (_) {
      return null;
    }
  }

  List<Map<String, String>> _buildImageSearchVariants(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null || decoded.width <= 1 || decoded.height <= 1) {
        return const <Map<String, String>>[];
      }

      final normalized = img.bakeOrientation(decoded);
      final variants = <Map<String, String>>[];
      final seen = <String>{};

      void addVariant(String label, img.Image image) {
        final variant = _encodeImageSearchVariant(label, image);
        if (variant == null) return;

        final encoded = variant['base64'] ?? '';
        final signatureLength = math.min(80, encoded.length);
        final key =
            '${encoded.length}::${signatureLength > 0 ? encoded.substring(0, signatureLength) : ''}';
        if (!seen.add(key)) return;

        variants.add(variant);
      }

      addVariant(
        'smart_full_resized',
        normalized,
      );

      final squareSide = math.min(normalized.width, normalized.height);
      if (squareSide > 1) {
        final squareX =
            math.max(0, ((normalized.width - squareSide) / 2).round());
        final squareY =
            math.max(0, ((normalized.height - squareSide) / 2).round());
        addVariant(
          'smart_center_square',
          img.copyCrop(
            normalized,
            x: squareX,
            y: squareY,
            width: squareSide,
            height: squareSide,
          ),
        );
      }

      addVariant(
        'smart_no_edges',
        _safeCropImage(
          normalized,
          left: 0.04,
          top: 0.08,
          width: 0.92,
          height: 0.84,
        ),
      );

      addVariant(
        'smart_center_product',
        _safeCropImage(
          normalized,
          left: 0.12,
          top: 0.12,
          width: 0.76,
          height: 0.76,
        ),
      );

      addVariant(
        'smart_upper_center',
        _safeCropImage(
          normalized,
          left: 0.10,
          top: 0.04,
          width: 0.80,
          height: 0.62,
        ),
      );

      addVariant(
        'smart_lower_center',
        _safeCropImage(
          normalized,
          left: 0.10,
          top: 0.34,
          width: 0.80,
          height: 0.62,
        ),
      );

      return variants.take(6).toList(growable: false);
    } catch (_) {
      return const <Map<String, String>>[];
    }
  }

  Future<_QuickOrderProductMatch?> _findBySupabaseImageSearch(
    Uint8List bytes, {
    required String fileName,
    String? filePath,
  }) async {
    final imageBase64 = base64Encode(bytes);
    final imageMimeType = _resolveImageMimeType(
      fileName: fileName,
      filePath: filePath,
    );
    final imageVariants = _buildImageSearchVariants(bytes);

    final requestBody = <String, dynamic>{
      'image_base64': imageBase64,
      'image_mime_type': imageMimeType,
      'limit': _kQuickOrderImageSearchLimit,
      'min_similarity': 0.0,
    };

    if (imageVariants.isNotEmpty) {
      requestBody['image_variants'] = imageVariants;
    }

    final response = await _sb.functions.invoke(
      _kQuickOrderImageSearchFunction,
      body: requestBody,
    );

    final rawData = response.data;
    if (rawData is! Map) {
      throw Exception('استجابة البحث بالصورة غير صالحة');
    }

    final data = Map<String, dynamic>.from(rawData);
    final isOk = data['ok'] != false;
    if (!isOk) {
      final errorMessage = _dialogCleanString(data['error']);
      throw Exception(
        errorMessage.isNotEmpty
            ? errorMessage
            : 'فشل البحث بالصورة داخل السيرفر',
      );
    }

    final matches = _extractImageSearchMatches(data)
      ..sort((a, b) => _readSimilarityValue(b).compareTo(_readSimilarityValue(a)));

    if (matches.isEmpty) {
      return null;
    }

    for (final row in matches) {
      // إذا السيرفر رجّع كود واضح مثل A8، نرجعه من نفس مسار البحث بالكود
      // حتى الكمية والاختيار يطلعن نفس شريط البحث تماماً.
      final matchedCode = _imageSearchCodeFromRow(row);
      if (matchedCode.trim().isNotEmpty) {
        final exactResult = _findExactCodeSearchResult(
          matchedCode,
          ignoreFilter: true,
        );
        if (exactResult != null) {
          return _QuickOrderProductMatch(
            product: exactResult.product,
            media: exactResult.media,
          );
        }
      }

      final resolved = _resolveSupabaseMatchedProduct(row) ??
          await _resolveSupabaseMatchedProductFromTable(row);
      if (resolved != null) {
        final resolvedCode = _firstNonEmpty([
          resolved.media?.code,
          ...?resolved.media?.relatedCodes,
          resolved.product.code,
        ]);
        if (resolvedCode.trim().isNotEmpty) {
          final exactResult = _findExactCodeSearchResult(
            resolvedCode,
            ignoreFilter: true,
          );
          if (exactResult != null) {
            return _QuickOrderProductMatch(
              product: exactResult.product,
              media: exactResult.media,
            );
          }
        }

        return resolved;
      }
    }

    return null;
  }

  void _clearImageResult() {
    _searchController.clear();
    setState(() {
      _pickedImageName = null;
      _recognizedCode = null;
      _recognizedFingerprint = null;
      _imageSearchMessage = null;
      _lastMatchedProductId = null;
      _lastMatchedMediaKey = null;
      _imageLockedResults = null;
    });
  }

  String _normalizeArabicDigits(String value) {
    const arabicToEnglishDigits = <String, String>{
      '٠': '0',
      '١': '1',
      '٢': '2',
      '٣': '3',
      '٤': '4',
      '٥': '5',
      '٦': '6',
      '٧': '7',
      '٨': '8',
      '٩': '9',
    };

    var text = value.trim();
    arabicToEnglishDigits.forEach((from, to) {
      text = text.replaceAll(from, to);
    });
    return text;
  }

  String _normalizeSubmittedPhone(String value) {
    var digits = _normalizeArabicDigits(value).replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';

    if (digits.startsWith('00964')) {
      digits = digits.substring(5);
    } else if (digits.startsWith('964')) {
      digits = digits.substring(3);
    }

    if (digits.length == 10 && digits.startsWith('7')) {
      digits = '0$digits';
    }

    return digits;
  }

  String? _normalizeOptionalSubmittedPhone(String value) {
    final normalized = _normalizeSubmittedPhone(value);
    return normalized.isEmpty ? null : normalized;
  }

  String _normalizeSubmittedGovernorate(String value) {
    final trimmed = value.trim();
    final normalizedKey = _normalizeText(trimmed);

    const canonicalByNormalized = <String, String>{
      'بغداد': 'بغداد',
      'البصره': 'البصرة',
      'نينوي': 'نينوى',
      'اربيل': 'أربيل',
      'النجف': 'النجف',
      'كربلاء': 'كربلاء',
      'الانبار': 'الأنبار',
      'بابل': 'بابل',
      'ديالي': 'ديالى',
      'دهوك': 'دهوك',
      'القادسيه': 'القادسية',
      'ذي قار': 'ذي قار',
      'السليمانيه': 'السليمانية',
      'صلاح الدين': 'صلاح الدين',
      'كركوك': 'كركوك',
      'واسط': 'واسط',
      'ميسان': 'ميسان',
      'المثني': 'المثنى',
    };

    return canonicalByNormalized[normalizedKey] ?? trimmed;
  }

  String _normalizeSubmittedCity(String value) {
    final cleaned = _normalizeArabicDigits(value).trim();
    if (cleaned.isEmpty) return '';

    final digitsOnly = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isNotEmpty && digitsOnly.length == cleaned.length) {
      return digitsOnly;
    }

    return cleaned.replaceAll(RegExp(r'\s+'), ' ');
  }

  String? _normalizeSubmittedProcessingNumber(
    String value, {
    required String fallbackPhone,
  }) {
    final cleaned = _normalizeArabicDigits(value).trim();
    if (cleaned.isNotEmpty) {
      final digitsOnly = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
      return digitsOnly.isNotEmpty ? digitsOnly : cleaned;
    }

    return fallbackPhone.isEmpty ? null : fallbackPhone;
  }

  void _resetAfterSuccessfulSubmit() {
    _searchController.clear();
    _customerNameController.clear();
    _phoneController.clear();
    _alternatePhoneController.clear();
    _cityController.clear();
    _landmarkController.clear();
    _processingNumberController.clear();
    _notesController.clear();
    _finalPriceController.clear();
    _partialWalletPaymentController.clear();

    _isProcessingNumberEditable = false;
    _processingNumberWasChanged = false;
    _setProcessingNumberText(_defaultProcessingNumber());

    setState(() {
      _quantities.clear();
      _selectedMediaKeys
        ..clear()
        ..addEntries(
          widget.products.map(
            (product) => MapEntry<String, String?>(product.id, null),
          ),
        );
      _selectedFilter = 'الكل';
      _selectedGovernorate = null;
      _selectedGovernorateCode = null;
      _selectedDistrictId = null;
      _selectedDistrictName = null;
      _availableDistrictOptions = const <_QuickOrderDistrictOption>[];
      _pickedImageName = null;
      _recognizedCode = null;
      _recognizedFingerprint = null;
      _imageSearchMessage = null;
      _lastMatchedProductId = null;
      _lastMatchedMediaKey = null;
      _imageLockedResults = null;
      _paymentMethod = QuickOrderPaymentMethod.cashOnDelivery;
      _walletPaymentAmount = 0;
      _invalidateSelectableResultsCache();
    });
  }


  void _showTopOrderSuccessMessage(String message) {
    if (!mounted) return;
    _showRizqTopToast(
      context,
      message,
      icon: Icons.check_rounded,
      duration: const Duration(milliseconds: 1900),
    );
  }

  Future<void> _submit() async {
    if (_isSubmittingOrder) return;

    final selectedPiecesCount = _selectedItemsCount();

    if (selectedPiecesCount <= 0) {
      _showRizqTopToast(context, 'اختر منتج واحد على الأقل');
      return;
    }

    if (selectedPiecesCount > _kQuickOrderMaxTotalPieces) {
      _showMaxOrderPiecesMessage();
      return;
    }

    for (final result in _selectedResults) {
      if (_hasKnownStockForResult(result) &&
          _qtyForResult(result) > _maxAllowedQtyForResult(result)) {
        _showNoMoreStockMessage(result);
        return;
      }
    }

    if (!_formKey.currentState!.validate()) return;
    if (widget.storePages.isNotEmpty && (_selectedStorePageId == null || _selectedStorePageId!.trim().isEmpty)) {
      _showRizqTopToast(context, 'اختر البيج');
      return;
    }
    if (_selectedGovernorate == null || _selectedGovernorate!.trim().isEmpty) {
      _showRizqTopToast(context, 'اختر المحافظة');
      return;
    }

    final finalTotal =
        double.tryParse(_finalPriceController.text.replaceAll(',', '').trim()) ??
            0;

    if (finalTotal <= _effectiveDeliveryFee) {
      _showRizqTopToast(context, 'أدخل الإجمالي شامل التوصيل بشكل صحيح');
      return;
    }

    final subtotalWithoutDelivery = finalTotal - _effectiveDeliveryFee;

    if (!_validatePaymentSelection(finalTotal)) return;

    final walletPaymentAmount = _resolvedWalletPaymentAmount(finalTotal);
    final cashOnDeliveryAmount = _resolvedCashOnDeliveryAmount(finalTotal);
    final composedNotes = _composeOrderNotesWithPayment(
      finalTotal: finalTotal,
      walletAmount: walletPaymentAmount,
      cashAmount: cashOnDeliveryAmount,
    );

    final QuickOrderStorePage? selectedStorePage = widget.storePages
        .cast<QuickOrderStorePage?>()
        .firstWhere((e) => e?.id == _selectedStorePageId, orElse: () => null);

    final normalizedPhone = _normalizeSubmittedPhone(_phoneController.text);
    if (normalizedPhone.isEmpty) {
      _showRizqTopToast(context, 'أدخل رقم هاتف صحيح');
      return;
    }

    final normalizedGovernorate =
        _normalizeSubmittedGovernorate(_selectedGovernorate!);
    final normalizedCity = _normalizeSubmittedCity(
      _selectedDistrictId ?? _cityController.text,
    );
    if (normalizedCity.isEmpty) {
      _showRizqTopToast(context, 'اختر المنطقة بشكل صحيح');
      return;
    }

    final request = QuickOrderRequest(
      items: _buildSelectedItems(),
      customerName: _customerNameController.text.trim(),
      phone: normalizedPhone,
      alternatePhone: _normalizeOptionalSubmittedPhone(
        _alternatePhoneController.text,
      ),
      sourcePageId: selectedStorePage?.id,
      sourcePageName: selectedStorePage?.name ?? '',
      governorate: normalizedGovernorate,
      city: normalizedCity,
      landmark: _landmarkController.text.trim().isEmpty
          ? null
          : _landmarkController.text.trim(),
      processingNumber: _normalizeSubmittedProcessingNumber(
        _processingNumberController.text,
        fallbackPhone: normalizedPhone,
      ),
      notes: composedNotes.isEmpty ? null : composedNotes,
      finalPrice: subtotalWithoutDelivery,
      deliveryFee: _effectiveDeliveryFee,
      deliveryProfitPerOrder: _effectiveDeliveryProfitPerOrder,
      finalTotal: finalTotal,
      paymentMethod: _paymentMethod,
      paymentMethodLabel: _paymentMethodLabel(_paymentMethod),
      walletPaymentAmount: walletPaymentAmount,
      cashOnDeliveryAmount: cashOnDeliveryAmount,
      walletAvailableBalance: _walletAvailableBalance,
    );

    setState(() => _isSubmittingOrder = true);

    try {
      await Future<void>.sync(() => widget.onSubmitted?.call(request));
      widget.onAfterSubmitted?.call();

      if (!mounted) return;

      _applySuccessfulSubmitStockAdjustments();
      _resetAfterSuccessfulSubmit();
      _showTopOrderSuccessMessage('تم إرسال الطلب، تگدر تكمل طلب جديد');
    } catch (e) {
      if (!mounted) return;
      _showRizqTopToast(context, 'تعذر إرسال الطلب: $e');
    } finally {
      if (mounted) {
        setState(() => _isSubmittingOrder = false);
      }
    }
  }

  Widget _buildCompactProductCard(
    _QuickOrderSearchResultItem result, {
    bool showMatchedBadge = false,
  }) {
    final product = result.product;
    final displayMedia = _resolvePreferredMedia(
      product,
      preferredMedia: result.media,
      preferExplicitSelection: true,
    );
    final qty = _qtyForResult(result);
    final displayImageUrl = _resolveProductThumbUrl(
      product,
      preferredMedia: displayMedia,
    );
    final displayCode = _resolveProductDisplayCode(
      product,
      preferredMedia: displayMedia,
    );
    final liveAvailableLabel =
        _liveAvailableLabelForResult(result) ?? 'المتاح: غير محدد';

    return Container(
      key: ValueKey(result.rowKey),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: showMatchedBadge ? AppTheme.primary : AppTheme.border,
          width: showMatchedBadge ? 1.2 : 1,
        ),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        children: [
          _QuickOrderProductThumb(
            imageUrl: displayImageUrl,
            title: product.title,
            size: 58,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        product.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: _fontFamily,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                          fontSize: 12.5,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (product.isPrivate) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C3AED).withOpacity(0.10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'خاص',
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF7C3AED),
                          ),
                        ),
                      ),
                    ],
                    if (showMatchedBadge) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'مطابق',
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  displayCode.isEmpty ? 'بدون كود' : displayCode,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: displayCode.isEmpty
                        ? AppTheme.textSecondary
                        : AppTheme.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  liveAvailableLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF059669),
                    fontSize: 10.8,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatPrice(product.price)} د.ع',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.primary,
                    fontSize: 11.8,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
              decoration: BoxDecoration(
                color: AppTheme.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _QtyButton(
                    icon: Icons.remove_rounded,
                    onTap: () => _decreaseQty(result),
                    size: 28,
                    iconSize: 15,
                  ),
                  SizedBox(
                    width: 24,
                    child: Text(
                      '$qty',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: _fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  _QtyButton(
                    icon: Icons.add_rounded,
                    onTap: () => _increaseQty(result),
                    size: 28,
                    iconSize: 15,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _keyboardIsCurrentlyVisible() {
    try {
      for (final view in WidgetsBinding.instance.platformDispatcher.views) {
        if (view.viewInsets.bottom > 0) return true;
      }
    } catch (_) {}
    return false;
  }

  void _scheduleVisibleImagePrecache(
    List<_QuickOrderSearchResultItem> filteredResults,
    List<_QuickOrderSearchResultItem> selectedResults,
  ) {
    if (!mounted || _keyboardIsCurrentlyVisible()) return;

    final urls = <String>{};

    void addResult(_QuickOrderSearchResultItem result) {
      if (urls.length >= _kQuickOrderDialogPrecacheImages) return;

      final product = result.product;
      final displayMedia = _resolvePreferredMedia(
        product,
        preferredMedia: result.media,
        preferExplicitSelection: true,
      );
      final rawUrl = _resolveProductThumbUrl(
        product,
        preferredMedia: displayMedia,
      ).trim();

      if (rawUrl.isEmpty || _quickOrderLooksLikeVideoUrl(rawUrl)) return;

      urls.add(
        _quickOrderOptimizedImageUrl(
          rawUrl,
          width: _kQuickOrderThumbTransformSize,
          height: _kQuickOrderThumbTransformSize,
          quality: 62,
        ),
      );
    }

    for (final result in filteredResults) {
      addResult(result);
      if (urls.length >= _kQuickOrderDialogPrecacheImages) break;
    }

    if (urls.length < _kQuickOrderDialogPrecacheImages) {
      for (final result in selectedResults) {
        addResult(result);
        if (urls.length >= _kQuickOrderDialogPrecacheImages) break;
      }
    }

    if (urls.isEmpty) return;

    final fingerprint = urls.join('|');
    if (_lastPrecacheImageFingerprint == fingerprint) return;
    _lastPrecacheImageFingerprint = fingerprint;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      for (final url in urls) {
        _quickOrderCacheImageInBackground(url, keepBytesInMemory: true);
        unawaited(
          precacheImage(NetworkImage(url), context).catchError((_) {}),
        );
      }
    });
  }

  InputDecoration _dropdownDecoration({
    required String label,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: label,
      hintStyle: const TextStyle(
        fontFamily: _fontFamily,
        color: AppTheme.textSecondary,
        fontWeight: FontWeight.w500,
        fontSize: 12,
      ),
      prefixIcon: Icon(icon, color: AppTheme.primary, size: 18),
      prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      isDense: true,
      filled: true,
      fillColor: AppTheme.surfaceSoft,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: AppTheme.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: AppTheme.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: AppTheme.primary, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Colors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Colors.red, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedResults = _selectedResults;
    final List<_QuickOrderSearchResultItem> filteredResults = _filteredResults;

    if (!_keyboardIsCurrentlyVisible()) {
      _scheduleVisibleImagePrecache(filteredResults, selectedResults);
    }

    final baseTotal = _selectedProductsBaseTotal();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppTheme.surfaceSoft,
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          leading: IconButton(
            tooltip: 'رجوع',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.arrow_forward_rounded,
              color: AppTheme.textPrimary,
              size: 23,
            ),
          ),
          titleSpacing: 0,
          title: const Text(
            'طلب سريع',
            style: TextStyle(
              fontFamily: _fontFamily,
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            decoration: const BoxDecoration(
              color: Colors.white,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Expanded(
                    child: Scrollbar(
                      thumbVisibility: false,
                      child: ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.zero,
                        children: [
                          ...[
                            Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceSoft,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final isTight = constraints.maxWidth < 355;

                                    final searchField = TextField(
                                      controller: _searchController,
                                      style: const TextStyle(
                                        fontFamily: _fontFamily,
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                      onChanged: _handleSearchChanged,
                                      decoration: InputDecoration(
                                        hintText: 'ابحث عن منتج أو كود',
                                        hintStyle: const TextStyle(
                                          fontFamily: _fontFamily,
                                          color: AppTheme.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        prefixIcon: const Icon(
                                          Icons.search_rounded,
                                          size: 18,
                                          color: AppTheme.primary,
                                        ),
                                        prefixIconConstraints: const BoxConstraints(
                                          minWidth: 38,
                                          minHeight: 38,
                                        ),
                                        suffixIcon: _searchController.text.trim().isEmpty
                                            ? null
                                            : IconButton(
                                                onPressed: _clearSearchText,
                                                icon: const Icon(
                                                  Icons.close_rounded,
                                                  size: 18,
                                                ),
                                              ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 13,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          borderSide: const BorderSide(
                                            color: AppTheme.border,
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          borderSide: const BorderSide(
                                            color: AppTheme.border,
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          borderSide: const BorderSide(
                                            color: AppTheme.primary,
                                            width: 1.4,
                                          ),
                                        ),
                                      ),
                                    );

                                    final filterField = DropdownButtonFormField<String>(
                                      value: _selectedFilter,
                                      isExpanded: true,
                                      style: const TextStyle(
                                        fontFamily: _fontFamily,
                                        color: AppTheme.textPrimary,
                                        fontSize: 12.8,
                                      ),
                                      items: _filterItems
                                          .map(
                                            (item) => DropdownMenuItem(
                                              value: item,
                                              child: Text(
                                                item,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontFamily: _fontFamily,
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (value) {
                                        if (value == null) return;
                                        setState(() => _selectedFilter = value);
                                      },
                                      decoration: InputDecoration(
                                        hintText: 'فلترة الأقسام',
                                        hintStyle: const TextStyle(
                                          fontFamily: _fontFamily,
                                          color: AppTheme.textSecondary,
                                          fontSize: 12,
                                        ),
                                        prefixIcon: const Icon(
                                          Icons.tune_rounded,
                                          color: AppTheme.primary,
                                          size: 18,
                                        ),
                                        prefixIconConstraints: const BoxConstraints(
                                          minWidth: 38,
                                          minHeight: 38,
                                        ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 14,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          borderSide: const BorderSide(
                                            color: AppTheme.border,
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          borderSide: const BorderSide(
                                            color: AppTheme.border,
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          borderSide: const BorderSide(
                                            color: AppTheme.primary,
                                            width: 1.4,
                                          ),
                                        ),
                                      ),
                                    );

                                    final uploadButton = SizedBox(
                                      height: 46,
                                      child: ElevatedButton.icon(
                                        onPressed: _isAnalyzingImage
                                            ? null
                                            : _pickAndAnalyzeImage,
                                        style: ElevatedButton.styleFrom(
                                          elevation: 0,
                                          backgroundColor: AppTheme.primary,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                        ),
                                        icon: _isAnalyzingImage
                                            ? const SizedBox(
                                                width: 16,
                                                height: 16,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2.1,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Icon(
                                                Icons.search_rounded,
                                              ),
                                        label: const Text(
                                          'اضف صورة',
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.2,
                                          ),
                                        ),
                                      ),
                                    );

                                    final addCodeButton = SizedBox(
                                      height: 46,
                                      child: OutlinedButton.icon(
                                        onPressed: _openCodePickerPage,
                                        style: OutlinedButton.styleFrom(
                                          elevation: 0,
                                          foregroundColor: AppTheme.primary,
                                          backgroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          side: const BorderSide(
                                            color: AppTheme.border,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.qr_code_2_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'اضف كود',
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.1,
                                          ),
                                        ),
                                      ),
                                    );

                                    final favoriteFilterButton = Tooltip(
                                      message: _showFavoritesOnly
                                          ? 'عرض كل المنتجات'
                                          : 'عرض المفضلة فقط',
                                      child: SizedBox(
                                        width: 46,
                                        height: 46,
                                        child: Material(
                                          color: _showFavoritesOnly
                                              ? AppTheme.primary.withOpacity(0.10)
                                              : Colors.white,
                                          borderRadius: BorderRadius.circular(16),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(16),
                                            onTap: () {
                                              _handleFavoriteFilterTap();
                                            },
                                            child: Ink(
                                              decoration: BoxDecoration(
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: _showFavoritesOnly
                                                      ? AppTheme.primary
                                                      : AppTheme.border,
                                                  width: _showFavoritesOnly ? 1.4 : 1,
                                                ),
                                              ),
                                              child: Icon(
                                                _showFavoritesOnly
                                                    ? Icons.favorite_rounded
                                                    : Icons.favorite_border_rounded,
                                                color: _showFavoritesOnly
                                                    ? AppTheme.primary
                                                    : AppTheme.textSecondary,
                                                size: 19,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );

                                    if (isTight) {
                                      return Column(
                                        children: [
                                          searchField,
                                          const SizedBox(height: 10),
                                          Row(
                                            children: [
                                              Expanded(child: uploadButton),
                                              const SizedBox(width: 10),
                                              favoriteFilterButton,
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Row(
                                            children: [
                                              Expanded(child: filterField),
                                              const SizedBox(width: 10),
                                              addCodeButton,
                                            ],
                                          ),
                                        ],
                                      );
                                    }

                                    return Column(
                                      children: [
                                        searchField,
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            Expanded(flex: 2, child: filterField),
                                            const SizedBox(width: 10),
                                            addCodeButton,
                                            const SizedBox(width: 10),
                                            favoriteFilterButton,
                                            const SizedBox(width: 10),
                                            uploadButton,
                                          ],
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                if (_pickedImageName != null || _imageSearchMessage != null) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary.withOpacity(0.05),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: AppTheme.primary.withOpacity(0.18),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 30,
                                              height: 30,
                                              decoration: BoxDecoration(
                                                color: AppTheme.primary.withOpacity(0.09),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: const Icon(
                                                Icons.auto_awesome_rounded,
                                                color: AppTheme.primary,
                                                size: 16,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            const Expanded(
                                              child: Text(
                                                'نتيجة تحليل الصورة',
                                                style: TextStyle(
                                                  fontFamily: _fontFamily,
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 12.4,
                                                  color: AppTheme.textPrimary,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              onPressed: _clearImageResult,
                                              icon: const Icon(Icons.close_rounded),
                                            ),
                                          ],
                                        ),
                                        if (_pickedImageName != null) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'الصورة: $_pickedImageName',
                                            style: const TextStyle(
                                              fontFamily: _fontFamily,
                                              fontSize: 11.6,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                        ],
                                        if (_recognizedCode != null &&
                                            _recognizedCode!.trim().isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'الكود المقروء: $_recognizedCode',
                                            style: const TextStyle(
                                              fontFamily: _fontFamily,
                                              fontSize: 11.6,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.primary,
                                            ),
                                          ),
                                        ],
                                        if (_recognizedFingerprint != null &&
                                            _recognizedFingerprint!.trim().isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'البصمة: ${_recognizedFingerprint!}',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: _fontFamily,
                                              fontSize: 10.8,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                        if (_imageSearchMessage != null) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            _imageSearchMessage!,
                                            style: const TextStyle(
                                              fontFamily: _fontFamily,
                                              fontSize: 11.6,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'اختيار المنتجات',
                                  style: TextStyle(
                                    fontFamily: _fontFamily,
                                    fontSize: 13.4,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.surfaceSoft,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: AppTheme.border),
                                ),
                                child: Text(
                                  '${filteredResults.length} نتيجة',
                                  style: const TextStyle(
                                    fontFamily: _fontFamily,
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (filteredResults.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceSoft,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Text(
                                _showFavoritesOnly
                                    ? 'ماكو منتجات مفضلة مطابقة حالياً.'
                                    : 'ماكو نتائج مطابقة حالياً.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: _fontFamily,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            )
                          else
                            ...filteredResults.map((result) {
                              final product = result.product;
                              final displayMedia = _resolvePreferredMedia(
                                product,
                                preferredMedia: result.media,
                              );
                              final isMatchedResult =
                                  _lastMatchedProductId == product.id &&
                                  (_lastMatchedMediaKey == null ||
                                      displayMedia?.key == _lastMatchedMediaKey);

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _buildCompactProductCard(
                                  result,
                                  showMatchedBadge: isMatchedResult,
                                ),
                              );
                            }),
                          if (selectedResults.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'المنتجات المختارة',
                                    style: TextStyle(
                                      fontFamily: _fontFamily,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primary.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: AppTheme.border),
                                  ),
                                  child: Text(
                                    '${selectedResults.length} منتج',
                                    style: const TextStyle(
                                      fontFamily: _fontFamily,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ...selectedResults.map((result) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _buildCompactProductCard(result),
                                )),
                          ],
                          const SizedBox(height: 16),
                        ],
                        ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withOpacity(0.06),
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: AppTheme.primary.withOpacity(0.12),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 31,
                                  height: 31,
                                  decoration: BoxDecoration(
                                    color: AppTheme.primary.withOpacity(0.10),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(
                                    Icons.receipt_long_outlined,
                                    color: AppTheme.primary,
                                    size: 17,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'تفاصيل الطلب',
                                        style: TextStyle(
                                          fontFamily: _fontFamily,
                                          fontSize: 14.2,
                                          fontWeight: FontWeight.w900,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'المنتجات المختارة: ${selectedResults.length} • القطع: ${_selectedItemsCount()}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: _fontFamily,
                                          fontSize: 11.8,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _customerNameController,
                            label: 'اسم الزبون',
                            icon: Icons.person_outline,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'يرجى إدخال اسم الزبون';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _phoneController,
                            label: 'رقم الهاتف',
                            icon: Icons.phone_outlined,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(11),
                            ],
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) return 'يرجى إدخال رقم الهاتف';
                              if (text.length != 11) {
                                return 'رقم الهاتف يجب أن يكون 11 رقم';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _alternatePhoneController,
                            label: 'رقم هاتف احتياطي',
                            icon: Icons.phone_enabled_outlined,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(11),
                            ],
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) return null;
                              if (text.length != 11) {
                                return 'رقم الهاتف الاحتياطي يجب أن يكون 11 رقم';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            value: _selectedStorePageId,
                            isExpanded: true,
                            style: const TextStyle(
                              fontFamily: _fontFamily,
                              color: AppTheme.textPrimary,
                              fontSize: 14,
                            ),
                            items: widget.storePages
                                .map(
                                  (item) => DropdownMenuItem(
                                    value: item.id,
                                    child: Text(
                                      item.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontFamily: _fontFamily),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: widget.storePages.isEmpty
                                ? null
                                : (value) {
                                    setState(() => _selectedStorePageId = value);
                                  },
                            decoration: _dropdownDecoration(
                              label: 'البيج',
                              icon: Icons.campaign_outlined,
                            ).copyWith(
                              hintText: widget.storePages.isEmpty
                                  ? 'لا توجد بيجات متاحة'
                                  : 'اختر البيج',
                            ),
                          ),
                          const SizedBox(height: 10),
                          _SearchableDropdownField(
                            value: _governorateNames.contains(_selectedGovernorate)
                                ? _selectedGovernorate
                                : null,
                            title: 'اختيار المحافظة',
                            emptyMessage: 'لا توجد محافظات مطابقة للبحث',
                            items: _governorateNames
                                .map(
                                  (item) => _SearchableDropdownItem(
                                    value: item,
                                    label: item,
                                    searchText: item,
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              _handleGovernorateChanged(value);
                            },
                            decoration: _dropdownDecoration(
                              label: 'المحافظة',
                              icon: Icons.map_outlined,
                            ).copyWith(
                              hintText: _isLoadingDeliveryReference
                                  ? 'جاري تحميل المحافظات...'
                                  : 'اختر المحافظة',
                            ),
                          ),
                          if (_isLoadingDeliveryReference)
                            const Padding(
                              padding: EdgeInsets.only(top: 8, bottom: 2),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  'جاري تحميل المحافظات والمناطق...',
                                  style: TextStyle(
                                    fontFamily: _fontFamily,
                                    color: AppTheme.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 10),
                          if (_isLoadingDistricts)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 8),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  'جاري تحميل المناطق...',
                                  style: TextStyle(
                                    fontFamily: _fontFamily,
                                    color: AppTheme.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          if (_availableDistrictOptions.isNotEmpty)
                            _SearchableDropdownField(
                              value: _districtDropdownValues.contains(_selectedDistrictId)
                                  ? _selectedDistrictId
                                  : null,
                              title: 'اختيار المنطقة',
                              emptyMessage: 'لا توجد مناطق مطابقة للبحث',
                              enabled: _selectedGovernorate != null &&
                                  _selectedGovernorate!.trim().isNotEmpty,
                              items: _availableDistrictOptions
                                  .map(
                                    (item) => _SearchableDropdownItem(
                                      value: item.id,
                                      label: item.displayLabel,
                                      searchText: '${item.name} ${item.id} ${item.stateCode}',
                                    ),
                                  )
                                  .toList(),
                              onChanged: _selectedGovernorate == null ||
                                      _selectedGovernorate!.trim().isEmpty
                                  ? null
                                  : (value) {
                                      _handleDistrictChanged(value);
                                    },
                              decoration: _dropdownDecoration(
                                label: 'المنطقة',
                                icon: Icons.location_city_outlined,
                              ).copyWith(
                                hintText: _selectedGovernorate == null ||
                                        _selectedGovernorate!.trim().isEmpty
                                    ? 'اختر المحافظة أولاً'
                                    : _isLoadingDistricts
                                        ? 'جاري تحميل المناطق...'
                                        : 'اختر المنطقة',
                              ),
                              validator: (value) {
                                if (_availableDistrictOptions.isEmpty || _isLoadingDistricts) return null;
                                if (value == null || value.trim().isEmpty) {
                                  return 'يرجى اختيار المنطقة';
                                }
                                return null;
                              },
                            )
                          else
                            _StyledField(
                              controller: _cityController,
                              label: 'المنطقة / كود المنطقة',
                              icon: Icons.location_city_outlined,
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'يرجى إدخال المنطقة أو كودها';
                                }
                                return null;
                              },
                            ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _landmarkController,
                            label: 'نقطة دالة',
                            icon: Icons.place_outlined,
                          ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _processingNumberController,
                            label: 'رقم المعالجة',
                            icon: Icons.confirmation_number_outlined,
                            keyboardType: TextInputType.phone,
                            readOnly: !_isProcessingNumberEditable,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(11),
                            ],
                            onChanged: (_) {
                              if (_isProcessingNumberEditable) {
                                _processingNumberWasChanged = true;
                              }
                            },
                            suffixIcon: TextButton(
                              onPressed: _toggleProcessingNumberEdit,
                              style: TextButton.styleFrom(
                                foregroundColor: AppTheme.primary,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(54, 36),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                _isProcessingNumberEditable ? 'اعتماد' : 'تغيير',
                                style: const TextStyle(
                                  fontFamily: _fontFamily,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _notesController,
                            label: 'ملاحظات',
                            icon: Icons.notes_rounded,
                            minLines: 3,
                            maxLines: 3,
                          ),
                          const SizedBox(height: 10),
                          _StyledField(
                            controller: _finalPriceController,
                            label: 'الإجمالي شامل التوصيل',
                            icon: Icons.payments_outlined,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              const _ThousandsSeparatorInputFormatter(),
                            ],
                            validator: (value) {
                              final parsed = double.tryParse(
                                (value ?? '').replaceAll(',', '').trim(),
                              );
                              if (parsed == null || parsed <= _effectiveDeliveryFee) {
                                return 'أدخل الإجمالي شامل التوصيل بشكل صحيح';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          _buildPaymentMethodSelector(
                            _finalTotalWithDelivery(baseTotal),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppTheme.primary.withOpacity(0.12),
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x0A000000),
                                  blurRadius: 14,
                                  offset: Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: AppTheme.primary.withOpacity(0.08),
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      child: const Icon(
                                        Icons.receipt_long_rounded,
                                        color: AppTheme.primary,
                                        size: 17,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text(
                                        'مراجعة التسعير',
                                        style: TextStyle(
                                          fontFamily: _fontFamily,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w900,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF059669).withOpacity(0.10),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        'شامل التوصيل',
                                        style: TextStyle(
                                          fontFamily: _fontFamily,
                                          fontSize: 10.8,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'إجمالي القطع: ${_selectedItemsCount()}',
                                        style: const TextStyle(
                                          fontFamily: _fontFamily,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      'تكلفة المنتجات المسجلة: ${_formatPrice(baseTotal)} د.ع',
                                      style: const TextStyle(
                                        fontFamily: _fontFamily,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'قيمة الطلب بعد استبعاد التوصيل: ${_formatPrice(_effectiveSubtotalWithoutDelivery(baseTotal))} د.ع',
                                  style: const TextStyle(
                                    fontFamily: _fontFamily,
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'التوصيل المشمول ضمن الإجمالي: ${_formatPrice(_effectiveDeliveryFee)} د.ع',
                                  style: const TextStyle(
                                    fontFamily: _fontFamily,
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF7C3AED),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'صافي الربح المتوقع: ${_formatPrice(_merchantProfitPreview(baseTotal))} د.ع',
                                  style: const TextStyle(
                                    fontFamily: _fontFamily,
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF059669),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'الإجمالي المطلوب من الزبون: ${_formatPrice(_finalTotalWithDelivery(baseTotal))} د.ع',
                                  style: const TextStyle(
                                    fontFamily: _fontFamily,
                                    fontSize: 12.4,
                                    fontWeight: FontWeight.w900,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton.icon(
                              onPressed: _isSubmittingOrder ? null : () => _submit(),
                              icon: _isSubmittingOrder
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check_circle_outline_rounded),
                              label: Text(
                                _isSubmittingOrder
                                    ? 'جارٍ تأكيد الطلب'
                                    : 'تأكيد الطلب',
                                style: const TextStyle(
                                  fontFamily: _fontFamily,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                elevation: 0,
                                backgroundColor: AppTheme.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                            ),
                          ),
                        ],
                        ],
                      ),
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

class _QtyButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  const _QtyButton({
    required this.icon,
    required this.onTap,
    this.size = 34,
    this.iconSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        child: Icon(icon, color: AppTheme.primary, size: iconSize),
      ),
    );
  }
}


class _SearchableDropdownItem {
  final String value;
  final String label;
  final String searchText;

  const _SearchableDropdownItem({
    required this.value,
    required this.label,
    this.searchText = '',
  });
}

class _SearchableDropdownField extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String? value;
  final String title;
  final String emptyMessage;
  final List<_SearchableDropdownItem> items;
  final ValueChanged<String>? onChanged;
  final InputDecoration decoration;
  final String? Function(String?)? validator;
  final bool enabled;

  const _SearchableDropdownField({
    required this.value,
    required this.title,
    required this.emptyMessage,
    required this.items,
    required this.onChanged,
    required this.decoration,
    this.validator,
    this.enabled = true,
  });

  _SearchableDropdownItem? _selectedItem(String? selectedValue) {
    final target = (selectedValue ?? '').trim();
    if (target.isEmpty) return null;

    for (final item in items) {
      if (item.value == target) return item;
    }
    return null;
  }

  Future<void> _openPicker(
    BuildContext context,
    FormFieldState<String> fieldState,
  ) async {
    if (!enabled || onChanged == null || items.isEmpty) return;

    FocusScope.of(context).unfocus();

    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return _SearchableDropdownSheet(
          title: title,
          emptyMessage: emptyMessage,
          items: items,
          selectedValue: fieldState.value ?? value,
        );
      },
    );

    if (selected == null) return;
    fieldState.didChange(selected);
    onChanged?.call(selected);
  }

  @override
  Widget build(BuildContext context) {
    return FormField<String>(
      key: ValueKey<String>(
        '$title::${value ?? ''}::${items.length}::${enabled ? '1' : '0'}',
      ),
      initialValue: value,
      validator: validator,
      builder: (fieldState) {
        final selected = _selectedItem(fieldState.value ?? value);
        final selectedLabel = selected?.label.trim() ?? '';
        final hint = decoration.hintText?.trim() ?? 'اختر';
        final canOpen = enabled && onChanged != null && items.isNotEmpty;

        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: canOpen ? () => _openPicker(context, fieldState) : null,
          child: InputDecorator(
            // نرسم النص داخل child حتى ما يتكرر hint/label فوق بعض قبل الاختيار.
            isEmpty: false,
            decoration: decoration.copyWith(
              enabled: canOpen,
              errorText: fieldState.errorText,
              suffixIcon: Icon(
                Icons.search_rounded,
                color: canOpen ? AppTheme.primary : AppTheme.textSecondary,
                size: 18,
              ),
              suffixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            ),
            child: Text(
              selectedLabel.isEmpty ? hint : selectedLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: _fontFamily,
                color: selectedLabel.isEmpty
                    ? AppTheme.textSecondary
                    : AppTheme.textPrimary,
                fontSize: 12.8,
                fontWeight: selectedLabel.isEmpty ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SearchableDropdownSheet extends StatefulWidget {
  final String title;
  final String emptyMessage;
  final List<_SearchableDropdownItem> items;
  final String? selectedValue;

  const _SearchableDropdownSheet({
    required this.title,
    required this.emptyMessage,
    required this.items,
    required this.selectedValue,
  });

  @override
  State<_SearchableDropdownSheet> createState() => _SearchableDropdownSheetState();
}

class _SearchableDropdownSheetState extends State<_SearchableDropdownSheet> {
  static const String _fontFamily = 'Tajawal';

  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _normalizeSearchText(String value) {
    var text = value.trim().toLowerCase();
    const replacements = <String, String>{
      'أ': 'ا',
      'إ': 'ا',
      'آ': 'ا',
      'ٱ': 'ا',
      'ى': 'ي',
      'ة': 'ه',
      'ؤ': 'و',
      'ئ': 'ي',
      '-': ' ',
      '_': ' ',
      '/': ' ',
      '\\': ' ',
      '.': ' ',
      ',': ' ',
      '،': ' ',
      '(': ' ',
      ')': ' ',
      '[': ' ',
      ']': ' ',
    };

    replacements.forEach((from, to) {
      text = text.replaceAll(from, to);
    });

    return text.replaceAll(RegExp(r'\s+'), ' ');
  }

  List<_SearchableDropdownItem> get _filteredItems {
    final query = _normalizeSearchText(_controller.text);
    if (query.isEmpty) return widget.items;

    final tokens = query.split(' ').where((e) => e.trim().isNotEmpty).toList();

    return widget.items.where((item) {
      final haystack = _normalizeSearchText(
        '${item.label} ${item.value} ${item.searchText}',
      );

      if (haystack.contains(query)) return true;
      return tokens.every(haystack.contains);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final filteredItems = _filteredItems;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.70;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          fontFamily: _fontFamily,
                          color: AppTheme.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                      color: AppTheme.textSecondary,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.8,
                  ),
                  decoration: InputDecoration(
                    hintText: 'اكتب للبحث...',
                    hintStyle: const TextStyle(
                      fontFamily: _fontFamily,
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppTheme.primary,
                      size: 18,
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                    suffixIcon: _controller.text.trim().isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _controller.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                    filled: true,
                    fillColor: AppTheme.surfaceSoft,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppTheme.primary,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: filteredItems.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            widget.emptyMessage,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: _fontFamily,
                              color: AppTheme.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                        itemCount: filteredItems.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 2),
                        itemBuilder: (context, index) {
                          final item = filteredItems[index];
                          final selected = item.value == widget.selectedValue;

                          return Material(
                            color: selected
                                ? AppTheme.primary.withOpacity(0.09)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: ListTile(
                              dense: true,
                              visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              onTap: () => Navigator.of(context).pop(item.value),
                              title: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: _fontFamily,
                                  color: AppTheme.textPrimary,
                                  fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                                  fontSize: 12.8,
                                ),
                              ),
                              trailing: selected
                                  ? const Icon(
                                      Icons.check_circle_rounded,
                                      color: AppTheme.primary,
                                    )
                                  : const Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      size: 15,
                                      color: AppTheme.textSecondary,
                                    ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThousandsSeparatorInputFormatter extends TextInputFormatter {
  const _ThousandsSeparatorInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    final normalizedDigits = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final formatted = _formatDigits(normalizedDigits);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  static String _formatDigits(String digits) {
    final chars = digits.split('').reversed.toList();
    final buffer = StringBuffer();

    for (int i = 0; i < chars.length; i++) {
      if (i != 0 && i % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(chars[i]);
    }

    return buffer.toString().split('').reversed.join();
  }
}

class _StyledField extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? inputFormatters;
  final bool readOnly;
  final Widget? suffixIcon;
  final int minLines;
  final int maxLines;

  const _StyledField({
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
    this.validator,
    this.onChanged,
    this.inputFormatters,
    this.readOnly = false,
    this.suffixIcon,
    this.minLines = 1,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      validator: validator,
      onChanged: onChanged,
      inputFormatters: inputFormatters,
      readOnly: readOnly,
      minLines: minLines,
      maxLines: maxLines,
      style: const TextStyle(
        fontFamily: _fontFamily,
        color: AppTheme.textPrimary,
        fontSize: 12.8,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: AppTheme.textSecondary,
          fontSize: 12,
        ),
        errorStyle: const TextStyle(fontFamily: _fontFamily, fontSize: 10.5),
        prefixIcon: Icon(icon, color: AppTheme.primary, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        suffixIcon: suffixIcon,
        suffixIconConstraints: suffixIcon == null
            ? null
            : const BoxConstraints(minWidth: 62, minHeight: 40),
        isDense: true,
        filled: true,
        fillColor: AppTheme.surfaceSoft,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: AppTheme.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.red),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.red, width: 1.4),
        ),
      ),
    );
  }
}


class _QuickOrderCodePickerPage extends StatefulWidget {
  final List<_QuickOrderCodePickerEntry> entries;

  const _QuickOrderCodePickerPage({
    required this.entries,
  });

  @override
  State<_QuickOrderCodePickerPage> createState() => _QuickOrderCodePickerPageState();
}

class _QuickOrderCodePickerPageState extends State<_QuickOrderCodePickerPage> {
  static const String _fontFamily = 'Tajawal';

  final TextEditingController _searchController = TextEditingController();
  late final Map<String, _QuickOrderCodePickerEntry> _entriesByRowKey;
  final Map<String, int> _selectedCounts = <String, int>{};

  @override
  void initState() {
    super.initState();
    _entriesByRowKey = {
      for (final entry in widget.entries) entry.rowKey: entry,
    };
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _normalizeSearch(String value) {
    return _normalizeQuickOrderSharedCode(value)
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
  }

  List<_QuickOrderCodePickerEntry> get _filteredEntries {
    final query = _normalizeSearch(_searchController.text);
    if (query.isEmpty) return widget.entries;

    return widget.entries
        .where(
          (entry) => _normalizeSearch(entry.code).contains(query),
        )
        .toList(growable: false);
  }

  int get _totalSelectedCount {
    int total = 0;
    for (final value in _selectedCounts.values) {
      total += value;
    }
    return total;
  }

  List<_QuickOrderCodePickerEntry> get _selectedEntries {
    final selected = <_QuickOrderCodePickerEntry>[];
    for (final rowKey in _selectedCounts.keys) {
      final entry = _entriesByRowKey[rowKey];
      if (entry != null) selected.add(entry);
    }
    selected.sort((a, b) => _compareQuickOrderCodeText(a.code, b.code));
    return selected;
  }

  void _addCode(_QuickOrderCodePickerEntry entry) {
    final current = _selectedCounts[entry.rowKey] ?? 0;

    if (entry.hasLimitedStock && current >= entry.maxAdditional) {
      _showRizqTopToast(context, 'الكمية المتاحة من الكود ${entry.code} خلصت');
      return;
    }

    setState(() {
      _selectedCounts[entry.rowKey] = current + 1;
    });
  }

  void _decreaseCode(_QuickOrderCodePickerEntry entry) {
    final current = _selectedCounts[entry.rowKey] ?? 0;
    if (current <= 0) return;

    setState(() {
      final next = current - 1;
      if (next <= 0) {
        _selectedCounts.remove(entry.rowKey);
      } else {
        _selectedCounts[entry.rowKey] = next;
      }
    });
  }

  void _removeCode(_QuickOrderCodePickerEntry entry) {
    if (!_selectedCounts.containsKey(entry.rowKey)) return;
    setState(() {
      _selectedCounts.remove(entry.rowKey);
    });
  }

  void _confirmSelection() {
    if (_selectedCounts.isEmpty) {
      _showRizqTopToast(context, 'اختار كود واحد على الأقل');
      return;
    }

    Navigator.of(context).pop(Map<String, int>.from(_selectedCounts));
  }

  Widget _buildCodeTile(_QuickOrderCodePickerEntry entry) {
    final selectedCount = _selectedCounts[entry.rowKey] ?? 0;
    final isSelected = selectedCount > 0;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _addCode(entry),
        child: Ink(
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.primary.withOpacity(0.10)
                : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? AppTheme.primary : AppTheme.border,
              width: isSelected ? 1.3 : 1,
            ),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                entry.code,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: _fontFamily,
                  color: isSelected ? AppTheme.primary : AppTheme.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 13.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedCodeRow(_QuickOrderCodePickerEntry entry) {
    final count = _selectedCounts[entry.rowKey] ?? 0;
    if (count <= 0) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              entry.code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: _fontFamily,
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: 13.2,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '× $count',
              style: const TextStyle(
                fontFamily: _fontFamily,
                color: AppTheme.primary,
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _CodeSummaryIconButton(
            icon: Icons.remove_rounded,
            onTap: () => _decreaseCode(entry),
          ),
          const SizedBox(width: 6),
          _CodeSummaryIconButton(
            icon: Icons.close_rounded,
            onTap: () => _removeCode(entry),
            isDanger: true,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredEntries = _filteredEntries;
    final selectedEntries = _selectedEntries;
    final totalSelected = _totalSelectedCount;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppTheme.surfaceSoft,
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: AppTheme.surfaceSoft,
          foregroundColor: AppTheme.textPrimary,
          centerTitle: true,
          title: const Text(
            'اضف كود',
            style: TextStyle(
              fontFamily: _fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن كود',
                    hintStyle: const TextStyle(
                      fontFamily: _fontFamily,
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w500,
                      fontSize: 12,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppTheme.primary,
                      size: 19,
                    ),
                    suffixIcon: _searchController.text.trim().isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 13,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: AppTheme.primary,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: filteredEntries.isEmpty
                    ? const Center(
                        child: Text(
                          'ماكو أكواد مطابقة',
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : GridView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.75,
                        ),
                        itemCount: filteredEntries.length,
                        itemBuilder: (context, index) {
                          return _buildCodeTile(filteredEntries[index]);
                        },
                      ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(color: AppTheme.border),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'ملخص الأكواد المختارة',
                            style: TextStyle(
                              fontFamily: _fontFamily,
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w900,
                              fontSize: 13.4,
                            ),
                          ),
                        ),
                        Text(
                          '$totalSelected قطعة',
                          style: const TextStyle(
                            fontFamily: _fontFamily,
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w900,
                            fontSize: 12.4,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (selectedEntries.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: const Text(
                          'اضغط على أي كود حتى ينضاف هنا',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.2,
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: SingleChildScrollView(
                          child: Column(
                            children: selectedEntries
                                .map(_buildSelectedCodeRow)
                                .toList(growable: false),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: _confirmSelection,
                        style: ElevatedButton.styleFrom(
                          elevation: 0,
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: const Icon(Icons.check_circle_rounded, size: 19),
                        label: Text(
                          totalSelected <= 0
                              ? 'تأكيد'
                              : 'تأكيد ($totalSelected)',
                          style: const TextStyle(
                            fontFamily: _fontFamily,
                            fontWeight: FontWeight.w900,
                            fontSize: 13.2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodeSummaryIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isDanger;

  const _CodeSummaryIconButton({
    required this.icon,
    required this.onTap,
    this.isDanger = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isDanger ? Colors.redAccent : AppTheme.primary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Ink(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            size: 17,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _QuickOrderProductThumb extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String imageUrl;
  final String title;
  final double size;

  const _QuickOrderProductThumb({
    required this.imageUrl,
    required this.title,
    this.size = 64,
  });

  @override
  Widget build(BuildContext context) {
    final safeUrl = imageUrl.trim();
    final hasImage = safeUrl.isNotEmpty;
    final cacheSize = _cacheSizeFor(context);
    final optimizedUrl = hasImage
        ? _quickOrderOptimizedImageUrl(
            safeUrl,
            width: cacheSize,
            height: cacheSize,
            quality: 62,
          )
        : '';

    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppTheme.surfaceSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: hasImage
              ? _buildNetworkImage(
                  context,
                  optimizedUrl,
                  cacheSize: cacheSize,
                  fallbackUrl: optimizedUrl == safeUrl ? null : safeUrl,
                )
              : _buildFallback(),
        ),
      ),
    );
  }

  Widget _buildNetworkImage(
    BuildContext context,
    String url, {
    required int cacheSize,
    String? fallbackUrl,
  }) {
    final safeUrl = url.trim();
    if (safeUrl.isEmpty || _quickOrderLooksLikeVideoUrl(safeUrl)) {
      return _buildFallback();
    }

    final cachedBytes = _quickOrderCachedImageBytesSync(safeUrl);
    if (cachedBytes != null && cachedBytes.isNotEmpty) {
      return Image.memory(
        cachedBytes,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        alignment: Alignment.center,
        cacheWidth: cacheSize,
        cacheHeight: cacheSize,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildFallback(),
      );
    }

    final cachedFile = _quickOrderCachedImageFileSync(safeUrl);
    if (cachedFile != null) {
      return Image.file(
        cachedFile,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        alignment: Alignment.center,
        cacheWidth: cacheSize,
        cacheHeight: cacheSize,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) {
          try {
            cachedFile.deleteSync();
          } catch (_) {}
          _quickOrderImageFilePathCache.remove(safeUrl);
          _quickOrderCacheImageInBackground(
            safeUrl,
            keepBytesInMemory: true,
          );
          return _buildNetworkImage(
            context,
            safeUrl,
            cacheSize: cacheSize,
            fallbackUrl: fallbackUrl,
          );
        },
      );
    }

    final fallbackForCached = (fallbackUrl ?? '').trim();
    if (fallbackForCached.isNotEmpty && fallbackForCached != safeUrl) {
      final fallbackBytes = _quickOrderCachedImageBytesSync(fallbackForCached);
      if (fallbackBytes != null && fallbackBytes.isNotEmpty) {
        _quickOrderCacheImageInBackground(safeUrl, keepBytesInMemory: true);
        return Image.memory(
          fallbackBytes,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          alignment: Alignment.center,
          cacheWidth: cacheSize,
          cacheHeight: cacheSize,
          filterQuality: FilterQuality.low,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildFallback(),
        );
      }

      final fallbackFile = _quickOrderCachedImageFileSync(fallbackForCached);
      if (fallbackFile != null) {
        _quickOrderCacheImageInBackground(safeUrl, keepBytesInMemory: true);
        return Image.file(
          fallbackFile,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          alignment: Alignment.center,
          cacheWidth: cacheSize,
          cacheHeight: cacheSize,
          filterQuality: FilterQuality.low,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildFallback(),
        );
      }
    }

    _quickOrderCacheImageInBackground(safeUrl, keepBytesInMemory: true);

    return Image.network(
      safeUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      alignment: Alignment.center,
      cacheWidth: cacheSize,
      cacheHeight: cacheSize,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) {
        final fallback = (fallbackUrl ?? '').trim();
        if (fallback.isNotEmpty && fallback != safeUrl) {
          _quickOrderCacheImageInBackground(
            fallback,
            keepBytesInMemory: true,
          );
          return _buildNetworkImage(
            context,
            fallback,
            cacheSize: cacheSize,
          );
        }

        return _buildFallback();
      },
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) {
          return child;
        }
        return _buildLoadingFallback();
      },
    );
  }

  int _cacheSizeFor(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return (size * ratio).clamp(96, 220).round();
  }

  Widget _buildLoadingFallback() {
    return Container(
      color: AppTheme.surfaceSoft,
      alignment: Alignment.center,
      child: const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 1.8,
          color: AppTheme.primary,
        ),
      ),
    );
  }

  Widget _buildFallback() {
    final trimmed = title.trim();
    final letter = trimmed.isEmpty ? '?' : trimmed.substring(0, 1);

    return Container(
      color: AppTheme.surfaceSoft,
      alignment: Alignment.center,
      child: Text(
        letter,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: _fontFamily,
          fontSize: size * 0.28,
          fontWeight: FontWeight.w800,
          color: AppTheme.primaryDark,
        ),
      ),
    );
  }
}

bool _quickOrderLooksLikeVideoUrl(String url) {
  final lower = url.toLowerCase().trim();
  final path = Uri.tryParse(lower)?.path.toLowerCase() ?? lower;
  return path.endsWith('.mp4') ||
      path.endsWith('.mov') ||
      path.endsWith('.avi') ||
      path.endsWith('.mkv') ||
      path.endsWith('.webm') ||
      path.endsWith('.m4v') ||
      path.endsWith('.3gp');
}

Future<Directory?> _quickOrderImageCacheDirectory() {
  if (kIsWeb) return Future<Directory?>.value(null);

  final currentFuture = _quickOrderImageDiskCacheDirectoryFuture;
  if (currentFuture != null) return currentFuture;

  final future = () async {
    try {
      final root = await getApplicationSupportDirectory();
      final directory = Directory(
        '${root.path}${Platform.pathSeparator}$_kQuickOrderImageDiskCacheFolder',
      );
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      _quickOrderImageDiskCachePath = directory.path;
      return directory;
    } catch (_) {
      return _quickOrderTempImageCacheDirectorySync();
    }
  }();

  _quickOrderImageDiskCacheDirectoryFuture = future;
  return future;
}

void _quickOrderPrimeImageCacheDirectory() {
  if (kIsWeb || _quickOrderImageDiskCachePath != null) return;
  unawaited(_quickOrderImageCacheDirectory().catchError((_) => null));
}

Directory? _quickOrderTempImageCacheDirectorySync() {
  if (kIsWeb) return null;

  try {
    final directory = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$_kQuickOrderImageDiskCacheFolder',
    );
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    return directory;
  } catch (_) {
    return null;
  }
}

Directory? _quickOrderImageCacheDirectorySync() {
  if (kIsWeb) return null;

  final path = _quickOrderImageDiskCachePath;
  if (path != null && path.trim().isNotEmpty) {
    try {
      final directory = Directory(path);
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      return directory;
    } catch (_) {}
  }

  _quickOrderPrimeImageCacheDirectory();
  return _quickOrderTempImageCacheDirectorySync();
}

String _quickOrderImageCacheKey(String url) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(url.trim())) {
    hash ^= byte;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

String _quickOrderImageCachePathInDirectory(
  String url,
  Directory directory,
) {
  return '${directory.path}${Platform.pathSeparator}${_quickOrderImageCacheKey(url)}.img';
}

Uint8List? _quickOrderCachedImageBytesSync(String url) {
  final key = url.trim();
  if (key.isEmpty || _quickOrderLooksLikeVideoUrl(key)) return null;
  final bytes = _quickOrderImageBytesCache[key];
  return bytes == null || bytes.isEmpty ? null : bytes;
}

File? _quickOrderCachedImageFileSync(String url) {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty || kIsWeb || _quickOrderLooksLikeVideoUrl(cleanUrl)) {
    return null;
  }

  File? usable(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    try {
      final file = File(path);
      if (file.existsSync() && file.lengthSync() > 256) {
        try {
          file.setLastModifiedSync(DateTime.now());
        } catch (_) {}
        return file;
      }
    } catch (_) {}
    return null;
  }

  final cachedPath = _quickOrderImageFilePathCache[cleanUrl];
  final cachedFile = usable(cachedPath);
  if (cachedFile != null) return cachedFile;
  if (cachedPath != null) _quickOrderImageFilePathCache.remove(cleanUrl);

  final directories = <Directory>[];
  final primary = _quickOrderImageCacheDirectorySync();
  if (primary != null) directories.add(primary);
  final temp = _quickOrderTempImageCacheDirectorySync();
  if (temp != null && !directories.any((item) => item.path == temp.path)) {
    directories.add(temp);
  }

  for (final directory in directories) {
    final file = usable(_quickOrderImageCachePathInDirectory(cleanUrl, directory));
    if (file != null) {
      _quickOrderImageFilePathCache[cleanUrl] = file.path;
      return file;
    }
  }

  return null;
}

int _quickOrderCurrentMemoryCacheBytes() {
  var total = 0;
  for (final bytes in _quickOrderImageBytesCache.values) {
    total += bytes.lengthInBytes;
  }
  return total;
}

void _quickOrderRememberImageBytes(String url, Uint8List bytes) {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty || bytes.isEmpty) return;
  if (bytes.lengthInBytes > _kQuickOrderImageMaxSingleMemoryBytes) return;

  _quickOrderImageBytesCache.remove(cleanUrl);
  _quickOrderImageBytesCache[cleanUrl] = bytes;

  while (_quickOrderImageBytesCache.length > _kQuickOrderImageMemoryCacheEntries ||
      _quickOrderCurrentMemoryCacheBytes() > _kQuickOrderImageMaxMemoryBytes) {
    if (_quickOrderImageBytesCache.isEmpty) break;
    _quickOrderImageBytesCache.remove(_quickOrderImageBytesCache.keys.first);
  }
}

Future<File?> _quickOrderStreamImageToCacheFile(
  String url,
  File targetFile,
) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return null;

  final parent = targetFile.parent;
  if (!await parent.exists()) {
    await parent.create(recursive: true);
  }

  final tempFile = File('${targetFile.path}.tmp');
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..idleTimeout = const Duration(seconds: 8);

  try {
    final request = await client.getUrl(uri).timeout(const Duration(seconds: 5));
    request.followRedirects = true;
    request.maxRedirects = 5;
    request.headers.set(HttpHeaders.acceptHeader, 'image/avif,image/webp,image/*,*/*;q=0.8');
    request.headers.set(HttpHeaders.cacheControlHeader, 'max-age=31536000');

    final response = await request.close().timeout(const Duration(seconds: 8));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('status ${response.statusCode}');
    }

    final sink = tempFile.openWrite();
    await response.pipe(sink).timeout(const Duration(seconds: 20));

    if (!await tempFile.exists() || await tempFile.length() <= 256) {
      throw const FileSystemException('empty quick order image cache file');
    }

    if (await targetFile.exists()) {
      try {
        await targetFile.delete();
      } catch (_) {}
    }

    final savedFile = await tempFile.rename(targetFile.path);
    try {
      await savedFile.setLastModified(DateTime.now());
    } catch (_) {}
    return savedFile;
  } finally {
    client.close(force: true);
    try {
      if (await tempFile.exists()) await tempFile.delete();
    } catch (_) {}
  }
}

Future<void> _quickOrderTrimImageDiskCache() async {
  if (kIsWeb) return;

  try {
    final directory = await _quickOrderImageCacheDirectory();
    if (directory == null || !await directory.exists()) return;

    final files = await directory
        .list()
        .where((entity) => entity is File && !entity.path.endsWith('.tmp'))
        .cast<File>()
        .toList();

    files.sort((a, b) {
      DateTime aTime;
      DateTime bTime;
      try {
        aTime = a.lastModifiedSync();
      } catch (_) {
        aTime = DateTime.fromMillisecondsSinceEpoch(0);
      }
      try {
        bTime = b.lastModifiedSync();
      } catch (_) {
        bTime = DateTime.fromMillisecondsSinceEpoch(0);
      }
      return bTime.compareTo(aTime);
    });

    var totalBytes = 0;
    for (final file in files) {
      var length = 0;
      try {
        length = await file.length();
      } catch (_) {}

      totalBytes += length;
      if (totalBytes <= _kQuickOrderImageMaxDiskBytes) continue;

      try {
        await file.delete();
      } catch (_) {}
    }
  } catch (_) {}
}

Future<File?> _quickOrderEnsureImageCached(
  String url, {
  bool keepBytesInMemory = false,
}) async {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty || kIsWeb || _quickOrderLooksLikeVideoUrl(cleanUrl)) {
    return null;
  }

  final existingFile = _quickOrderCachedImageFileSync(cleanUrl);
  if (existingFile != null) {
    if (keepBytesInMemory && _quickOrderCachedImageBytesSync(cleanUrl) == null) {
      try {
        final length = await existingFile.length();
        if (length > 0 && length <= _kQuickOrderImageMaxSingleMemoryBytes) {
          _quickOrderRememberImageBytes(cleanUrl, await existingFile.readAsBytes());
        }
      } catch (_) {}
    }
    return existingFile;
  }

  final currentFuture = _quickOrderImageFileLoadFutures[cleanUrl];
  if (currentFuture != null) return currentFuture;

  late final Future<File?> future;
  future = () async {
    final directory = await _quickOrderImageCacheDirectory();
    if (directory == null) return null;

    final targetFile = File(
      _quickOrderImageCachePathInDirectory(cleanUrl, directory),
    );
    final savedFile = await _quickOrderStreamImageToCacheFile(cleanUrl, targetFile);
    if (savedFile == null) return null;

    _quickOrderImageFilePathCache[cleanUrl] = savedFile.path;

    if (keepBytesInMemory) {
      try {
        final length = await savedFile.length();
        if (length > 0 && length <= _kQuickOrderImageMaxSingleMemoryBytes) {
          _quickOrderRememberImageBytes(cleanUrl, await savedFile.readAsBytes());
        }
      } catch (_) {}
    }

    unawaited(_quickOrderTrimImageDiskCache());
    return savedFile;
  }().whenComplete(() {
    if (identical(_quickOrderImageFileLoadFutures[cleanUrl], future)) {
      _quickOrderImageFileLoadFutures.remove(cleanUrl);
    }
  });

  _quickOrderImageFileLoadFutures[cleanUrl] = future;
  return future;
}

void _quickOrderCacheImageInBackground(
  String url, {
  bool keepBytesInMemory = false,
}) {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty || kIsWeb || _quickOrderLooksLikeVideoUrl(cleanUrl)) {
    return;
  }
  if (_quickOrderCachedImageFileSync(cleanUrl) != null &&
      (!keepBytesInMemory || _quickOrderCachedImageBytesSync(cleanUrl) != null)) {
    return;
  }

  unawaited(
    _quickOrderEnsureImageCached(
      cleanUrl,
      keepBytesInMemory: keepBytesInMemory,
    ).catchError((_) => null),
  );
}

String _quickOrderOptimizedImageUrl(
  String url, {
  required int width,
  required int height,
  int quality = 62,
}) {
  // لا نستخدم Supabase render/image نهائياً.
  // الصور السريعة حالياً هي thumbnails فعلية داخل Storage بروابط object/public.
  // تحويل الرابط هنا كان يسبب بطء/فشل عرض على بعض الأجهزة.
  final trimmed = url.trim();
  if (trimmed.isEmpty || _quickOrderLooksLikeVideoUrl(trimmed)) {
    return trimmed;
  }

  return trimmed;
}

const List<String> _iraqGovernorates = [
  'بغداد',
  'البصرة',
  'نينوى',
  'أربيل',
  'النجف',
  'كربلاء',
  'الأنبار',
  'بابل',
  'ديالى',
  'دهوك',
  'القادسية',
  'ذي قار',
  'السليمانية',
  'صلاح الدين',
  'كركوك',
  'واسط',
  'ميسان',
  'المثنى',
];

const List<QuickOrderProduct> _demoQuickOrderProducts = [
  QuickOrderProduct(
    id: '1',
    title: 'تيشيرت قطن فاخر',
    category: 'أزياء',
    code: 'TS-1001',
    price: 15000,
    searchAliases: ['تيشيرت', 'قطن', 'ملابس رجالي', 'قميص'],
    imageFingerprints: [],
  ),
  QuickOrderProduct(
    id: '2',
    title: 'ساعة ذكية برو',
    category: 'أجهزة',
    code: 'SW-2040',
    price: 49000,
    searchAliases: ['ساعة', 'سمارت', 'ذكية', 'watch'],
    imageFingerprints: [],
  ),
  QuickOrderProduct(
    id: '3',
    title: 'عطر مركز 50ml',
    category: 'عطور',
    code: 'PR-5011',
    price: 22000,
    searchAliases: ['عطر', 'برفيوم', '50ml', 'perfume'],
    imageFingerprints: [],
  ),
  QuickOrderProduct(
    id: '4',
    title: 'سماعات ستيريو',
    category: 'أجهزة',
    code: 'HP-7780',
    price: 29000,
    searchAliases: ['سماعة', 'سماعات', 'ستيريو', 'headphone'],
    imageFingerprints: [],
  ),
];
