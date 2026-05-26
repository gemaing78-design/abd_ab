import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../products/models/product_details_model.dart';
import '../../products/pages/product_details_page.dart';
import '../widgets/product_card.dart';
import '../widgets/quick_order_fab.dart';
import '../widgets/support_fab.dart';
import 'Profile_Category_Page.dart';
import '../../profile/widgets/profile_header_section.dart';
import '../../profile/widgets/profile_info_section.dart';
import '../../profile/widgets/profile_menu_section.dart';
import '../../profile/widgets/profile_quick_actions_section.dart';
import '../../profile/pages/my_orders_page.dart';
import '../../profile/pages/profile_stats_page.dart';
import '../../profile/pages/tablighat_page.dart';
import '../../profile/pages/Employees_pages.dart';
import 'wallet_page.dart';
import '../../stors/pages/stors_page.dart';
import '../../fav_page.dart';
import '../../khasa.dart';
import '../../taleem_dialog_fab.dart';

const String _kAppFontFamily = 'Tajawal';
const String _kDashboardMediaBucket = 'dashboard-media';
const String _kDashboardMediaTable = 'dashboard_media';
const String _kCategoriesTable = 'categories';
const String _kProductsTable = 'products';
const String _kProductsSearchView = 'products_search_view';
const String _kProductsFastCardsView = 'products_fast_cards_view';
const int _kProductsLocalCacheVersion = 2;
const int _kProductsLocalCacheMaxRows = 2000;
const int _kHomeProductsInitialVisibleCount = 24;
const int _kHomeProductsLoadMoreCount = 16;
const int _kMaxOrderTotalPieces = 40;
const Duration _kVisibleProductsStockRefreshCooldown = Duration(seconds: 4);
const Duration _kHomeProductsOrderLockDuration = Duration(milliseconds: 850);
const Duration _kStartupPriorityFirstGap = Duration(milliseconds: 180);
const Duration _kStartupPrioritySecondGap = Duration(milliseconds: 420);
const Duration _kStartupPriorityLazyGap = Duration(milliseconds: 750);
const String _kOrdersTable = 'customer_orders';
const String _kOrderItemsTable = 'customer_order_items';
const String _kUserNotificationsTable = 'user_notifications';
const String _kGetNotificationShadeItemsRpc = 'rizq_get_notification_shade_items';
const String _kDismissNotificationFromShadeRpc = 'rizq_dismiss_notification_from_shade';
const String _kProfilesTable = 'profiles';
const String _kAccountEmployeesTable = 'account_employees';
const String _kSupportMessagesTable = 'wallet_messages';
const MethodChannel _kRizqNotificationChannel = MethodChannel('rizq/notifications');
const String _kReserveOrderInventoryRpc = 'reserve_order_inventory';
const List<String> _kBusinessSettingsTableCandidates = <String>[
  'app_business_settings',
  'business_settings',
  'owner_business_settings',
  'app_owner_settings',
];
const double _kFixedDeliveryFeeToCustomer = 5000;
const List<String> _kUnifiedOrderSizeOptions = <String>['S', 'M', 'L', 'XL', 'XXL', 'XXXL', '4XL'];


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

TextTheme _withTajawalTextTheme(TextTheme base) {
  return base.apply(
    fontFamily: _kAppFontFamily,
    displayColor: AppTheme.textPrimary,
    bodyColor: AppTheme.textPrimary,
  );
}

class FigerPage extends StatefulWidget {
  const FigerPage({super.key});

  @override
  State<FigerPage> createState() => _FigerPageState();
}

enum _OrderStatus {
  reviewing,
  preparing,
  readyForCourier,
  delivering,
  delivered,
  returned,
  partialReturned,
}

class _OrderSnapshot {
  final String id;
  final String customerName;
  final double saleTotal;
  final double costTotal;
  final _OrderStatus status;
  final DateTime createdAt;

  const _OrderSnapshot({
    required this.id,
    required this.customerName,
    required this.saleTotal,
    required this.costTotal,
    required this.status,
    required this.createdAt,
  });

  double get profit => saleTotal - costTotal;

  factory _OrderSnapshot.fromMap(Map<String, dynamic> map) {
    return _OrderSnapshot(
      id: _asString(map['id']),
      customerName: _asString(map['customer_name']),
      saleTotal: _asDouble(map['total_amount'] ?? map['sale_price']),
      costTotal: _asDouble(map['cost_total']),
      status: _statusFromString(_asString(map['status'])),
      createdAt:
          DateTime.tryParse(_asString(map['created_at'])) ?? DateTime.now(),
    );
  }
}

class _DashboardMediaItem {
  final String id;
  final String fileName;
  final String mediaUrl;
  final bool isVideo;
  final String extension;
  final String? storagePath;
  final String linkUrl;

  const _DashboardMediaItem({
    required this.id,
    required this.fileName,
    required this.mediaUrl,
    required this.isVideo,
    required this.extension,
    required this.storagePath,
    required this.linkUrl,
  });

  factory _DashboardMediaItem.fromMap(Map<String, dynamic> map) {
    final fileName = _asString(map['file_name'], fallback: 'media');
    final extension =
        _asString(map['extension'], fallback: _extractExtension(fileName));

    return _DashboardMediaItem(
      id: _asString(map['id']),
      fileName: fileName,
      mediaUrl: _asString(map['media_url']),
      isVideo: _asBool(map['is_video']),
      extension: extension,
      storagePath: _asNullableString(map['storage_path']),
      linkUrl: _firstNonEmptyString(<dynamic>[
            map['link_url'],
            map['linkUrl'],
            map['external_url'],
            map['externalUrl'],
            map['target_url'],
            map['targetUrl'],
            map['url'],
          ]) ??
          '',
    );
  }

  bool get hasLink => linkUrl.trim().isNotEmpty;

  _DashboardMediaItem copyWith({
    String? id,
    String? fileName,
    String? mediaUrl,
    bool? isVideo,
    String? extension,
    String? storagePath,
    String? linkUrl,
  }) {
    return _DashboardMediaItem(
      id: id ?? this.id,
      fileName: fileName ?? this.fileName,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      isVideo: isVideo ?? this.isVideo,
      extension: extension ?? this.extension,
      storagePath: storagePath ?? this.storagePath,
      linkUrl: linkUrl ?? this.linkUrl,
    );
  }
}

class _SupabaseProduct {
  final String id;
  final String title;
  final String sku;
  final String category;
  final String? brand;
  final String description;
  final List<String> imageUrls;
  final double salePrice;
  final double? wholesalePrice;
  final double? minPrice;
  final double? oldPrice;
  final int stockQty;
  final int reservedQty;
  final bool isAvailable;
  final bool isFeatured;
  final bool isNew;
  final bool hasDiscount;
  final bool isHidden;
  final int discountPercent;
  final String? discountLabel;
  final bool offerEnabled;
  final String? offerTitle;
  final String? offerSubtitle;
  final String? offerBadge;
  final bool challengeEnabled;
  final String? challengeTitle;
  final String? challengeText;
  final List<ProductVariantOption> colors;
  final List<ProductVariantOption> sizes;
  final String? productCode;
  final double? purchasePrice;
  final List<Map<String, dynamic>> mediaItems;
  final String? material;
  final String? source;
  final String? addedDate;
  final String? createdAt;
  final String? updatedAt;
  final String searchText;
  final List<String> searchAliases;
  final List<String> imageFingerprints;

  const _SupabaseProduct({
    required this.id,
    required this.title,
    required this.sku,
    required this.category,
    required this.brand,
    required this.description,
    required this.imageUrls,
    required this.salePrice,
    required this.wholesalePrice,
    required this.minPrice,
    required this.oldPrice,
    required this.stockQty,
    required this.reservedQty,
    required this.isAvailable,
    required this.isFeatured,
    required this.isNew,
    required this.hasDiscount,
    required this.isHidden,
    required this.discountPercent,
    required this.discountLabel,
    required this.offerEnabled,
    required this.offerTitle,
    required this.offerSubtitle,
    required this.offerBadge,
    required this.challengeEnabled,
    required this.challengeTitle,
    required this.challengeText,
    required this.colors,
    required this.sizes,
    required this.productCode,
    required this.purchasePrice,
    required this.mediaItems,
    required this.material,
    required this.source,
    required this.addedDate,
    required this.createdAt,
    required this.updatedAt,
    required this.searchText,
    required this.searchAliases,
    required this.imageFingerprints,
  });

  factory _SupabaseProduct.fromMap(Map<String, dynamic> map) {
    final hasDiscount = _asBool(map['has_discount']);
    final salePrice = _asDouble(map['sale_price']);
    final oldPrice = _asNullableDouble(map['old_price']);
    final discountPercent = _asInt(map['discount_percent']);

    return _SupabaseProduct(
      id: _asString(map['id']),
      title: _asString(map['title']),
      sku: _asResolvedSku(map),
      category: _asString(map['category'], fallback: 'عام'),
      brand: _asNullableString(map['brand']),
      description: _asString(map['description']),
      imageUrls: _asResolvedImageUrls(map),
      salePrice: salePrice,
      wholesalePrice: _asResolvedPurchasePrice(map),
      minPrice: _asNullableDouble(map['min_price']),
      oldPrice: oldPrice,
      stockQty: _asInt(map['stock_qty']),
      reservedQty: _asInt(map['reserved_qty']),
      isAvailable: _asBool(map['is_available']),
      isFeatured: _asBool(map['is_featured']),
      isNew: _asBool(map['is_new']),
      hasDiscount: hasDiscount,
      isHidden: _asBool(map['is_hidden']),
      discountPercent: discountPercent,
      discountLabel: _asNullableString(map['discount_label']),
      offerEnabled: _asBool(map['offer_enabled']),
      offerTitle: _asNullableString(map['offer_title']),
      offerSubtitle: _asNullableString(map['offer_subtitle']),
      offerBadge: _asNullableString(map['offer_badge']),
      challengeEnabled: _asBool(map['challenge_enabled']),
      challengeTitle: _asNullableString(map['challenge_title']),
      challengeText: _asNullableString(map['challenge_text']),
      colors: _variantOptionsFromJson(map['colors'], isColor: true),
      sizes: _variantOptionsFromJson(map['sizes'], isColor: false),
      productCode: _asResolvedProductCode(map),
      purchasePrice: _asResolvedExplicitPurchasePrice(map),
      mediaItems: _asResolvedMediaItems(map),
      material: _asNullableString(map['material']),
      source: _asNullableString(map['source']),
      addedDate: _asNullableString(map['added_date']),
      createdAt: _asNullableString(map['created_at']),
      updatedAt: _asNullableString(map['updated_at']),
      searchText: _asString(map['search_text']),
      searchAliases: _asStringList(map['search_aliases']),
      imageFingerprints: _asStringList(map['image_fingerprints']),
    );
  }

  _SupabaseProduct copyWith({
    String? title,
    String? sku,
    String? category,
    String? brand,
    String? description,
    List<String>? imageUrls,
    double? salePrice,
    double? wholesalePrice,
    double? minPrice,
    double? oldPrice,
    int? stockQty,
    int? reservedQty,
    bool? isAvailable,
    bool? isFeatured,
    bool? isNew,
    bool? hasDiscount,
    bool? isHidden,
    int? discountPercent,
    String? discountLabel,
    bool? offerEnabled,
    String? offerTitle,
    String? offerSubtitle,
    String? offerBadge,
    bool? challengeEnabled,
    String? challengeTitle,
    String? challengeText,
    List<ProductVariantOption>? colors,
    List<ProductVariantOption>? sizes,
    String? productCode,
    double? purchasePrice,
    List<Map<String, dynamic>>? mediaItems,
    String? material,
    String? source,
    String? addedDate,
    String? createdAt,
    String? updatedAt,
    String? searchText,
    List<String>? searchAliases,
    List<String>? imageFingerprints,
  }) {
    return _SupabaseProduct(
      id: id,
      title: title ?? this.title,
      sku: sku ?? this.sku,
      category: category ?? this.category,
      brand: brand ?? this.brand,
      description: description ?? this.description,
      imageUrls: imageUrls ?? this.imageUrls,
      salePrice: salePrice ?? this.salePrice,
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      minPrice: minPrice ?? this.minPrice,
      oldPrice: oldPrice ?? this.oldPrice,
      stockQty: stockQty ?? this.stockQty,
      reservedQty: reservedQty ?? this.reservedQty,
      isAvailable: isAvailable ?? this.isAvailable,
      isFeatured: isFeatured ?? this.isFeatured,
      isNew: isNew ?? this.isNew,
      hasDiscount: hasDiscount ?? this.hasDiscount,
      isHidden: isHidden ?? this.isHidden,
      discountPercent: discountPercent ?? this.discountPercent,
      discountLabel: discountLabel ?? this.discountLabel,
      offerEnabled: offerEnabled ?? this.offerEnabled,
      offerTitle: offerTitle ?? this.offerTitle,
      offerSubtitle: offerSubtitle ?? this.offerSubtitle,
      offerBadge: offerBadge ?? this.offerBadge,
      challengeEnabled: challengeEnabled ?? this.challengeEnabled,
      challengeTitle: challengeTitle ?? this.challengeTitle,
      challengeText: challengeText ?? this.challengeText,
      colors: colors ?? this.colors,
      sizes: sizes ?? this.sizes,
      productCode: productCode ?? this.productCode,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      mediaItems: mediaItems ?? this.mediaItems,
      material: material ?? this.material,
      source: source ?? this.source,
      addedDate: addedDate ?? this.addedDate,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      searchText: searchText ?? this.searchText,
      searchAliases: searchAliases ?? this.searchAliases,
      imageFingerprints: imageFingerprints ?? this.imageFingerprints,
    );
  }
}

class _CartItemModel {
  final ProductDetailsModel product;
  final int quantity;
  final String? selectedColorId;
  final String? selectedSizeId;
  final String? selectedMediaKey;

  const _CartItemModel({
    required this.product,
    required this.quantity,
    this.selectedColorId,
    this.selectedSizeId,
    this.selectedMediaKey,
  });

  _CartItemModel copyWith({
    ProductDetailsModel? product,
    int? quantity,
    String? selectedColorId,
    String? selectedSizeId,
    String? selectedMediaKey,
  }) {
    return _CartItemModel(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      selectedColorId: selectedColorId ?? this.selectedColorId,
      selectedSizeId: selectedSizeId ?? this.selectedSizeId,
      selectedMediaKey: selectedMediaKey ?? this.selectedMediaKey,
    );
  }
}

class _StockReservation {
  final String productId;
  final int quantity;
  final String? selectedColorId;
  final String? selectedSizeId;
  final String? selectedMediaKey;
  final String? cartKey;

  const _StockReservation({
    required this.productId,
    required this.quantity,
    this.selectedColorId,
    this.selectedSizeId,
    this.selectedMediaKey,
    this.cartKey,
  });
}

class _CategoryCardData {
  final String title;
  final String? coverUrl;

  const _CategoryCardData({
    required this.title,
    required this.coverUrl,
  });
}

class _ProductCardPresentation {
  final List<Map<String, dynamic>> mediaItems;
  final List<String> imageUrls;
  final int primaryQty;
  final String? primaryMediaKey;

  const _ProductCardPresentation({
    required this.mediaItems,
    required this.imageUrls,
    required this.primaryQty,
    required this.primaryMediaKey,
  });
}

class _SupabaseCategory {
  final String id;
  final String title;
  final String? coverUrl;
  final int sortOrder;
  final bool isActive;

  const _SupabaseCategory({
    required this.id,
    required this.title,
    required this.coverUrl,
    required this.sortOrder,
    required this.isActive,
  });

  factory _SupabaseCategory.fromMap(Map<String, dynamic> map) {
    return _SupabaseCategory(
      id: _asString(map['id']),
      title: _asString(
        map['title'],
        fallback: _asString(map['name'], fallback: 'قسم بدون عنوان'),
      ),
      coverUrl: _asNullableString(map['cover_url']),
      sortOrder: _asInt(map['sort_order']),
      isActive: _asBool(map['is_active']),
    );
  }
}


class _NotificationShadeItem {
  final String id;
  final String title;
  final String body;
  final String type;
  final String orderStatus;
  final DateTime createdAt;
  final bool isRead;
  final String sourceTable;
  final Map<String, dynamic> raw;

  const _NotificationShadeItem({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.orderStatus,
    required this.createdAt,
    required this.isRead,
    required this.sourceTable,
    required this.raw,
  });

  String get uniqueKey => '$sourceTable::$id';

  bool get canPersistDelete => sourceTable == _kUserNotificationsTable;

  IconData get icon {
    final normalizedType = type.toLowerCase().trim();
    final normalizedOrderStatus = orderStatus.toLowerCase().trim();

    if (normalizedType.contains('wallet')) {
      return Icons.account_balance_wallet_outlined;
    }
    if (normalizedType.contains('support')) {
      return Icons.support_agent_rounded;
    }
    if (normalizedType.contains('product')) {
      return Icons.local_mall_outlined;
    }
    if (normalizedType.contains('shipment') ||
        normalizedType.contains('delivery') ||
        normalizedOrderStatus.isNotEmpty) {
      return Icons.local_shipping_outlined;
    }
    return Icons.notifications_rounded;
  }

  _NotificationShadeItem copyWith({
    String? id,
    String? title,
    String? body,
    String? type,
    String? orderStatus,
    DateTime? createdAt,
    bool? isRead,
    String? sourceTable,
    Map<String, dynamic>? raw,
  }) {
    return _NotificationShadeItem(
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      type: type ?? this.type,
      orderStatus: orderStatus ?? this.orderStatus,
      createdAt: createdAt ?? this.createdAt,
      isRead: isRead ?? this.isRead,
      sourceTable: sourceTable ?? this.sourceTable,
      raw: raw ?? this.raw,
    );
  }

  factory _NotificationShadeItem.fromUserNotification(
    Map<String, dynamic> map, {
    bool? forceRead,
  }) {
    final data = _notificationShadeDecodeData(map['data']);
    final title = _firstNonEmptyString(<dynamic>[
          map['title'],
          data['title'],
          'رزق',
        ]) ??
        'رزق';
    final body = _firstNonEmptyString(<dynamic>[
          map['body'],
          map['message'],
          map['content'],
          map['text'],
          map['note'],
          data['body'],
          data['message'],
          data['content'],
          data['text'],
          'لديك إشعار جديد داخل رزق.',
        ]) ??
        'لديك إشعار جديد داخل رزق.';

    return _NotificationShadeItem(
      id: _asString(
        map['id'],
        fallback: DateTime.now().microsecondsSinceEpoch.toString(),
      ),
      title: title,
      body: body,
      type: _firstNonEmptyString(<dynamic>[
            map['type'],
            data['type'],
            data['screen'],
          ]) ??
          '',
      orderStatus: _firstNonEmptyString(<dynamic>[
            map['order_status'],
            data['order_status'],
            data['status'],
          ]) ??
          '',
      createdAt: _notificationShadeReadDate(map).toLocal(),
      isRead: forceRead ?? _notificationShadeReadState(map),
      sourceTable: _kUserNotificationsTable,
      raw: <String, dynamic>{...map, if (data.isNotEmpty) 'data': data},
    );
  }

  factory _NotificationShadeItem.fromSupportMessage(Map<String, dynamic> map) {
    final preview = _firstNonEmptyString(<dynamic>[
          map['message'],
          map['content'],
          map['body'],
          map['text'],
          map['note'],
          'فريق رزق رد عليك. افتح الدعم وشوف آخر تحديث.',
        ]) ??
        'فريق رزق رد عليك. افتح الدعم وشوف آخر تحديث.';

    return _NotificationShadeItem(
      id: 'support_${_asString(
        map['id'],
        fallback: DateTime.now().microsecondsSinceEpoch.toString(),
      )}',
      title: 'رسالة جديدة من الدعم',
      body: preview,
      type: 'support_message',
      orderStatus: '',
      createdAt: _notificationShadeReadDate(map).toLocal(),
      isRead: false,
      sourceTable: _kSupportMessagesTable,
      raw: <String, dynamic>{
        ...map,
        'type': 'support_message',
        'data': <String, dynamic>{'screen': 'support'},
      },
    );
  }
}

Map<String, dynamic> _notificationShadeDecodeData(dynamic value) {
  if (value is Map) {
    return value.map((key, entryValue) => MapEntry(key.toString(), entryValue));
  }

  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        return decoded.map(
          (key, entryValue) => MapEntry(key.toString(), entryValue),
        );
      }
    } catch (_) {}
  }

  return <String, dynamic>{};
}

DateTime _notificationShadeReadDate(Map<String, dynamic> map) {
  for (final key in const <String>[
    'created_at',
    'updated_at',
    'sent_at',
    'date',
    'time',
  ]) {
    final raw = _asString(map[key]);
    if (raw.isEmpty) continue;

    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed;
  }

  return DateTime.now();
}

bool _notificationShadeReadState(Map<String, dynamic> map) {
  if (_asBool(map['is_read']) ||
      _asBool(map['read']) ||
      _asBool(map['seen']) ||
      _asBool(map['is_seen']) ||
      _asBool(map['opened']) ||
      _asBool(map['is_opened'])) {
    return true;
  }

  for (final key in const <String>[
    'read_at',
    'seen_at',
    'opened_at',
    'viewed_at',
  ]) {
    if (_asString(map[key]).isNotEmpty) return true;
  }

  final status = _asString(map['status']).toLowerCase().trim();
  return status == 'read' ||
      status == 'seen' ||
      status == 'opened' ||
      status == 'viewed';
}

class _FigerPageState extends State<FigerPage> with WidgetsBindingObserver {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final PageController _heroMediaPageController = PageController();
  final ScrollController _homeScrollController = ScrollController();
  final ValueNotifier<int> _heroMediaIndexNotifier = ValueNotifier<int>(0);

  Timer? _heroMediaTimer;
  Timer? _searchDebounceTimer;
  Timer? _homeImagePrecacheDebounceTimer;
  Timer? _visibleProductsStockRefreshTimer;
  Timer? _homeProductsOrderLockTimer;
  bool _hasStartedDeferredStartupTasks = false;
  String _activeSearchQuery = '';
  String _homeImagePrecacheFingerprint = '';
  String _lastHomeImagePrecacheBuildSignature = '';
  String _lastVisibleProductsStockRefreshSignature = '';
  bool _isRefreshingVisibleProductsStock = false;
  bool _hasPendingVisibleProductsStockRefresh = false;
  String _homeProductsPaginationFingerprint = '';
  int _homeVisibleProductsLimit = _kHomeProductsInitialVisibleCount;
  String _homeProductsStableOrderKey = '';
  List<String> _homeProductsStableOrderIds = const <String>[];
  final Map<String, List<String>> _homeCardMediaStableOrderKeys = <String, List<String>>{};

  List<String> _cachedCategories = const <String>['الكل'];
  List<_CategoryCardData> _cachedCategoryItems = const <_CategoryCardData>[];
  Map<String, int> _cachedCategoryProductCounts = const <String, int>{};
  Map<String, String> _cachedProductSearchText = const <String, String>{};

  int _productsVersion = 0;
  int _inventoryPresentationVersion = 0;
  List<QuickOrderProduct>? _quickOrderProductsCache;
  int _quickOrderProductsCacheProductsVersion = -1;
  int _quickOrderProductsCacheInventoryVersion = -1;

  bool _isSearchExpanded = false;
  int _selectedCategory = 0;
  int _currentBottomIndex = 0;
  final Set<int> _visitedBottomTabs = <int>{0};
  int _heroMediaIndex = 0;

  final List<_CartItemModel> _cartItems = [];
  final List<_StockReservation> _committedStockReservations = [];
  List<_OrderSnapshot> _orders = [];
  List<_SupabaseProduct> _products = [];
  Set<String> _privateProductIds = <String>{};
  List<_DashboardMediaItem> _dashboardMedia = [];
  List<_SupabaseCategory> _dbCategories = [];

  double _deliveryFee = _kFixedDeliveryFeeToCustomer;
  final double _discount = 0;

  bool _isLoadingProducts = true;
  bool _isLoadingOrders = true;
  bool _isLoadingDashboardMedia = true;
  bool _isLoadingCategories = true;
  bool _isSavingOrder = false;
  String? _productsError;

  bool _isLoadingEmployeeAccess = true;
  bool _isEmployeeAccount = false;
  bool _canViewWallet = true;
  bool _canViewStats = true;
  bool _canManageEmployees = true;
  String? _linkedOwnerUserId;
  String _linkedOwnerFullName = '';
  String _linkedOwnerPhone = '';

  RealtimeChannel? _productsNotificationChannel;
  RealtimeChannel? _supportMessagesNotificationChannel;
  RealtimeChannel? _userNotificationsChannel;
  String? _supportMessagesRealtimeKey;
  String? _userNotificationsRealtimeKey;
  final Set<String> _knownProductIdsForNotifications = <String>{};
  final Set<String> _shownUserNotificationIds = <String>{};
  bool _productsNotificationsPrimed = false;
  bool _isCheckingNotificationPermission = false;
  bool _isNotificationPermissionDialogVisible = false;
  int _supportUnreadMessagesCount = 0;

  List<_NotificationShadeItem> _notificationShadeItems = [];
  bool _isLoadingNotificationShade = false;
  bool _hasLoadedNotificationShade = false;
  String? _notificationShadeError;

  // قراءة التبليغات/الإشعارات لازم تبقى ثابتة حتى لو فشل تحديث Supabase بسبب RLS
  // أو رجعت الصفحة وحملت من الكاش/السيرفر. هذا كاش محلي صغير للمقروء فقط، لا يلمس
  // محتوى الإشعار ولا الطلبات ولا المنتجات.
  final Set<String> _localReadNotificationShadeKeys = <String>{};
  Future<void>? _localReadNotificationShadeKeysFuture;

  // إخفاء مؤقت داخل نفس الجلسة حتى تختفي الستارة فوراً بدون انتظار الشبكة.
  // الحفظ الدائم يتم بالخلفية عبر Supabase RPC بدون تعطيل الواجهة.
  final Set<String> _locallyDismissedNotificationShadeIds = <String>{};

  List<_NotificationShadeItem> get _notificationOnlyShadeItems {
    return _notificationShadeItems
        .where(
          (item) =>
              !_isTablighatShadeItem(item) &&
              !_isOrderRelatedNotificationShadeItem(item),
        )
        .toList(growable: false);
  }

  List<_NotificationShadeItem> get _tablighatShadeItems {
    return _notificationShadeItems
        .where(_isTablighatShadeItem)
        .toList(growable: false);
  }

  int get _notificationShadeUnreadCount {
    return _notificationOnlyShadeItems.where((item) => !item.isRead).length;
  }

  int get _tablighatShadeUnreadCount {
    return _tablighatShadeItems.where((item) => !item.isRead).length;
  }

  User? get _currentUser => supabase.auth.currentUser;

  String? _currentUserMeta(String key) {
    final metadata = _currentUser?.userMetadata;
    if (metadata == null) return null;

    final value = metadata[key];
    if (value == null) return null;

    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  String _profileName() {
    return _firstNonEmptyString([
          _currentUserMeta('full_name'),
          _currentUserMeta('fullName'),
          _currentUserMeta('name'),
          _currentUserMeta('username'),
          _currentUser?.phone,
          _currentUser?.email,
        ]) ??
        'المستخدم';
  }

  String _profileFirstName() {
    final raw = _profileName().trim();
    if (raw.isEmpty) return 'المستخدم';

    final parts = raw.split(RegExp(r'\s+')).where((e) => e.trim().isNotEmpty).toList();
    if (parts.isEmpty) return 'المستخدم';

    return parts.first;
  }

  String _profilePhone() {
    return _firstNonEmptyString([
          _currentUser?.phone,
          _currentUserMeta('phone'),
          _currentUserMeta('phone_number'),
        ]) ??
        'رقم الهاتف غير مضاف';
  }

  String _profileEmail() {
    return _firstNonEmptyString([
          _currentUser?.email,
          _currentUserMeta('email'),
        ]) ??
        'البريد غير مضاف';
  }

  String _profileCity() {
    return _firstNonEmptyString([
          _currentUserMeta('city'),
          _currentUserMeta('governorate'),
          _currentUserMeta('location'),
        ]) ??
        'غير محدد';
  }

  String _profileAddress() {
    return _firstNonEmptyString([
          _currentUserMeta('address'),
          _currentUserMeta('landmark'),
          _currentUserMeta('full_address'),
        ]) ??
        'العنوان غير مضاف';
  }

  String _profileImageUrl() {
    return _firstNonEmptyString([
          _currentUserMeta('avatar_url'),
          _currentUserMeta('avatarUrl'),
          _currentUserMeta('image_url'),
          _currentUserMeta('imageUrl'),
          _currentUserMeta('photo_url'),
          _currentUserMeta('photoUrl'),
        ]) ??
        '';
  }

  String _normalizePhoneLookup(String? value) {
    if (value == null || value.trim().isEmpty) return '';

    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('964') && digits.length > 3) {
      digits = digits.substring(3);
    }
    if (digits.startsWith('0') && digits.length > 1) {
      digits = digits.substring(1);
    }
    return digits;
  }


  String _normalizeText(String value) {
    return value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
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

  String? _normalizeOptionalSubmittedPhone(String? value) {
    final normalized = _normalizeSubmittedPhone(value ?? '');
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
    String? value, {
    required String fallbackPhone,
  }) {
    final cleaned = _normalizeArabicDigits(value ?? '').trim();
    if (cleaned.isNotEmpty) {
      final digitsOnly = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
      return digitsOnly.isNotEmpty ? digitsOnly : cleaned;
    }

    return fallbackPhone.isEmpty ? null : fallbackPhone;
  }

  String? _firstCurrentUserMeta(List<String> keys) {
    for (final key in keys) {
      final value = _currentUserMeta(key);
      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }

  List<String> _expandPhoneLookupCandidates(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return const <String>[];

    final rawDigits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    final normalized = _normalizePhoneLookup(trimmed);

    final candidates = <String>{
      trimmed,
      rawDigits,
      normalized,
    };

    if (normalized.isNotEmpty) {
      candidates.add('0$normalized');
      candidates.add('964$normalized');
      candidates.add('+964$normalized');
      candidates.add('00964$normalized');
    }

    return candidates
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  String? get _effectiveAccountUserId {
    final ownerId = (_linkedOwnerUserId ?? '').trim();
    if (_isEmployeeAccount && ownerId.isNotEmpty) {
      return ownerId;
    }
    return _currentUser?.id;
  }

  String? get _effectiveAccountPhone {
    if (_isEmployeeAccount && _linkedOwnerPhone.trim().isNotEmpty) {
      return _linkedOwnerPhone.trim();
    }

    return _firstNonEmptyString([
      _currentUser?.phone,
      _currentUserMeta('phone'),
      _currentUserMeta('phone_number'),
    ]);
  }

  Future<void> _loadEmployeeAccess() async {
    final currentUser = _currentUser;
    if (currentUser == null) {
      if (!mounted) return;
      setState(() {
        _isLoadingEmployeeAccess = false;
        _isEmployeeAccount = false;
        _canViewWallet = true;
        _canViewStats = true;
        _canManageEmployees = true;
        _linkedOwnerUserId = null;
        _linkedOwnerFullName = '';
        _linkedOwnerPhone = '';
      });
      return;
    }

    try {
      final metadata = currentUser.userMetadata ?? <String, dynamic>{};

      final metadataOwnerUserId = _firstCurrentUserMeta([
        'owner_user_id',
        'ownerUserId',
        'account_user_id',
        'accountUserId',
        'linked_owner_user_id',
      ]);
      final metadataOwnerFullName = _firstCurrentUserMeta([
        'owner_full_name',
        'ownerFullName',
        'account_full_name',
        'accountFullName',
        'owner_name',
      ]);
      final metadataOwnerPhone = _firstCurrentUserMeta([
        'owner_phone',
        'ownerPhone',
        'account_phone',
        'accountPhone',
      ]);
      final metadataRole = (_firstCurrentUserMeta([
            'role',
            'account_type',
            'accountType',
          ]) ?? '')
          .trim()
          .toLowerCase();
      final metadataIsEmployee =
          _asBool(metadata['is_employee']) ||
          _asBool(metadata['isEmployee']) ||
          metadataRole == 'employee';

      Map<String, dynamic>? employeeRow;

      if (metadataIsEmployee || (metadataOwnerUserId ?? '').trim().isNotEmpty) {
        employeeRow = <String, dynamic>{
          'owner_user_id': metadataOwnerUserId,
          'owner_full_name': metadataOwnerFullName,
          'owner_phone': metadataOwnerPhone,
          'can_view_wallet': metadata['can_view_wallet'],
          'can_view_stats': metadata['can_view_stats'],
          'can_manage_employees': metadata['can_manage_employees'],
        };
      }

      final phoneCandidates = <String>{
        ..._expandPhoneLookupCandidates(currentUser.phone),
        ..._expandPhoneLookupCandidates(_currentUserMeta('phone')),
        ..._expandPhoneLookupCandidates(_currentUserMeta('phone_number')),
        ..._expandPhoneLookupCandidates(_firstCurrentUserMeta([
          'employee_phone',
          'employeePhone',
          'login_phone',
          'loginPhone',
        ])),
      }..removeWhere((value) => value.trim().isEmpty);

      for (final phone in phoneCandidates) {
        try {
          final response = await supabase
              .from(_kAccountEmployeesTable)
              .select(
                'owner_user_id, owner_full_name, owner_phone, employee_full_name, '
                'phone, role, is_active, can_view_wallet, can_view_stats, can_manage_employees'
              )
              .eq('phone', phone)
              .eq('is_active', true)
              .maybeSingle();

          if (response is Map) {
            final dbRow = Map<String, dynamic>.from(response as Map);
            employeeRow = <String, dynamic>{
              ...?employeeRow,
              ...dbRow,
              'owner_user_id': _firstNonEmptyString([
                dbRow['owner_user_id'],
                employeeRow?['owner_user_id'],
              ]),
              'owner_full_name': _firstNonEmptyString([
                dbRow['owner_full_name'],
                employeeRow?['owner_full_name'],
              ]),
              'owner_phone': _firstNonEmptyString([
                dbRow['owner_phone'],
                employeeRow?['owner_phone'],
              ]),
            };
            break;
          }
        } catch (_) {}
      }

      final resolvedOwnerUserId = _firstNonEmptyString([
        employeeRow?['owner_user_id'],
        metadataOwnerUserId,
      ]);
      final resolvedOwnerFullName = _firstNonEmptyString([
        employeeRow?['owner_full_name'],
        metadataOwnerFullName,
      ]);
      final resolvedOwnerPhone = _firstNonEmptyString([
        employeeRow?['owner_phone'],
        metadataOwnerPhone,
      ]);

      final isEmployee =
          metadataIsEmployee || (resolvedOwnerUserId ?? '').trim().isNotEmpty;

      final hasWalletPermission = employeeRow?.containsKey('can_view_wallet') == true;
      final hasStatsPermission = employeeRow?.containsKey('can_view_stats') == true;
      final hasManageEmployeesPermission =
          employeeRow?.containsKey('can_manage_employees') == true;

      if (!mounted) return;
      setState(() {
        _isLoadingEmployeeAccess = false;
        _isEmployeeAccount = isEmployee;
        _canViewWallet = !isEmployee
            ? true
            : (hasWalletPermission ? _asBool(employeeRow?['can_view_wallet']) : true);
        _canViewStats = !isEmployee
            ? true
            : (hasStatsPermission ? _asBool(employeeRow?['can_view_stats']) : true);
        _canManageEmployees = !isEmployee
            ? true
            : (hasManageEmployeesPermission
                ? _asBool(employeeRow?['can_manage_employees'])
                : true);
        _linkedOwnerUserId = isEmployee ? resolvedOwnerUserId : null;
        _linkedOwnerFullName = isEmployee ? (resolvedOwnerFullName ?? '') : '';
        _linkedOwnerPhone = isEmployee ? (resolvedOwnerPhone ?? '') : '';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingEmployeeAccess = false;
        _isEmployeeAccount = false;
        _canViewWallet = true;
        _canViewStats = true;
        _canManageEmployees = true;
        _linkedOwnerUserId = null;
        _linkedOwnerFullName = '';
        _linkedOwnerPhone = '';
      });
    }
  }

  Future<Map<String, dynamic>?> _loadProfileRowById(String userId) async {
    try {
      final response = await supabase
          .from(_kProfilesTable)
          .select('id, full_name, username, phone, email, city, address, role')
          .eq('id', userId)
          .maybeSingle();

      if (response is Map) {
        return (response as Map)
            .map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {}

    return null;
  }

  Future<void> _refreshProfileAccessAndOrders() async {
    await _loadEmployeeAccess();
    _setupRealtimeNotificationChannels();
    await _loadOrders();
  }

  void _showRestrictedAccessMessage(String label) {
    if (!mounted) return;
    _showRizqTopToast(context, '$label غير مفعّل لهذا الحساب');
  }

  void _showComingSoonMessage(String title) {
    if (!mounted) return;
    _showRizqTopToast(context, '$title قريبًا');
  }

  Future<Map<String, dynamic>?> _loadCurrentProfileRow() async {
    final currentUser = _currentUser;
    if (currentUser == null) return null;
    return _loadProfileRowById(currentUser.id);
  }

  Future<Map<String, dynamic>> _buildOrderAccountPayload() async {
    final currentUser = _currentUser;

    final metadataOwnerUserId = _firstCurrentUserMeta([
      'owner_user_id',
      'ownerUserId',
      'account_user_id',
      'accountUserId',
      'linked_owner_user_id',
    ]);
    final metadataOwnerFullName = _firstCurrentUserMeta([
      'owner_full_name',
      'ownerFullName',
      'account_full_name',
      'accountFullName',
      'owner_name',
    ]);
    final metadataOwnerUsername = _firstCurrentUserMeta([
      'owner_username',
      'ownerUsername',
      'account_username',
      'accountUsername',
    ]);
    final metadataOwnerPhone = _firstCurrentUserMeta([
      'owner_phone',
      'ownerPhone',
      'account_phone',
      'accountPhone',
    ]);
    final metadataOwnerEmail = _firstCurrentUserMeta([
      'owner_email',
      'ownerEmail',
      'account_email',
      'accountEmail',
    ]);

    final isEmployee =
        _isEmployeeAccount || (metadataOwnerUserId ?? '').trim().isNotEmpty;

    final effectiveAccountUserId = _firstNonEmptyString([
      if (isEmployee) _linkedOwnerUserId,
      if (isEmployee) metadataOwnerUserId,
      _effectiveAccountUserId,
    ]);

    final profileRow = (effectiveAccountUserId ?? '').trim().isEmpty
        ? null
        : await _loadProfileRowById(effectiveAccountUserId!.trim());

    final accountFullName = _firstNonEmptyString([
      if (isEmployee) _linkedOwnerFullName,
      if (isEmployee) metadataOwnerFullName,
      profileRow?['full_name'],
      if (!isEmployee) _currentUserMeta('full_name'),
      if (!isEmployee) _currentUserMeta('fullName'),
      if (!isEmployee) _currentUserMeta('name'),
      if (!isEmployee) _currentUserMeta('username'),
    ]);

    final accountUsername = _firstNonEmptyString([
      if (isEmployee) metadataOwnerUsername,
      profileRow?['username'],
      if (!isEmployee) _currentUserMeta('username'),
      if (!isEmployee) _currentUserMeta('user_name'),
    ]);

    final accountPhone = _firstNonEmptyString([
      if (isEmployee) _linkedOwnerPhone,
      if (isEmployee) metadataOwnerPhone,
      profileRow?['phone'],
      if (!isEmployee) currentUser?.phone,
      if (!isEmployee) _currentUserMeta('phone'),
      if (!isEmployee) _currentUserMeta('phone_number'),
    ]);

    final accountEmail = _firstNonEmptyString([
      if (isEmployee) metadataOwnerEmail,
      profileRow?['email'],
      if (!isEmployee) currentUser?.email,
      if (!isEmployee) _currentUserMeta('email'),
    ]);

    return <String, dynamic>{
      'account_user_id': (effectiveAccountUserId ?? '').trim().isEmpty
          ? null
          : effectiveAccountUserId!.trim(),
      'created_by_user_id': (currentUser?.id ?? '').trim().isEmpty
          ? null
          : currentUser!.id,
      'account_full_name': (accountFullName ?? '').trim().isEmpty
          ? null
          : accountFullName!.trim(),
      'account_username': (accountUsername ?? '').trim().isEmpty
          ? null
          : accountUsername!.trim(),
      'account_phone': (accountPhone ?? '').trim().isEmpty
          ? null
          : accountPhone!.trim(),
      'account_email': (accountEmail ?? '').trim().isEmpty
          ? null
          : accountEmail!.trim(),
    };
  }

  Future<List<Map<String, dynamic>>> _fetchCurrentUserOrdersRows() async {
    final currentUser = _currentUser;
    if (currentUser == null) return const [];

    final effectiveAccountUserId = _effectiveAccountUserId;
    final effectiveAccountPhone = _effectiveAccountPhone;

    if (effectiveAccountUserId != null && effectiveAccountUserId.trim().isNotEmpty) {
      try {
        final response = await supabase
            .from(_kOrdersTable)
            .select()
            .eq('account_user_id', effectiveAccountUserId)
            .order('created_at', ascending: false);

        if (response is List) {
          return response
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        }
      } catch (_) {}
    }

    try {
      final response = await supabase
          .from(_kOrdersTable)
          .select()
          .order('created_at', ascending: false);

      if (response is List) {
        final effectivePhoneKey = _normalizePhoneLookup(effectiveAccountPhone);
        return response
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((row) {
              final candidates = <String>{
                (row['account_user_id'] ?? '').toString().trim().toLowerCase(),
                _normalizePhoneLookup((row['account_phone'] ?? '').toString()),
                (row['account_email'] ?? '').toString().trim().toLowerCase(),
                (row['account_full_name'] ?? '').toString().trim().toLowerCase(),
              }..removeWhere((e) => e.isEmpty);

              final userKeys = <String>{
                (effectiveAccountUserId ?? '').trim().toLowerCase(),
                effectivePhoneKey,
                (currentUser.email ?? '').trim().toLowerCase(),
                (_linkedOwnerFullName.isNotEmpty ? _linkedOwnerFullName : _profileName())
                    .trim()
                    .toLowerCase(),
              }..removeWhere((e) => e.isEmpty);

              return candidates.any(userKeys.contains);
            })
            .toList();
      }
    } catch (_) {}

    return const [];
  }


  Future<Set<String>> _buildCurrentProductVisibilityKeys() async {
    final currentUser = _currentUser;
    final keys = <String>{};

    void add(dynamic value) {
      final text = value?.toString().trim();
      if (text == null || text.isEmpty) return;
      keys.add(text.toLowerCase());
    }

    if (currentUser != null) {
      // المنتج الخاص يعتمد على معرف المستخدم فقط حتى لا يظهر بالخطأ
      // بسبب تشابه اسم أو رقم هاتف أو إيميل.
      add(currentUser.id);

      final metadata = currentUser.userMetadata ?? <String, dynamic>{};
      add(metadata['id']);
      add(metadata['user_id']);
      add(metadata['account_user_id']);
      add(metadata['profile_id']);

      try {
        final row = await supabase
            .from(_kProfilesTable)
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
        _productRowHasStrictAssignmentField(row);

    if (!isPrivateProduct) return true;
    if (currentUserKeys.isEmpty) return false;

    // المنتج الخاص يظهر للمعرّف المحدد فقط.
    // ممنوع الاعتماد على الاسم أو الهاتف أو الإيميل هنا حتى لا يظهر عند غير صاحبه.
    return _strictProductAssignmentMatches(row, currentUserKeys);
  }

  bool _productRowIsHidden(Map<String, dynamic> row) {
    if (_asBool(row['is_hidden'])) return true;
    if (_asBool(row['hidden'])) return true;

    final status = _normalizeText(
      _firstNonEmptyString(<dynamic>[
            row['status'],
            row['product_status'],
          ]) ??
          '',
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
      if (_asBool(row[key])) return true;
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
      final value = _normalizeText(row[key]?.toString() ?? '');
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

  bool _productRowHasStrictAssignmentField(Map<String, dynamic> row) {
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
      candidates.add(_normalizeText(value));

      for (final phone in _expandProductPhoneCandidates(value)) {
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
    keys.add(_normalizeText(text));

    for (final phone in _expandProductPhoneCandidates(text)) {
      keys.add(phone);
    }
  }

  List<String> _expandProductPhoneCandidates(String value) {
    final normalized = _normalizeProductPhone(value);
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

  String _normalizeProductPhone(String value) {
    var digits = _normalizeArabicDigits(value).replaceAll(RegExp(r'[^0-9]'), '');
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

  @override
  void initState() {
    super.initState();
    _configureRizqImageMemoryCache();
    WidgetsBinding.instance.addObserver(this);
    _loadEverything();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _requestNotificationPermissionOnce();
    });
  }


  void _configureRizqImageMemoryCache() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      if (cache.maximumSize < 1800) {
        cache.maximumSize = 1800;
      }
      const targetBytes = 320 * 1024 * 1024;
      if (cache.maximumSizeBytes < targetBytes) {
        cache.maximumSizeBytes = targetBytes;
      }
    } catch (_) {}
  }


  bool _urlLooksLikePlayableVideo(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return false;

    final lower = raw.toLowerCase();
    String decoded = lower;
    try {
      decoded = Uri.decodeFull(lower);
    } catch (_) {}
    final uri = Uri.tryParse(decoded);
    final path = (uri?.path ?? decoded).toLowerCase();

    if (_isVideoExtension(_extractExtension(path))) return true;

    return RegExp(r'\.(mp4|mov|webm|mkv|m4v)(\?|#|$)')
        .hasMatch(decoded);
  }

  bool _homePrecacheLooksLikeVideo(String url) {
    return _urlLooksLikePlayableVideo(url);
  }

  String? _safeHomeImagePrecacheUrl(String? rawUrl) {
    final url = (rawUrl ?? '').trim();
    if (url.isEmpty || _homePrecacheLooksLikeVideo(url)) return null;
    return url;
  }

  void _scheduleHomeImagePrecache(List<_SupabaseProduct> visibleProducts) {
    if (!mounted || visibleProducts.isEmpty) return;

    // التسخين الزائد للصور كان يسبب لاگ بالسكرول وبفتح الصفحة.
    // نخلي التسخين خفيف ومؤجل، ونعتمد على thumbnails الفعلية المخزونة في Storage.
    const maxWarmUrls = 18;
    final urls = <String>{};

    void addUrl(String? rawUrl) {
      if (urls.length >= maxWarmUrls) return;

      final url = _safeHomeImagePrecacheUrl(rawUrl);
      if (url == null) return;

      urls.add(url);
    }

    for (final product in visibleProducts.take(18)) {
      final presentation = _buildLiveProductCardPresentation(product);

      for (final item in presentation.mediaItems.take(2)) {
        addUrl(_mediaMapDisplayUrl(item));
        if (urls.length >= maxWarmUrls) break;
      }

      if (urls.length >= maxWarmUrls) break;

      for (final url in presentation.imageUrls.take(1)) {
        addUrl(url);
        if (urls.length >= maxWarmUrls) break;
      }

      if (urls.length >= maxWarmUrls) break;
    }

    if (urls.length < maxWarmUrls) {
      for (final item in _cachedCategoryItems.take(4)) {
        addUrl(item.coverUrl);
        if (urls.length >= maxWarmUrls) break;
      }
    }

    if (urls.length < maxWarmUrls) {
      for (final item in _dashboardMedia.take(2)) {
        if (item.isVideo) continue;
        addUrl(item.mediaUrl);
        if (urls.length >= maxWarmUrls) break;
      }
    }

    if (urls.isEmpty) return;

    final fingerprint = urls.join('|');
    if (_homeImagePrecacheFingerprint == fingerprint) return;
    _homeImagePrecacheFingerprint = fingerprint;

    _homeImagePrecacheDebounceTimer?.cancel();
    _homeImagePrecacheDebounceTimer = Timer(
      const Duration(milliseconds: 520),
      () {
        if (!mounted) return;

        RizqProductImagePreloader.warmImages(urls, limit: maxWarmUrls);

        // نعمل precache لعدد قليل فقط حتى ما نضغط على الواجهة ولا النت.
        for (final rawUrl in urls.take(8)) {
          final optimizedUrl = RizqProductImagePreloader.optimizedImageUrl(rawUrl);
          if (optimizedUrl.trim().isEmpty) continue;

          unawaited(
            precacheImage(
              NetworkImage(optimizedUrl),
              context,
            ).catchError((_) {}),
          );
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) return;

    unawaited(_requestNotificationPermissionOnce());
    _scheduleVisibleProductsStockRefresh(force: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeRealtimeNotificationChannels();
    _heroMediaTimer?.cancel();
    _searchDebounceTimer?.cancel();
    _homeImagePrecacheDebounceTimer?.cancel();
    _visibleProductsStockRefreshTimer?.cancel();
    _homeProductsOrderLockTimer?.cancel();
    _heroMediaPageController.dispose();
    _homeScrollController.dispose();
    _heroMediaIndexNotifier.dispose();
    _searchFocusNode.dispose();
    _search.dispose();
    super.dispose();
  }

  void _expandSearchBar() {
    if (_isSearchExpanded) {
      _searchFocusNode.requestFocus();
      return;
    }

    setState(() => _isSearchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
    });
  }

  void _closeSearchBar({bool clearQuery = true}) {
    final hadText = _search.text.trim().isNotEmpty;
    _searchFocusNode.unfocus();

    if (clearQuery && hadText) {
      _search.clear();
      _searchDebounceTimer?.cancel();
    }

    if (!_isSearchExpanded && !(clearQuery && hadText)) return;
    if (!mounted) return;

    setState(() {
      _isSearchExpanded = false;
      if (clearQuery && hadText) {
        _activeSearchQuery = '';
      }
    });
  }

  void _toggleSearchBar() {
    if (_isSearchExpanded) {
      _closeSearchBar();
      return;
    }
    _expandSearchBar();
  }

  void _handleSearchChanged(String value) {
    final nextQuery = value.trim().toLowerCase();
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || _activeSearchQuery == nextQuery) return;
      setState(() => _activeSearchQuery = nextQuery);
    });
  }

  void _handleHomeScreenTap() {
    if (!_isSearchExpanded) return;
    _closeSearchBar();
  }

  void _scrollHomeToTop() {
    _closeSearchBar(clearQuery: false);

    if (!_homeScrollController.hasClients) return;

    final position = _homeScrollController.position;
    if (position.pixels <= position.minScrollExtent + 2) return;

    unawaited(
      _homeScrollController.animateTo(
        position.minScrollExtent,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      ).catchError((_) {}),
    );
  }

  String _homeProductsPaginationKey(List<_SupabaseProduct> products) {
    // UI-only stability:
    // لا ندخل _inventoryPresentationVersion بهذا المفتاح، لأن ضغط + يغير المتاح
    // ويزيد النسخة حتى تتحدث الكمية، لكنه لا يجب أن يرجّع pagination للبداية
    // أو يظهر زر "عرض المزيد" فجأة.
    return <String>[
      _selectedCategory.toString(),
      _activeSearchQuery,
      _productsVersion.toString(),
      products.length.toString(),
    ].join('|');
  }

  int _resolvedHomeProductsLimit({
    required String fingerprint,
    required int totalCount,
  }) {
    if (totalCount <= 0) return 0;

    if (fingerprint != _homeProductsPaginationFingerprint) {
      return math.min(_kHomeProductsInitialVisibleCount, totalCount);
    }

    return _homeVisibleProductsLimit.clamp(0, totalCount).toInt();
  }

  void _syncHomeProductsPagination({
    required String fingerprint,
    required int totalCount,
  }) {
    if (fingerprint == _homeProductsPaginationFingerprint) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || fingerprint == _homeProductsPaginationFingerprint) return;
      setState(() {
        _homeProductsPaginationFingerprint = fingerprint;
        _homeVisibleProductsLimit = math.min(
          _kHomeProductsInitialVisibleCount,
          totalCount,
        );
      });
    });
  }

  void _loadMoreHomeProducts(int totalCount) {
    if (!mounted || totalCount <= 0) return;
    if (_homeVisibleProductsLimit >= totalCount) return;

    setState(() {
      _homeVisibleProductsLimit = math.min(
        totalCount,
        _homeVisibleProductsLimit + _kHomeProductsLoadMoreCount,
      );
    });
  }

  bool _handleHomeProductsScrollNotification(
    ScrollNotification notification,
    int totalCount,
  ) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (totalCount <= _homeVisibleProductsLimit) return false;
    if (notification.metrics.extentAfter > 900) return false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMoreHomeProducts(totalCount);
    });

    return false;
  }

  Future<void> _loadBusinessSettings() async {
    double resolvedDeliveryFee = _kFixedDeliveryFeeToCustomer;

    for (final table in _kBusinessSettingsTableCandidates) {
      try {
        final row = await supabase.from(table).select().limit(1).maybeSingle();
        if (row is Map) {
          final data = Map<String, dynamic>.from(row as Map);
          final storedDeliveryFee = _asDouble(
            data['delivery_fee_to_customer'] ??
                data['delivery_fee'] ??
                data['customer_delivery_fee'],
          );
          resolvedDeliveryFee = storedDeliveryFee > 0
              ? storedDeliveryFee
              : _kFixedDeliveryFeeToCustomer;
          break;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _deliveryFee = resolvedDeliveryFee > 0
          ? resolvedDeliveryFee
          : _kFixedDeliveryFeeToCustomer;
    });
  }


  Future<void> _requestNotificationPermissionOnce({
    bool showDialogIfDenied = true,
  }) async {
    if (_isCheckingNotificationPermission) return;

    _isCheckingNotificationPermission = true;

    try {
      var status = await Permission.notification.status;
      if (status.isGranted || status.isLimited) {
        return;
      }

      if (status.isDenied || status.isRestricted) {
        status = await Permission.notification.request();

        if (status.isGranted || status.isLimited) {
          return;
        }
      }

      if (!mounted || !showDialogIfDenied) return;

      await _showNotificationPermissionRequiredDialog(status);
    } catch (_) {
    } finally {
      _isCheckingNotificationPermission = false;
    }
  }

  Future<void> _showNotificationPermissionRequiredDialog(
    PermissionStatus status,
  ) async {
    if (!mounted || _isNotificationPermissionDialogVisible) return;

    _isNotificationPermissionDialogVisible = true;

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return WillPopScope(
            onWillPop: () async => false,
            child: AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              title: const Text(
                'تفعيل الإشعارات مطلوب',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: _kAppFontFamily,
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
              content: const Text(
                'حتى توصلك إشعارات المنتجات الجديدة ورسائل الدعم أول بأول، فعّل صلاحية الإشعارات لتطبيق رزق.',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: _kAppFontFamily,
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w600,
                  height: 1.55,
                  fontSize: 13,
                ),
              ),
              actions: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () async {
                      Navigator.of(dialogContext).pop();

                      try {
                        if (status.isPermanentlyDenied || status.isRestricted) {
                          await openAppSettings();
                        } else {
                          await Permission.notification.request();
                        }
                      } catch (_) {}

                      if (!mounted) return;

                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        _requestNotificationPermissionOnce();
                      });
                    },
                    icon: const Icon(Icons.notifications_active_rounded, size: 19),
                    label: Text(
                      status.isPermanentlyDenied || status.isRestricted
                          ? 'فتح الإعدادات وتفعيل الإشعارات'
                          : 'تفعيل الإشعارات الآن',
                      style: const TextStyle(
                        fontFamily: _kAppFontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      _isNotificationPermissionDialogVisible = false;
    }
  }

  void _setupRealtimeNotificationChannels() {
    _setupUserNotificationsChannel();
    _setupProductsNotificationChannel();
    _setupSupportMessagesNotificationChannel();
  }

  void _setupUserNotificationsChannel() {
    final currentUserId = (_currentUser?.id ?? '').trim();
    final effectiveUserId = (_effectiveAccountUserId ?? '').trim();
    final realtimeKey = '$currentUserId|$effectiveUserId';

    if (realtimeKey == _userNotificationsRealtimeKey &&
        _userNotificationsChannel != null) {
      return;
    }

    final previousChannel = _userNotificationsChannel;
    if (previousChannel != null) {
      try {
        supabase.removeChannel(previousChannel);
      } catch (_) {}
    }

    _userNotificationsChannel = null;
    _userNotificationsRealtimeKey = realtimeKey;

    if (currentUserId.isEmpty && effectiveUserId.isEmpty) return;

    try {
      final channel = supabase.channel('rizq-user-notifications-${realtimeKey.hashCode}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: _kUserNotificationsTable,
          callback: (payload) {
            try {
              final row = Map<String, dynamic>.from(payload.newRecord);
              _handleIncomingUserNotification(row);
            } catch (_) {}
          },
        );

      _userNotificationsChannel = channel;
      channel.subscribe();
    } catch (_) {}
  }

  void _setupProductsNotificationChannel() {
    if (_productsNotificationChannel != null) return;

    try {
      final channel = supabase.channel('rizq-products-notifications')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: _kProductsTable,
          callback: (payload) {
            try {
              final row = Map<String, dynamic>.from(payload.newRecord);
              _handleInsertedProductNotification(row);
            } catch (_) {}
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: _kProductsTable,
          callback: (payload) {
            try {
              final row = Map<String, dynamic>.from(payload.newRecord);
              _handleUpdatedProductInventory(row);
            } catch (_) {}
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: _kProductsTable,
          callback: (payload) {
            try {
              final row = Map<String, dynamic>.from(payload.oldRecord);
              _handleDeletedProductRealtime(row);
            } catch (_) {}
          },
        );

      _productsNotificationChannel = channel;
      channel.subscribe();
    } catch (_) {}
  }

  void _setupSupportMessagesNotificationChannel() {
    final currentUserId = (_currentUser?.id ?? '').trim();
    final effectiveUserId = (_effectiveAccountUserId ?? '').trim();
    final effectivePhone = _normalizePhoneLookup(_effectiveAccountPhone);
    final realtimeKey = '$currentUserId|$effectiveUserId|$effectivePhone';

    if (realtimeKey == _supportMessagesRealtimeKey &&
        _supportMessagesNotificationChannel != null) {
      return;
    }

    final previousChannel = _supportMessagesNotificationChannel;
    if (previousChannel != null) {
      try {
        supabase.removeChannel(previousChannel);
      } catch (_) {}
    }

    _supportMessagesNotificationChannel = null;
    _supportMessagesRealtimeKey = realtimeKey;

    if (currentUserId.isEmpty && effectiveUserId.isEmpty && effectivePhone.isEmpty) {
      return;
    }

    try {
      final channel = supabase.channel('rizq-support-messages-${realtimeKey.hashCode}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: _kSupportMessagesTable,
          callback: (payload) {
            try {
              final row = Map<String, dynamic>.from(payload.newRecord);
              _handleIncomingSupportMessageNotification(row);
            } catch (_) {}
          },
        );

      _supportMessagesNotificationChannel = channel;
      channel.subscribe();
    } catch (_) {}
  }

  void _disposeRealtimeNotificationChannels() {
    final productsChannel = _productsNotificationChannel;
    if (productsChannel != null) {
      try {
        supabase.removeChannel(productsChannel);
      } catch (_) {}
    }

    final supportChannel = _supportMessagesNotificationChannel;
    if (supportChannel != null) {
      try {
        supabase.removeChannel(supportChannel);
      } catch (_) {}
    }

    final userNotificationsChannel = _userNotificationsChannel;
    if (userNotificationsChannel != null) {
      try {
        supabase.removeChannel(userNotificationsChannel);
      } catch (_) {}
    }

    _productsNotificationChannel = null;
    _supportMessagesNotificationChannel = null;
    _userNotificationsChannel = null;
    _supportMessagesRealtimeKey = null;
    _userNotificationsRealtimeKey = null;
  }

  void _handleProductsLoadedForNotifications(List<_SupabaseProduct> products) {
    if (!_productsNotificationsPrimed) {
      _knownProductIdsForNotifications
        ..clear()
        ..addAll(
          products
              .map((product) => product.id.trim())
              .where((id) => id.isNotEmpty),
        );
      _productsNotificationsPrimed = true;
      return;
    }

    for (final product in products) {
      final productId = product.id.trim();
      if (productId.isEmpty || product.isHidden) continue;
      _knownProductIdsForNotifications.add(productId);
    }
  }

  void _handleInsertedProductNotification(Map<String, dynamic> row) {
    unawaited(_handleInsertedProductNotificationSafe(row));
  }

  Future<void> _handleInsertedProductNotificationSafe(
    Map<String, dynamic> row,
  ) async {
    final visibilityKeys = await _buildCurrentProductVisibilityKeys();
    if (!_productRowVisibleForCurrentUser(row, visibilityKeys)) return;

    final product = _SupabaseProduct.fromMap(row);
    final productId = product.id.trim();

    if (productId.isEmpty || product.isHidden) return;
    if (!_knownProductIdsForNotifications.add(productId)) return;

    final isPrivateProduct = _productRowHasPrivateMarker(row) ||
        _productRowHasStrictAssignmentField(row);

    if (mounted) {
      setState(() {
        final existingIndex = _products.indexWhere((item) => item.id == productId);
        if (existingIndex < 0) {
          _products = [product, ..._products];
          if (isPrivateProduct) {
            _privateProductIds = <String>{..._privateProductIds, productId};
          }
          _markProductsCacheDirty();
        }
      });
    }
  }


  void _handleUpdatedProductInventory(Map<String, dynamic> row) {
    unawaited(_handleUpdatedProductInventorySafe(row));
  }

  Future<void> _handleUpdatedProductInventorySafe(
    Map<String, dynamic> row,
  ) async {
    final productId = _asString(row['id'] ?? row['product_id']).trim();
    if (productId.isEmpty) return;

    final visibilityKeys = await _buildCurrentProductVisibilityKeys();
    final isVisible = _productRowVisibleForCurrentUser(row, visibilityKeys);

    if (!mounted) return;

    final existingIndex = _products.indexWhere((item) => item.id == productId);

    if (!isVisible) {
      if (existingIndex < 0) return;

      setState(() {
        final updated = List<_SupabaseProduct>.from(_products)
          ..removeAt(existingIndex);
        _products = updated;
        _privateProductIds = <String>{..._privateProductIds}..remove(productId);
        _markProductsCacheDirty();
      });
      return;
    }

    final isPrivateProduct = _productRowHasPrivateMarker(row) ||
        _productRowHasStrictAssignmentField(row);

    setState(() {
      if (existingIndex >= 0) {
        final updated = List<_SupabaseProduct>.from(_products);
        updated[existingIndex] = _patchProductInventoryOnly(
          updated[existingIndex],
          row,
        );
        _products = updated;
      } else {
        _products = [_SupabaseProduct.fromMap(row), ..._products];
        _markProductsCacheDirty();
      }

      if (isPrivateProduct) {
        _privateProductIds = <String>{..._privateProductIds, productId};
      } else {
        _privateProductIds = <String>{..._privateProductIds}..remove(productId);
      }

      _markInventoryPresentationDirty();
    });
  }

  void _handleDeletedProductRealtime(Map<String, dynamic> row) {
    final productId = _asString(row['id'] ?? row['product_id']).trim();
    if (productId.isEmpty || !mounted) return;

    final existingIndex = _products.indexWhere((item) => item.id == productId);
    if (existingIndex < 0) return;

    setState(() {
      final updated = List<_SupabaseProduct>.from(_products)
        ..removeAt(existingIndex);
      _products = updated;
      _privateProductIds = <String>{..._privateProductIds}..remove(productId);
      _markProductsCacheDirty();
    });
  }

  _SupabaseProduct _patchProductInventoryOnly(
    _SupabaseProduct current,
    Map<String, dynamic> row,
  ) {
    final hasStockQty = row.containsKey('stock_qty') || row.containsKey('stockQty');
    final hasReservedQty = row.containsKey('reserved_qty') || row.containsKey('reservedQty');
    final hasAvailableQty = row.containsKey('available_qty') || row.containsKey('availableQty');
    final hasIsAvailable = row.containsKey('is_available') || row.containsKey('isAvailable');
    final hasIsHidden = row.containsKey('is_hidden') || row.containsKey('isHidden');

    final nextStockQty = hasStockQty
        ? _asInt(row['stock_qty'] ?? row['stockQty'])
        : current.stockQty;
    final nextReservedQty = hasReservedQty
        ? _asInt(row['reserved_qty'] ?? row['reservedQty'])
        : current.reservedQty;
    final nextAvailableQty = hasAvailableQty
        ? _asInt(row['available_qty'] ?? row['availableQty'])
        : math.max(0, nextStockQty - nextReservedQty);

    final nextMediaItems = _patchProductMediaInventoryOnly(
      current.mediaItems,
      row,
      stockQty: nextStockQty,
      reservedQty: nextReservedQty,
      availableQty: nextAvailableQty,
    );

    return current.copyWith(
      stockQty: nextStockQty,
      reservedQty: nextReservedQty,
      isAvailable: hasIsAvailable
          ? _asBool(row['is_available'] ?? row['isAvailable'])
          : current.isAvailable && nextAvailableQty > 0,
      isHidden: hasIsHidden
          ? _asBool(row['is_hidden'] ?? row['isHidden'])
          : current.isHidden,
      colors: row.containsKey('colors')
          ? _variantOptionsFromJson(row['colors'], isColor: true)
          : current.colors,
      sizes: row.containsKey('sizes')
          ? _variantOptionsFromJson(row['sizes'], isColor: false)
          : current.sizes,
      mediaItems: nextMediaItems,
      updatedAt: _asNullableString(row['updated_at']) ?? current.updatedAt,
    );
  }

  List<Map<String, dynamic>> _patchProductMediaInventoryOnly(
    List<Map<String, dynamic>> currentMediaItems,
    Map<String, dynamic> row, {
    required int stockQty,
    required int reservedQty,
    required int availableQty,
  }) {
    final incoming = _asResolvedMediaItems(row);
    if (incoming.isEmpty) {
      if (currentMediaItems.isEmpty) return currentMediaItems;

      return currentMediaItems.map((rawItem) {
        final item = Map<String, dynamic>.from(rawItem);
        item['stock_qty'] = stockQty;
        item['stockQty'] = stockQty;
        item['reserved_qty'] = reservedQty;
        item['reservedQty'] = reservedQty;
        item['available_qty'] = availableQty;
        item['availableQty'] = availableQty;
        item['is_available'] = availableQty > 0;
        item['isAvailable'] = availableQty > 0;
        return item;
      }).toList(growable: false);
    }

    // مهم جداً: هذا المسار مخصص لتحديث المخزون فقط.
    // لا يجوز أن يستبدل كتالوك الميديا الموجود داخل المنتج، لأن بعض تحديثات
    // المخزون المتأخرة ترجع ميديا ناقصة أو فيديو/بوستر فقط. إذا استبدلنا
    // القائمة هنا، تختفي الصور الحقيقية من كارد الصفحة الرئيسية وتظهر عبارة
    // "لا توجد صورة". لذلك نبقي currentMediaItems هو المصدر المعتمد للعرض،
    // ونحقن فقط أرقام المخزون live للعناصر التي تطابق مفاتيحها.
    if (currentMediaItems.isEmpty) {
      return incoming.map((rawIncoming) {
        final incomingItem = Map<String, dynamic>.from(rawIncoming);
        final nextStockQty = _mediaMapStockQty(incomingItem, stockQty);
        final nextReservedQty = _mediaMapReservedQty(incomingItem, reservedQty);
        final hasIncomingAvailable = incomingItem.containsKey('available_qty') ||
            incomingItem.containsKey('availableQty');
        final nextAvailableQty = hasIncomingAvailable
            ? _mediaMapAvailableQty(incomingItem)
            : math.max(0, nextStockQty - nextReservedQty);
        final nextIsAvailable = incomingItem.containsKey('is_available') ||
                incomingItem.containsKey('isAvailable')
            ? _asBool(incomingItem['is_available'] ?? incomingItem['isAvailable'])
            : nextAvailableQty > 0;

        return <String, dynamic>{
          ...incomingItem,
          'stock_qty': nextStockQty,
          'stockQty': nextStockQty,
          'reserved_qty': nextReservedQty,
          'reservedQty': nextReservedQty,
          'available_qty': nextAvailableQty,
          'availableQty': nextAvailableQty,
          'is_available': nextIsAvailable,
          'isAvailable': nextIsAvailable,
        };
      }).toList(growable: false);
    }

    final incomingByKey = <String, Map<String, dynamic>>{};

    void rememberIncomingKey(String? rawKey, Map<String, dynamic> item) {
      final key = _normalizeCartMediaKey(rawKey);
      if (key.isEmpty || incomingByKey.containsKey(key)) return;
      incomingByKey[key] = item;
    }

    for (final rawIncoming in incoming) {
      final incomingItem = Map<String, dynamic>.from(rawIncoming);
      rememberIncomingKey(
        _mediaMapInventoryKey(
          incomingItem,
          fallback: _mediaMapIdentityKey(incomingItem),
        ),
        incomingItem,
      );
      rememberIncomingKey(_mediaMapIdentityKey(incomingItem), incomingItem);
      rememberIncomingKey(_asNullableString(incomingItem['id']), incomingItem);
      rememberIncomingKey(
        _asNullableString(incomingItem['inventory_media_key']),
        incomingItem,
      );
      rememberIncomingKey(
        _asNullableString(incomingItem['inventoryMediaKey']),
        incomingItem,
      );
      rememberIncomingKey(
        _asNullableString(incomingItem['orderable_media_key']),
        incomingItem,
      );
      rememberIncomingKey(
        _asNullableString(incomingItem['orderableMediaKey']),
        incomingItem,
      );
      rememberIncomingKey(_asNullableString(incomingItem['media_code']), incomingItem);
      rememberIncomingKey(_asNullableString(incomingItem['code']), incomingItem);
      rememberIncomingKey(
        _asNullableString(incomingItem['product_code']),
        incomingItem,
      );
      rememberIncomingKey(_mediaMapDisplayUrl(incomingItem), incomingItem);
    }

    Map<String, dynamic>? findIncomingForCurrent(Map<String, dynamic> currentItem) {
      final candidates = <String?>[
        _mediaMapInventoryKey(
          currentItem,
          fallback: _mediaMapIdentityKey(currentItem),
        ),
        _mediaMapIdentityKey(currentItem),
        _asNullableString(currentItem['id']),
        _asNullableString(currentItem['inventory_media_key']),
        _asNullableString(currentItem['inventoryMediaKey']),
        _asNullableString(currentItem['orderable_media_key']),
        _asNullableString(currentItem['orderableMediaKey']),
        _asNullableString(currentItem['media_code']),
        _asNullableString(currentItem['code']),
        _asNullableString(currentItem['product_code']),
        _mediaMapDisplayUrl(currentItem),
      ];

      for (final candidate in candidates) {
        final key = _normalizeCartMediaKey(candidate);
        if (key.isEmpty) continue;
        final incomingItem = incomingByKey[key];
        if (incomingItem != null) return incomingItem;
      }

      return null;
    }

    return currentMediaItems.map((rawCurrent) {
      final currentItem = Map<String, dynamic>.from(rawCurrent);
      final incomingItem = findIncomingForCurrent(currentItem);

      // إذا تحديث المخزون لم يرجع هذا العنصر، لا نغامر بحذفه أو تبديله.
      // نخليه كما هو حتى تبقى الصور الحقيقية ظاهرة، وينتظر التحديث الكامل/refresh.
      if (incomingItem == null) return currentItem;

      final hasIncomingStock = incomingItem.containsKey('stock_qty') ||
          incomingItem.containsKey('stockQty') ||
          incomingItem.containsKey('qty') ||
          incomingItem.containsKey('quantity');
      final hasIncomingReserved = incomingItem.containsKey('reserved_qty') ||
          incomingItem.containsKey('reservedQty');
      final hasIncomingAvailable = incomingItem.containsKey('available_qty') ||
          incomingItem.containsKey('availableQty');
      final hasIncomingIsAvailable = incomingItem.containsKey('is_available') ||
          incomingItem.containsKey('isAvailable');

      final nextStockQty = hasIncomingStock
          ? _mediaMapStockQty(incomingItem, stockQty)
          : _mediaMapStockQty(currentItem, stockQty);
      final nextReservedQty = hasIncomingReserved
          ? _mediaMapReservedQty(incomingItem, reservedQty)
          : _mediaMapReservedQty(currentItem, reservedQty);
      final nextAvailableQty = hasIncomingAvailable
          ? _mediaMapAvailableQty(incomingItem)
          : (hasIncomingStock || hasIncomingReserved)
              ? math.max(0, nextStockQty - nextReservedQty)
              : _mediaMapAvailableQty(currentItem);
      final nextIsAvailable = hasIncomingIsAvailable
          ? _asBool(incomingItem['is_available'] ?? incomingItem['isAvailable'])
          : nextAvailableQty > 0;

      return <String, dynamic>{
        ...currentItem,
        'stock_qty': nextStockQty,
        'stockQty': nextStockQty,
        'reserved_qty': nextReservedQty,
        'reservedQty': nextReservedQty,
        'available_qty': nextAvailableQty,
        'availableQty': nextAvailableQty,
        'is_available': nextIsAvailable,
        'isAvailable': nextIsAvailable,
      };
    }).toList(growable: false);
  }

  bool _userNotificationIsForCurrentAccount(Map<String, dynamic> row) {
    final currentUserId = (_currentUser?.id ?? '').trim().toLowerCase();
    final effectiveUserId = (_effectiveAccountUserId ?? '').trim().toLowerCase();

    final userIds = <String>{
      currentUserId,
      effectiveUserId,
    }..removeWhere((value) => value.isEmpty);

    if (userIds.isEmpty) return false;

    final rowUserKeys = <String>{
      _notificationCleanString(row['user_id']).toLowerCase(),
      _notificationCleanString(row['account_user_id']).toLowerCase(),
      _notificationCleanString(row['receiver_user_id']).toLowerCase(),
      _notificationCleanString(row['created_by_user_id']).toLowerCase(),
    }..removeWhere((value) => value.isEmpty);

    return rowUserKeys.any(userIds.contains);
  }

  String _notificationShadeLocalReadCacheAccountKey() {
    final raw = _firstNonEmptyString(<dynamic>[
          _effectiveAccountUserId,
          _currentUser?.id,
          _currentUser?.phone,
          _currentUser?.email,
        ]) ??
        'default';

    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_\-]+'), '_');

    return cleaned.isEmpty ? 'default' : cleaned;
  }

  Future<File?> _notificationShadeLocalReadCacheFile() async {
    if (kIsWeb) return null;

    try {
      final root = await getApplicationSupportDirectory();
      final accountKey = _notificationShadeLocalReadCacheAccountKey();
      return File(
        '${root.path}${Platform.pathSeparator}rizq_notification_reads_$accountKey.json',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureLocalReadNotificationShadeKeysLoaded() {
    final currentFuture = _localReadNotificationShadeKeysFuture;
    if (currentFuture != null) return currentFuture;

    final future = () async {
      final file = await _notificationShadeLocalReadCacheFile();
      if (file == null || !await file.exists()) return;

      try {
        final raw = await file.readAsString();
        if (raw.trim().isEmpty) return;

        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _localReadNotificationShadeKeys
            ..clear()
            ..addAll(
              decoded
                  .map((item) => item.toString().trim())
                  .where((item) => item.isNotEmpty),
            );
        } else if (decoded is Map) {
          final values = decoded['keys'];
          if (values is List) {
            _localReadNotificationShadeKeys
              ..clear()
              ..addAll(
                values
                    .map((item) => item.toString().trim())
                    .where((item) => item.isNotEmpty),
              );
          }
        }
      } catch (_) {}
    }();

    _localReadNotificationShadeKeysFuture = future;
    return future;
  }

  Future<void> _saveLocalReadNotificationShadeKeys() async {
    if (kIsWeb) return;

    try {
      final file = await _notificationShadeLocalReadCacheFile();
      if (file == null) return;

      final parent = file.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }

      final keys = _localReadNotificationShadeKeys
          .where((item) => item.trim().isNotEmpty)
          .toList(growable: false);

      // حد آمن حتى لا يكبر الملف بمرور الوقت.
      final limitedKeys = keys.length <= 1500
          ? keys
          : keys.sublist(keys.length - 1500);

      if (limitedKeys.length != _localReadNotificationShadeKeys.length) {
        _localReadNotificationShadeKeys
          ..clear()
          ..addAll(limitedKeys);
      }

      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'keys': limitedKeys,
        }),
        flush: false,
      );
    } catch (_) {}
  }

  void _rememberLocalReadNotificationShadeKeys(Iterable<String> keys) {
    final cleanKeys = keys
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toSet();

    if (cleanKeys.isEmpty) return;

    var changed = false;
    for (final key in cleanKeys) {
      if (_localReadNotificationShadeKeys.add(key)) {
        changed = true;
      }
    }

    if (changed) {
      unawaited(_saveLocalReadNotificationShadeKeys());
    }
  }

  _NotificationShadeItem _applyLocalReadStateToNotificationShadeItem(
    _NotificationShadeItem item,
  ) {
    if (item.isRead) {
      _rememberLocalReadNotificationShadeKeys(<String>[item.uniqueKey]);
      return item;
    }

    if (_localReadNotificationShadeKeys.contains(item.uniqueKey)) {
      return item.copyWith(isRead: true);
    }

    return item;
  }

  _NotificationShadeItem? _buildAllowedUserNotificationItem(
    Map<String, dynamic> row, {
    bool forceRead = false,
  }) {
    if (!_userNotificationIsForCurrentAccount(row)) return null;

    final item = _NotificationShadeItem.fromUserNotification(
      row,
      forceRead: forceRead,
    );

    // إشعارات الطلبات على الموبايل تبدأ من قيد التوصيل فقط.
    // أي طلب جديد / قيد المراجعة / قيد التجهيز / جاهز للتوصيل يبقى بدون تنبيه.
    if (_isOrderRelatedNotificationShadeItem(item) &&
        !_notificationShadeIsDeliveryCompanyItem(item)) {
      return null;
    }

    return item;
  }

  void _handleIncomingUserNotification(Map<String, dynamic> row) {
    final builtItem = _buildAllowedUserNotificationItem(row, forceRead: false);
    if (builtItem == null) return;
    if (_notificationShadeItemIsLocallyDismissed(builtItem)) return;

    final item = _applyLocalReadStateToNotificationShadeItem(builtItem);

    final notificationId = _notificationCleanString(row['id']);
    if (notificationId.isNotEmpty && !_shownUserNotificationIds.add(notificationId)) {
      return;
    }

    _upsertNotificationShadeItem(item);

    final title = _firstNonEmptyString([
          row['title'],
          'رزق',
        ]) ??
        'رزق';
    final body = _firstNonEmptyString([
          row['body'],
          'لديك تحديث جديد داخل رزق.',
        ]) ??
        'لديك تحديث جديد داخل رزق.';
    final type = _notificationCleanString(row['type']).toLowerCase();

    if (type.contains('support') && mounted) {
      setState(() {
        _supportUnreadMessagesCount += 1;
      });
    }

    _showRizqMobileNotification(
      title: title,
      body: _compactNotificationText(body),
      badgeCount: type.contains('support') ? _supportUnreadMessagesCount : null,
      onTap: () => _openPageForUserNotification(row),
    );
  }

  void _openPageForUserNotification(Map<String, dynamic> row) {
    final type = _notificationCleanString(row['type']).toLowerCase();
    final orderStatus = _notificationCleanString(row['order_status']).toLowerCase();
    final data = _notificationShadeDecodeData(row['data']);
    final screen = _notificationCleanString(data['screen']).toLowerCase();

    if (screen == 'wallet' || type.startsWith('wallet_')) {
      _openWalletPage();
      return;
    }

    if (screen == 'support' || type.contains('support')) {
      _openSupportSheet();
      return;
    }

    if (screen == 'product' || screen == 'products' || type.startsWith('product_')) {
      if (!mounted) return;
      setState(() => _currentBottomIndex = 0);
      return;
    }

    if (screen == 'notifications') {
      _openNotificationsShade();
      return;
    }

    if (screen == 'tablighat' ||
        screen == 'order' ||
        screen == 'orders' ||
        screen == 'shipment' ||
        screen == 'delivery' ||
        type.startsWith('order_') ||
        type.contains('shipment') ||
        type.contains('tracking') ||
        (orderStatus.isNotEmpty &&
            orderStatus != 'general' &&
            orderStatus != 'wallet' &&
            orderStatus != 'support')) {
      _openTablighatShade();
      return;
    }

    _openNotificationsShade();
  }

  bool _supportMessageIsForCurrentAccount(Map<String, dynamic> row) {
    final currentUserId = (_currentUser?.id ?? '').trim().toLowerCase();
    final effectiveUserId = (_effectiveAccountUserId ?? '').trim().toLowerCase();
    final effectivePhone = _normalizePhoneLookup(_effectiveAccountPhone);

    final userIds = <String>{
      currentUserId,
      effectiveUserId,
    }..removeWhere((value) => value.isEmpty);

    final phoneKeys = <String>{
      effectivePhone,
    }..removeWhere((value) => value.isEmpty);

    final rowUserKeys = <String>{
      _notificationCleanString(row['receiver_user_id']).toLowerCase(),
      _notificationCleanString(row['receiverUserId']).toLowerCase(),
      _notificationCleanString(row['user_id']).toLowerCase(),
      _notificationCleanString(row['userId']).toLowerCase(),
      _notificationCleanString(row['account_user_id']).toLowerCase(),
      _notificationCleanString(row['accountUserId']).toLowerCase(),
      _notificationCleanString(row['owner_user_id']).toLowerCase(),
      _notificationCleanString(row['ownerUserId']).toLowerCase(),
    }..removeWhere((value) => value.isEmpty);

    if (rowUserKeys.any(userIds.contains)) {
      return true;
    }

    final rowPhoneKeys = <String>{
      _normalizePhoneLookup(row['receiver_phone']?.toString()),
      _normalizePhoneLookup(row['phone']?.toString()),
      _normalizePhoneLookup(row['account_phone']?.toString()),
      _normalizePhoneLookup(row['owner_phone']?.toString()),
    }..removeWhere((value) => value.isEmpty);

    return rowPhoneKeys.any(phoneKeys.contains);
  }

  bool _supportMessageWasSentByCurrentAccount(Map<String, dynamic> row) {
    final currentUserId = (_currentUser?.id ?? '').trim().toLowerCase();
    final effectiveUserId = (_effectiveAccountUserId ?? '').trim().toLowerCase();

    final senderId = _notificationCleanString(row['sender_user_id']).toLowerCase();
    final createdByUserId =
        _notificationCleanString(row['created_by_user_id']).toLowerCase();
    final senderType = _notificationCleanString(row['sender_type']).toLowerCase();

    if (senderType == 'user' || senderType == 'customer') {
      return true;
    }

    if (senderId.isNotEmpty &&
        (senderId == currentUserId || senderId == effectiveUserId)) {
      return true;
    }

    return createdByUserId.isNotEmpty &&
        (createdByUserId == currentUserId || createdByUserId == effectiveUserId);
  }

  void _handleIncomingSupportMessageNotification(Map<String, dynamic> row) {
    if (!_supportMessageIsForCurrentAccount(row)) return;
    if (_supportMessageWasSentByCurrentAccount(row)) return;

    final preview = _firstNonEmptyString([
      row['message'],
      row['content'],
      row['body'],
      row['text'],
      row['note'],
    ]);

    _upsertNotificationShadeItem(
      _applyLocalReadStateToNotificationShadeItem(
        _NotificationShadeItem.fromSupportMessage(row),
      ),
    );

    if (mounted) {
      setState(() {
        _supportUnreadMessagesCount += 1;
      });
    }

    final safePreview = (preview ?? '').trim();
    _showRizqMobileNotification(
      title: 'رسالة جديدة من الدعم',
      body: safePreview.isEmpty
          ? 'فريق رزق رد عليك. افتح الدعم وشوف آخر تحديث.'
          : _compactNotificationText(safePreview),
      badgeCount: _supportUnreadMessagesCount,
    );
  }

  Future<void> _tryShowNativeMobileNotification({
    required String title,
    required String body,
    int? badgeCount,
  }) async {
    try {
      await _kRizqNotificationChannel.invokeMethod<void>(
        'showNotification',
        <String, dynamic>{
          'title': title,
          'body': body,
          'badge': badgeCount ?? 0,
          'logoText': 'رزق',
        },
      );
    } catch (_) {}
  }

  void _showRizqMobileNotification({
    required String title,
    required String body,
    int? badgeCount,
    VoidCallback? onTap,
  }) {
    unawaited(_requestNotificationPermissionOnce());
    unawaited(
      _tryShowNativeMobileNotification(
        title: title,
        body: body,
        badgeCount: badgeCount,
      ),
    );

    if (!mounted) return;

    try {
      HapticFeedback.selectionClick();
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {}

    _showRizqTopToast(
      context,
      body,
      title: title,
      icon: Icons.notifications_active_rounded,
      badgeCount: badgeCount,
      duration: const Duration(milliseconds: 2400),
      onTap: onTap,
    );
  }

  String _notificationCleanString(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  String _compactNotificationText(String value) {
    final text = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length <= 90) return text;
    return '${text.substring(0, 90)}...';
  }

  bool _isOrderRelatedNotificationShadeItem(_NotificationShadeItem item) {
    final data = _notificationShadeDecodeData(item.raw['data']);

    final screen = _notificationCleanString(data['screen']).toLowerCase().trim();
    final type = item.type.toLowerCase().trim();

    final directOrderValues = <String>{
      _notificationCleanString(item.raw['order_id']),
      _notificationCleanString(item.raw['customer_order_id']),
      _notificationCleanString(item.raw['order_status']),
      _notificationCleanString(item.raw['courier_tracking_number']),
      _notificationCleanString(item.raw['courier_tracking_no']),
      _notificationCleanString(item.raw['tracking_number']),
      _notificationCleanString(item.raw['caseid']),
      _notificationCleanString(data['order_id']),
      _notificationCleanString(data['customer_order_id']),
      _notificationCleanString(data['order_status']),
      _notificationCleanString(data['courier_tracking_number']),
      _notificationCleanString(data['courier_tracking_no']),
      _notificationCleanString(data['tracking_number']),
      _notificationCleanString(data['caseid']),
      _notificationCleanString(data['shipment_status']),
      _notificationCleanString(data['courier_status']),
      _notificationCleanString(data['delivery_status']),
      _notificationCleanString(data['logisty_status']),
    }..removeWhere((value) => value.trim().isEmpty);

    if (directOrderValues.isNotEmpty) return true;

    if (screen == 'order' ||
        screen == 'orders' ||
        screen == 'shipment' ||
        screen == 'delivery' ||
        screen == 'tablighat') {
      return true;
    }

    if (type.startsWith('order_') ||
        type.contains('order') ||
        type.contains('shipment') ||
        type.contains('tracking') ||
        type.contains('courier') ||
        type.contains('delivery') ||
        type.contains('logisty')) {
      return true;
    }

    final searchableText = _notificationShadeNormalizeKeyword(
      <String>[
        item.title,
        item.body,
        item.type,
        ...data.values.map(_notificationCleanString),
      ].join(' '),
    );

    const orderWords = <String>[
      'طلب',
      'طلبات',
      'الطلب',
      'الشحنه',
      'الشحنة',
      'شحنه',
      'شحنة',
      'توصيل',
      'المندوب',
      'شركة التوصيل',
      'courier',
      'shipment',
      'tracking',
      'delivery',
      'order',
      'logisty',
    ];

    for (final word in orderWords) {
      if (searchableText.contains(_notificationShadeNormalizeKeyword(word))) {
        return true;
      }
    }

    return false;
  }

  bool _isTablighatShadeItem(_NotificationShadeItem item) {
    // ستارة التبليغات لازم تعرض نفس التبليغات التي تعرضها صفحة TablighatPage:
    // تبليغات شركة التوصيل فقط، بعد فلترة الحساب الحالي من _loadNotificationShadeItems.
    return _notificationShadeIsDeliveryCompanyItem(item);
  }

  String _notificationShadeNormalizeKeyword(String value) {
    return value
        .trim()
        .toLowerCase()
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  bool _notificationShadeContainsDeliveryKeyword(String text) {
    final value = _notificationShadeNormalizeKeyword(text);
    if (value.isEmpty) return false;

    const keywords = <String>[
      'قيد التوصيل',
      'تم التوصيل',
      'راجع جزئي',
      'راجع',
      'رواجع',
      'ملغي',
      'ملغى',
      'الغاء',
      'الغيت',
      'تم الالغاء',
      'مؤجل',
      'موجل',
      'تاجيل',
      'تم التاجيل',
      'delivery',
      'delivering',
      'onway',
      'on way',
      'delivered',
      'returned',
      'return',
      'partial returned',
      'partial_returned',
      'partialreturned',
      'part returned',
      'cancelled',
      'canceled',
      'cancel',
      'cncl',
      'deleted',
      'delayed',
      'delay',
      'postponed',
      'postpone',
      'deferred',
      'rescheduled',
      'shipment delayed',
    ];

    for (final keyword in keywords) {
      if (value.contains(_notificationShadeNormalizeKeyword(keyword))) {
        return true;
      }
    }

    return false;
  }

  bool _notificationShadeIsAllowedDeliveryStatus(String status) {
    final value = _notificationShadeNormalizeKeyword(status)
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    if (value.isEmpty) return false;

    const statuses = <String>{
      'delivering',
      'shipping',
      'in_transit',
      'onway',
      'on_way',
      'out_for_delivery',
      'outfordelivery',
      'in_delivery',
      'indelivery',
      'delivered',
      'delivered_change_price',
      'returned',
      'return',
      'rtn',
      'partial_returned',
      'partialreturned',
      'part_returned',
      'partial_delivered',
      'part_delivered',
      'cancelled',
      'canceled',
      'cancel',
      'cncl',
      'deleted',
      'delayed',
      'delay',
      'postponed',
      'postpone',
      'deferred',
      'rescheduled',
      'hold',
      'قيد_التوصيل',
      'قيد_الشحن',
      'بالشحن',
      'في_الطريق',
      'تم_التوصيل',
      'تم_التسليم',
      'واصل',
      'واصله',
      'راجع',
      'مرتجع',
      'راجع_جزئي',
      'واصل_جزئي',
      'ملغي',
      'ملغى',
      'الغاء',
      'مؤجل',
      'موجل',
      'تم_التاجيل',
    };

    return statuses.contains(value);
  }

  bool _notificationShadeIsDeliveryCompanyItem(_NotificationShadeItem item) {
    final data = _notificationShadeDecodeData(item.raw['data']);

    final statusCandidates = <String>{
      item.orderStatus,
      _notificationCleanString(item.raw['order_status']),
      _notificationCleanString(item.raw['status']),
      _notificationCleanString(data['order_status']),
      _notificationCleanString(data['status']),
      _notificationCleanString(data['shipment_status']),
      _notificationCleanString(data['shipmentStatus']),
      _notificationCleanString(data['courier_status']),
      _notificationCleanString(data['delivery_status']),
      _notificationCleanString(data['logisty_status']),
      _notificationCleanString(data['mapped_status']),
      _notificationCleanString(data['mappedStatus']),
    }..removeWhere((value) => value.trim().isEmpty);

    if (statusCandidates.any(_notificationShadeIsAllowedDeliveryStatus)) {
      return true;
    }

    final type = _notificationShadeNormalizeKeyword(item.type);
    final isDeliveryTyped = type.contains('shipment') ||
        type.contains('tracking') ||
        type.contains('courier') ||
        type.contains('delivery') ||
        type.contains('logisty');

    final textCandidates = <String>[
      item.title,
      item.body,
      item.type,
      item.orderStatus,
      ...data.values.map(_notificationCleanString),
    ].join(' ');

    if (_notificationShadeContainsDeliveryKeyword(textCandidates)) {
      return true;
    }

    return isDeliveryTyped && statusCandidates.any(_notificationShadeIsAllowedDeliveryStatus);
  }

  void _upsertNotificationShadeItem(_NotificationShadeItem item) {
    if (!mounted) return;

    final normalizedItem = _applyLocalReadStateToNotificationShadeItem(item);

    setState(() {
      final items = List<_NotificationShadeItem>.from(_notificationShadeItems);
      final existingIndex = items.indexWhere((entry) => entry.uniqueKey == normalizedItem.uniqueKey);

      if (existingIndex >= 0) {
        items[existingIndex] = normalizedItem;
      } else {
        items.insert(0, normalizedItem);
      }

      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _notificationShadeItems = items.take(120).toList(growable: false);
      _hasLoadedNotificationShade = true;
      _notificationShadeError = null;
    });
  }

  String _notificationShadeSafeFilterValue(Object? value) {
    final raw = _notificationCleanString(value);
    if (raw.isEmpty) return '';

    return raw
        .replaceAll(',', '')
        .replaceAll('(', '')
        .replaceAll(')', '')
        .replaceAll('"', '')
        .replaceAll("'", '');
  }

  String _notificationShadeOwnerFilter() {
    final ids = <String>{
      _notificationShadeSafeFilterValue(_currentUser?.id),
      _notificationShadeSafeFilterValue(_effectiveAccountUserId),
    }..removeWhere((value) => value.trim().isEmpty);

    if (ids.isEmpty) return '';

    final filters = <String>[];
    for (final id in ids) {
      filters.add('user_id.eq.$id');
      filters.add('account_user_id.eq.$id');
      filters.add('receiver_user_id.eq.$id');
    }

    return filters.join(',');
  }

  Future<List<Map<String, dynamic>>> _loadNotificationShadeRowsFromRpc() async {
    final response = await supabase.rpc(
      _kGetNotificationShadeItemsRpc,
      params: const <String, dynamic>{'p_limit': 200},
    );

    if (response is! List) return const <Map<String, dynamic>>[];

    return response
        .whereType<Map>()
        .map((row) => row.map((key, value) => MapEntry(key.toString(), value)))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _loadNotificationShadeRowsFallback() async {
    try {
      final ownerFilter = _notificationShadeOwnerFilter();
      final response = ownerFilter.isEmpty
          ? await supabase
              .from(_kUserNotificationsTable)
              .select()
              .order('created_at', ascending: false)
              .limit(200)
          : await supabase
              .from(_kUserNotificationsTable)
              .select()
              .or(ownerFilter)
              .order('created_at', ascending: false)
              .limit(200);

      return (response as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList(growable: false);
    } catch (_) {
      try {
        final response = await supabase
            .from(_kUserNotificationsTable)
            .select()
            .order('created_at', ascending: false)
            .limit(200);

        return (response as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList(growable: false);
      } catch (_) {
        final response = await supabase
            .from(_kUserNotificationsTable)
            .select()
            .limit(200);

        return (response as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList(growable: false);
      }
    }
  }

  bool _notificationShadeItemIsLocallyDismissed(_NotificationShadeItem item) {
    if (item.sourceTable != _kUserNotificationsTable) return false;
    return _locallyDismissedNotificationShadeIds.contains(item.id.trim());
  }

  Future<void> _loadNotificationShadeItems({
    bool forceRefresh = false,
  }) async {
    if (_isLoadingNotificationShade) return;
    if (!forceRefresh && _hasLoadedNotificationShade) return;

    final currentUserId = (_currentUser?.id ?? '').trim();
    final effectiveUserId = (_effectiveAccountUserId ?? '').trim();

    if (currentUserId.isEmpty && effectiveUserId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _notificationShadeItems = const <_NotificationShadeItem>[];
        _hasLoadedNotificationShade = true;
        _notificationShadeError = null;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingNotificationShade = true;
        _notificationShadeError = null;
      });
    }

    try {
      await _ensureLocalReadNotificationShadeKeysLoaded();

      List<Map<String, dynamic>> rows;
      try {
        // مسار خفيف: RPC واحد يرجع إشعارات الستارة جاهزة ومفلترة من السيرفر
        // بدون قراءة جدول الإخفاءات داخل Flutter وبدون فلترة ثقيلة بالواجهة.
        rows = await _loadNotificationShadeRowsFromRpc();
      } catch (_) {
        // احتياط فقط إذا لم يكن الـ RPC منشوراً بعد. بعد تشغيل SQL سيستخدم التطبيق المسار السريع.
        rows = await _loadNotificationShadeRowsFallback();
      }

      final items = rows
          .map((row) => _buildAllowedUserNotificationItem(row))
          .whereType<_NotificationShadeItem>()
          .map(_applyLocalReadStateToNotificationShadeItem)
          .where((item) => !_notificationShadeItemIsLocallyDismissed(item))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      if (!mounted) return;
      setState(() {
        _notificationShadeItems = items;
        _hasLoadedNotificationShade = true;
        _notificationShadeError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _notificationShadeError = 'تعذر تحميل الإشعارات الآن.';
        _hasLoadedNotificationShade = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingNotificationShade = false);
      }
    }
  }

  Future<void> _markNotificationShadeItemsRead(
    Iterable<_NotificationShadeItem> items,
  ) async {
    final uniqueKeys = items.map((item) => item.uniqueKey).toSet();
    if (uniqueKeys.isEmpty) return;

    _rememberLocalReadNotificationShadeKeys(uniqueKeys);

    final userNotificationIds = items
        .where((item) => item.sourceTable == _kUserNotificationsTable)
        .map((item) => item.id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);

    if (mounted) {
      setState(() {
        _notificationShadeItems = _notificationShadeItems
            .map(
              (item) => uniqueKeys.contains(item.uniqueKey)
                  ? item.copyWith(isRead: true)
                  : item,
            )
            .toList(growable: false);
      });
    }

    if (userNotificationIds.isEmpty) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();

    Future<void> tryUpdate(Map<String, dynamic> values) async {
      await supabase
          .from(_kUserNotificationsTable)
          .update(values)
          .inFilter('id', userNotificationIds);
    }

    try {
      await tryUpdate(<String, dynamic>{'is_read': true, 'read_at': nowIso});
      return;
    } catch (_) {}

    try {
      await tryUpdate(<String, dynamic>{'is_read': true});
      return;
    } catch (_) {}

    try {
      await tryUpdate(<String, dynamic>{'read_at': nowIso});
      return;
    } catch (_) {}

    try {
      await tryUpdate(<String, dynamic>{'seen_at': nowIso});
    } catch (_) {}
  }

  Future<void> _deleteNotificationShadeItem(
    _NotificationShadeItem item,
  ) async {
    final notificationId = item.id.trim();

    if (notificationId.isNotEmpty && item.sourceTable == _kUserNotificationsTable) {
      _locallyDismissedNotificationShadeIds.add(notificationId);
    }

    if (mounted) {
      setState(() {
        _notificationShadeItems = _notificationShadeItems
            .where((entry) => entry.uniqueKey != item.uniqueKey)
            .toList(growable: false);
      });
    }

    if (!item.canPersistDelete || notificationId.isEmpty) return;

    // لا ننتظر الشبكة هنا حتى لا يصير لاگ بالستارة أو الصفحة الرئيسية.
    // الإخفاء الدائم ينحفظ بالسيرفر بالخلفية، والتبليغ يبقى موجوداً في صفحة التبليغات.
    unawaited(
      supabase.rpc(
        _kDismissNotificationFromShadeRpc,
        params: <String, dynamic>{'p_notification_id': notificationId},
      ).catchError((_) => null),
    );
  }

  Future<void> _openNotificationsShade() async {
    await _openNotificationItemsShade(
      showTablighat: false,
      title: 'الإشعارات',
      allReadText: 'كل الإشعارات مقروءة',
      emptyIcon: Icons.notifications_none_rounded,
      emptyTitle: 'لا توجد إشعارات',
      emptySubtitle: 'أي إشعار جديد يوصل للتطبيق راح يظهر هنا مباشرة.',
      dismissHint: 'اسحب الإشعار يمين أو يسار للحذف',
    );
  }

  Future<void> _openTablighatShade() async {
    await _openNotificationItemsShade(
      showTablighat: true,
      title: 'التبليغات',
      allReadText: 'كل التبليغات مقروءة',
      emptyIcon: Icons.campaign_outlined,
      emptyTitle: 'لا توجد تبليغات',
      emptySubtitle: 'تحديثات الطلبات والشحنات راح تظهر هنا أول بأول.',
      dismissHint: 'اسحب التبليغ يمين أو يسار للحذف',
    );
  }

  Future<void> _openNotificationItemsShade({
    required bool showTablighat,
    required String title,
    required String allReadText,
    required IconData emptyIcon,
    required String emptyTitle,
    required String emptySubtitle,
    required String dismissHint,
  }) async {
    if (!mounted) return;

    _searchFocusNode.unfocus();

    try {
      HapticFeedback.selectionClick();
    } catch (_) {}

    List<_NotificationShadeItem> currentItems() {
      return showTablighat ? _tablighatShadeItems : _notificationOnlyShadeItems;
    }

    final visibleReadQueue = <String, _NotificationShadeItem>{};
    Timer? visibleReadDebounce;
    VoidCallback? repaintSheet;
    bool sheetOpen = true;
    bool didKickRefresh = false;

    void flushVisibleReadQueue() {
      if (visibleReadQueue.isEmpty) return;

      final itemsToMark = visibleReadQueue.values.toList(growable: false);
      visibleReadQueue.clear();

      unawaited(
        _markNotificationShadeItemsRead(itemsToMark).then((_) {
          if (!mounted || !sheetOpen) return;
          repaintSheet?.call();
        }),
      );
    }

    void queueVisibleItemAsRead(_NotificationShadeItem item) {
      if (!sheetOpen || item.isRead) return;

      final isStillDisplayed = currentItems().any(
        (entry) => entry.uniqueKey == item.uniqueKey,
      );
      if (!isStillDisplayed) return;

      visibleReadQueue[item.uniqueKey] = item;
      visibleReadDebounce?.cancel();
      visibleReadDebounce = Timer(
        const Duration(milliseconds: 320),
        flushVisibleReadQueue,
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.36),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, sheetSetState) {
            repaintSheet = () {
              if (mounted && sheetOpen) sheetSetState(() {});
            };

            Future<void> refresh() async {
              if (mounted && sheetOpen) sheetSetState(() {});
              await _loadNotificationShadeItems(forceRefresh: true);
              if (mounted && sheetOpen) sheetSetState(() {});
            }

            if (!didKickRefresh) {
              didKickRefresh = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !sheetOpen) return;
                unawaited(refresh());
              });
            }

            Future<void> dismiss(_NotificationShadeItem item) async {
              visibleReadQueue.remove(item.uniqueKey);
              await _deleteNotificationShadeItem(item);
              if (mounted && sheetOpen) sheetSetState(() {});
            }

            Future<void> tapItem(_NotificationShadeItem item) async {
              visibleReadQueue.remove(item.uniqueKey);
              await _markNotificationShadeItemsRead(<_NotificationShadeItem>[item]);
              if (mounted && sheetOpen) sheetSetState(() {});
              if (!mounted) return;

              final shouldOpenDestination = _notificationShadeShouldOpenDestination(item);
              if (!shouldOpenDestination) return;

              Navigator.of(sheetContext).pop();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                _openDestinationForNotificationShadeItem(item);
              });
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: _NotificationsShadePanel(
                title: title,
                allReadText: allReadText,
                emptyIcon: emptyIcon,
                emptyTitle: emptyTitle,
                emptySubtitle: emptySubtitle,
                dismissHint: dismissHint,
                items: currentItems(),
                isLoading: _isLoadingNotificationShade,
                error: _notificationShadeError,
                onRefresh: refresh,
                onDismiss: dismiss,
                onTapItem: tapItem,
                onItemVisible: queueVisibleItemAsRead,
              ),
            );
          },
        );
      },
    );

    sheetOpen = false;
    visibleReadDebounce?.cancel();
    flushVisibleReadQueue();
  }

  bool _notificationShadeShouldOpenDestination(_NotificationShadeItem item) {
    final type = item.type.toLowerCase().trim();
    final data = item.raw['data'] is Map
        ? Map<String, dynamic>.from(item.raw['data'] as Map)
        : <String, dynamic>{};
    final screen = _notificationCleanString(data['screen']).toLowerCase();

    return screen == 'wallet' ||
        screen == 'support' ||
        screen == 'product' ||
        screen == 'products' ||
        screen == 'orders' ||
        screen == 'order' ||
        type.startsWith('wallet_') ||
        type.contains('support') ||
        type.startsWith('product_') ||
        type.startsWith('order_') ||
        type.contains('shipment') ||
        type.contains('tracking') ||
        item.orderStatus.trim().isNotEmpty;
  }

  void _openDestinationForNotificationShadeItem(_NotificationShadeItem item) {
    final type = item.type.toLowerCase().trim();
    final data = item.raw['data'] is Map
        ? Map<String, dynamic>.from(item.raw['data'] as Map)
        : <String, dynamic>{};
    final screen = _notificationCleanString(data['screen']).toLowerCase();

    if (screen == 'wallet' || type.startsWith('wallet_')) {
      _openWalletPage();
      return;
    }

    if (screen == 'support' || type.contains('support')) {
      _openSupportSheet();
      return;
    }

    if (screen == 'product' || screen == 'products' || type.startsWith('product_')) {
      if (!mounted) return;
      setState(() => _currentBottomIndex = 0);
      return;
    }

    if (screen == 'order' ||
        screen == 'orders' ||
        screen == 'shipment' ||
        screen == 'delivery' ||
        type.startsWith('order_') ||
        type.contains('shipment') ||
        type.contains('tracking') ||
        item.orderStatus.trim().isNotEmpty) {
      _openMyOrdersPage();
    }
  }

  Future<void> _loadEverything() async {
    await _loadEmployeeAccess();
    if (!mounted) return;

    _setupRealtimeNotificationChannels();

    // Startup Priority System:
    // 1) المنتجات أولاً حتى تفتح الصفحة بسرعة.
    // 2) باقي البيانات تتحمل بالخلفية بدون تعليق الهوم.
    unawaited(_loadProducts());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_runDeferredStartupTasks());
    });
  }

  Future<void> _runDeferredStartupTasks() async {
    if (_hasStartedDeferredStartupTasks) return;
    _hasStartedDeferredStartupTasks = true;

    await Future<void>.delayed(_kStartupPriorityFirstGap);
    if (!mounted) return;
    unawaited(_loadCategories());
    unawaited(_loadBusinessSettings());

    await Future<void>.delayed(_kStartupPrioritySecondGap);
    if (!mounted) return;
    unawaited(_loadDashboardMedia());

    await Future<void>.delayed(_kStartupPriorityLazyGap);
    if (!mounted) return;
    unawaited(_loadOrders());
    unawaited(_loadNotificationShadeItems(forceRefresh: true));
  }

  void _markProductsCacheDirty() {
    _productsVersion++;
    _quickOrderProductsCache = null;
    _homeProductsStableOrderKey = '';
    _homeProductsStableOrderIds = const <String>[];
    _homeCardMediaStableOrderKeys.clear();
    _refreshDerivedProductCaches();
  }

  void _markInventoryPresentationDirty() {
    _inventoryPresentationVersion++;
    _quickOrderProductsCache = null;
  }

  void _refreshDerivedProductCaches() {
    final activeDbCategories = _dbCategories.where((e) => e.isActive).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (activeDbCategories.isNotEmpty) {
      final categoryTitles = activeDbCategories
          .map((e) => e.title.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);

      _cachedCategories = <String>['الكل', ...categoryTitles];
      _cachedCategoryItems = activeDbCategories
          .map(
            (e) => _CategoryCardData(
              title: e.title,
              coverUrl: e.coverUrl,
            ),
          )
          .toList(growable: false);
    } else {
      final uniqueCategories = _products
          .map((e) => e.category.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

      _cachedCategories = <String>['الكل', ...uniqueCategories];
      _cachedCategoryItems = uniqueCategories
          .map(
            (e) => _CategoryCardData(
              title: e,
              coverUrl: null,
            ),
          )
          .toList(growable: false);
    }

    final counts = <String, int>{};
    for (final product in _products) {
      final key = product.category.trim().toLowerCase();
      if (key.isEmpty) continue;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    _cachedCategoryProductCounts = counts;

    final searchText = <String, String>{};
    for (final product in _products) {
      searchText[product.id] = <String>[
        product.title,
        product.sku,
        product.category,
        product.brand ?? '',
        product.description,
        product.material ?? '',
        product.source ?? '',
        product.productCode ?? '',
        product.offerTitle ?? '',
        product.offerSubtitle ?? '',
        product.offerBadge ?? '',
        product.challengeTitle ?? '',
        product.challengeText ?? '',
        product.discountLabel ?? '',
        product.searchText,
        ...product.searchAliases,
        ...product.imageFingerprints,
      ].join(' ').toLowerCase();
    }
    _cachedProductSearchText = searchText;
  }

  Future<void> _loadCategories() async {
    try {
      setState(() => _isLoadingCategories = true);

      final response = await supabase
          .from(_kCategoriesTable)
          .select()
          .order('sort_order', ascending: true)
          .order('created_at', ascending: false);

      final rows = (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      if (!mounted) return;

      setState(() {
        _dbCategories = rows.map(_SupabaseCategory.fromMap).toList();
        _markProductsCacheDirty();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _dbCategories = [];
        _markProductsCacheDirty();
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingCategories = false);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _fetchFullProductsRows() async {
    try {
      final response = await supabase.rpc(
        'get_visible_products_for_current_user',
        params: const <String, dynamic>{
          'p_limit': 2000,
          'p_offset': 0,
        },
      );

      return (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      final response = await supabase.from(_kProductsTable).select();

      return (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
  }

  Future<List<Map<String, dynamic>>> _fetchFastProductsRows() async {
    final response = await supabase
        .from(_kProductsFastCardsView)
        .select()
        .order('updated_at', ascending: false)
        .limit(2000);

    final rows = (response as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    if (!_fastProductRowsAreVisibilitySafe(rows)) {
      throw StateError('products_fast_cards_view is missing visibility safety fields');
    }

    return rows.map(_normalizeFastProductCardRow).toList(growable: false);
  }

  bool _fastProductRowsAreVisibilitySafe(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return true;

    if (rows.any((row) => row.containsKey('_fast_visibility_safe'))) {
      return true;
    }

    const visibilitySafetyKeys = <String>[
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
      'visibility',
      'product_visibility',
      'product_type',
      'audience',
      'scope',
      'show_type',
      'access_type',
      'target_type',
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

    return rows.any(
      (row) => visibilitySafetyKeys.any(row.containsKey),
    );
  }

  Map<String, dynamic> _normalizeFastProductCardRow(Map<String, dynamic> raw) {
    final row = Map<String, dynamic>.from(raw);

    final coverUrl = _firstNonEmptyString(<dynamic>[
      row['cover_image_url'],
      row['coverImageUrl'],
      row['thumbnail_url'],
      row['thumbnailUrl'],
      row['image_url'],
      row['imageUrl'],
      row['poster_url'],
      row['posterUrl'],
    ]);

    final productId = _asString(row['id'] ?? row['product_id']).trim();
    final productCode = _asResolvedProductCode(row);
    final stockQty = _asInt(row['stock_qty']);
    final reservedQty = _asInt(row['reserved_qty']);
    final availableQty = row.containsKey('available_qty') || row.containsKey('availableQty')
        ? _asInt(row['available_qty'] ?? row['availableQty'])
        : math.max(0, stockQty - reservedQty);

    row.putIfAbsent('description', () => '');
    row.putIfAbsent('colors', () => const <dynamic>[]);
    row.putIfAbsent('sizes', () => const <dynamic>[]);
    row.putIfAbsent('search_aliases', () => const <dynamic>[]);
    row.putIfAbsent('image_fingerprints', () => const <dynamic>[]);
    row.putIfAbsent('offer_enabled', () => false);
    row.putIfAbsent('challenge_enabled', () => false);
    row.putIfAbsent('reserved_qty', () => reservedQty);
    row.putIfAbsent('available_qty', () => availableQty);
    row.putIfAbsent('is_available', () => availableQty > 0);

    row.putIfAbsent(
      'search_text',
      () => <dynamic>[
        row['title'],
        row['product_code'],
        row['sku'],
        row['category'],
        row['brand'],
      ]
          .map((value) => value?.toString().trim() ?? '')
          .where((value) => value.isNotEmpty)
          .join(' '),
    );

    if (coverUrl != null && coverUrl.trim().isNotEmpty) {
      final safeCoverUrl = coverUrl.trim();
      if (_urlLooksLikePlayableVideo(safeCoverUrl)) {
        return row;
      }
      row.putIfAbsent('image_url', () => safeCoverUrl);
      row.putIfAbsent('thumbnail_url', () => safeCoverUrl);
      row.putIfAbsent('image_urls', () => <String>[safeCoverUrl]);
      row.putIfAbsent(
        'media_items',
        () => <Map<String, dynamic>>[
          <String, dynamic>{
            'id': productId.isEmpty ? '${safeCoverUrl.hashCode}_fast_cover' : '${productId}_fast_cover',
            'media_url': safeCoverUrl,
            'mediaUrl': safeCoverUrl,
            'image_url': safeCoverUrl,
            'imageUrl': safeCoverUrl,
            'thumbnail_url': safeCoverUrl,
            'thumbnailUrl': safeCoverUrl,
            'preview_url': safeCoverUrl,
            'previewUrl': safeCoverUrl,
            'poster_url': safeCoverUrl,
            'posterUrl': safeCoverUrl,
            'url': safeCoverUrl,
            'is_video': false,
            'isVideo': false,
            'media_code': productCode,
            'product_code': productCode,
            'stock_qty': availableQty,
            'stockQty': availableQty,
            'reserved_qty': 0,
            'reservedQty': 0,
            'available_qty': availableQty,
            'availableQty': availableQty,
            'is_available': availableQty > 0,
            'isAvailable': availableQty > 0,
            'is_fast_cover': true,
          },
        ],
      );
    }

    return row;
  }

  Future<void> _applyLoadedProductRows(
    List<Map<String, dynamic>> rows, {
    required bool stopLoading,
  }) async {
    rows.sort((a, b) => _bestProductDate(b).compareTo(_bestProductDate(a)));

    final visibilityKeys = await _buildCurrentProductVisibilityKeys();
    final visibleRows = rows
        .where((row) => _productRowVisibleForCurrentUser(row, visibilityKeys))
        .toList(growable: false);

    final privateProductIds = visibleRows
        .where(
          (row) =>
              _productRowHasPrivateMarker(row) ||
              _productRowHasStrictAssignmentField(row),
        )
        .map((row) => _asString(row['id'] ?? row['product_id']).trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    final products = visibleRows
        .map(_SupabaseProduct.fromMap)
        .where((product) => !product.isHidden)
        .toList(growable: false);

    _handleProductsLoadedForNotifications(products);

    if (!mounted) return;
    setState(() {
      _products = products;
      _privateProductIds = privateProductIds;
      if (stopLoading) {
        _isLoadingProducts = false;
      }
      _markProductsCacheDirty();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final visibleProducts = _filteredProducts();
      _scheduleHomeImagePrecache(visibleProducts);
      _scheduleVisibleProductsStockRefresh();
    });
  }

  bool _productLooksFullyHydrated(_SupabaseProduct product) {
    return product.mediaItems.isNotEmpty ||
        product.colors.isNotEmpty ||
        product.sizes.isNotEmpty ||
        product.description.trim().isNotEmpty ||
        (product.material ?? '').trim().isNotEmpty ||
        (product.source ?? '').trim().isNotEmpty ||
        product.imageFingerprints.isNotEmpty;
  }

  Future<_SupabaseProduct> _loadFullProductById(_SupabaseProduct fallback) async {
    final id = fallback.id.trim();
    if (id.isEmpty || _productLooksFullyHydrated(fallback)) return fallback;

    try {
      final response = await supabase
          .from(_kProductsTable)
          .select()
          .eq('id', id)
          .maybeSingle();

      if (response is Map) {
        final row = Map<String, dynamic>.from(response as Map);
        final visibilityKeys = await _buildCurrentProductVisibilityKeys();
        if (!_productRowVisibleForCurrentUser(row, visibilityKeys)) {
          return fallback;
        }

        final fullProduct = _SupabaseProduct.fromMap(row);
        if (!mounted) return fullProduct;

        setState(() {
          final index = _products.indexWhere((item) => item.id == fullProduct.id);
          if (index >= 0) {
            final updated = List<_SupabaseProduct>.from(_products);
            updated[index] = fullProduct;
            _products = updated;
            if (_productRowHasPrivateMarker(row) ||
                _productRowHasStrictAssignmentField(row)) {
              _privateProductIds = <String>{..._privateProductIds, fullProduct.id};
            }
            _markProductsCacheDirty();
          }
        });

        return fullProduct;
      }
    } catch (_) {}

    return fallback;
  }

  Future<void> _hydrateProductsFullDataInBackground() async {
    try {
      final rows = await _fetchFullProductsRows();
      if (!mounted || rows.isEmpty) return;
      await _applyLoadedProductRows(rows, stopLoading: false);
    } catch (_) {}
  }


  String _productsLocalCacheOwnerKey() {
    final key = _firstNonEmptyString(<dynamic>[
          _effectiveAccountUserId,
          _currentUser?.id,
          _currentUser?.phone,
          _currentUser?.email,
        ]) ??
        'guest';

    final safe = key.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return safe.isEmpty ? 'guest' : safe;
  }

  Future<File> _productsLocalCacheFile() async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/rizq_local_first_cache');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    return File(
      '${directory.path}/figer_products_${_productsLocalCacheOwnerKey()}.json',
    );
  }

  Map<String, dynamic> _compactLocalProductCacheRow(Map<String, dynamic> raw) {
    final normalized = _normalizeFastProductCardRow(raw);
    final coverUrl = _firstNonEmptyString(<dynamic>[
      normalized['cover_image_url'],
      normalized['thumbnail_url'],
      normalized['image_url'],
      normalized['poster_url'],
      normalized['imageUrl'],
      normalized['url'],
    ]);

    final keysToKeep = <String>{
      'id',
      'product_id',
      'title',
      'product_code',
      'sku',
      'category',
      'brand',
      'sale_price',
      'purchase_price',
      'wholesale_price',
      'min_price',
      'old_price',
      'stock_qty',
      'reserved_qty',
      'available_qty',
      'is_available',
      'is_featured',
      'is_new',
      'has_discount',
      'is_hidden',
      'discount_percent',
      'discount_label',
      'cover_image_url',
      'thumbnail_url',
      'image_url',
      'image_urls',
      'media_items',
      'added_date',
      'created_at',
      'updated_at',
      'offer_enabled',
      'offer_title',
      'offer_subtitle',
      'offer_badge',
      'challenge_enabled',
      'challenge_title',
      'challenge_text',
      'material',
      'source',
      'search_text',
      'search_aliases',
      'image_fingerprints',
      '_fast_visibility_safe',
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
      'visibility',
      'product_visibility',
      'product_type',
      'audience',
      'scope',
      'show_type',
      'access_type',
      'target_type',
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
      'private_settings',
      'visibility_settings',
      'target_settings',
      'assignment',
      'assignments',
      'access',
      'access_rules',
      'permissions',
      'metadata',
    };

    final compact = <String, dynamic>{};
    for (final key in keysToKeep) {
      if (!normalized.containsKey(key)) continue;
      final value = normalized[key];
      if (value == null) continue;
      compact[key] = value;
    }

    final productId = _asString(normalized['id'] ?? normalized['product_id']).trim();
    final productCode = _asResolvedProductCode(normalized);
    final stockQty = _asInt(normalized['stock_qty']);
    final reservedQty = _asInt(normalized['reserved_qty']);
    final availableQty = _asInt(normalized['available_qty']);

    if (coverUrl != null && coverUrl.trim().isNotEmpty) {
      final safeCoverUrl = coverUrl.trim();
      compact['cover_image_url'] = safeCoverUrl;
      compact['thumbnail_url'] = safeCoverUrl;
      compact['image_url'] = safeCoverUrl;
      compact['image_urls'] = <String>[safeCoverUrl];
      compact['media_items'] = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': productId.isEmpty
              ? '${safeCoverUrl.hashCode}_local_cover'
              : '${productId}_local_cover',
          'media_url': safeCoverUrl,
          'image_url': safeCoverUrl,
          'thumbnail_url': safeCoverUrl,
          'poster_url': safeCoverUrl,
          'url': safeCoverUrl,
          'is_video': false,
          'media_code': productCode,
          'product_code': productCode,
          'stock_qty': stockQty,
          'reserved_qty': reservedQty,
          'available_qty': availableQty,
          'is_available': availableQty > 0,
          'is_local_fast_cover': true,
        },
      ];
    } else {
      compact.remove('media_items');
      compact.remove('image_urls');
    }

    compact['_fast_visibility_safe'] = true;
    return compact;
  }

  Future<List<Map<String, dynamic>>> _loadProductsRowsFromLocalFirstCache() async {
    try {
      final file = await _productsLocalCacheFile();
      if (!await file.exists()) return const <Map<String, dynamic>>[];

      final text = await file.readAsString();
      if (text.trim().isEmpty) return const <Map<String, dynamic>>[];

      final decoded = jsonDecode(text);
      final Map<String, dynamic> payload;
      if (decoded is Map) {
        payload = decoded.map((key, value) => MapEntry(key.toString(), value));
      } else if (decoded is List) {
        payload = <String, dynamic>{
          'rows': decoded,
          'owner_key': _productsLocalCacheOwnerKey(),
          'version': _kProductsLocalCacheVersion,
        };
      } else {
        return const <Map<String, dynamic>>[];
      }

      final ownerKey = _asString(payload['owner_key']);
      if (ownerKey.isNotEmpty && ownerKey != _productsLocalCacheOwnerKey()) {
        return const <Map<String, dynamic>>[];
      }

      final rowsValue = payload['rows'];
      if (rowsValue is! List) return const <Map<String, dynamic>>[];

      final rows = rowsValue
          .whereType<Map>()
          .map((item) => item.map((key, value) => MapEntry(key.toString(), value)))
          .map(_normalizeFastProductCardRow)
          .toList(growable: false);

      if (!_fastProductRowsAreVisibilitySafe(rows)) {
        return const <Map<String, dynamic>>[];
      }

      return rows;
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  Future<void> _saveProductsRowsToLocalFirstCache(
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return;

    try {
      final compactRows = rows
          .take(_kProductsLocalCacheMaxRows)
          .map(_compactLocalProductCacheRow)
          .toList(growable: false);

      if (compactRows.isEmpty) return;

      final file = await _productsLocalCacheFile();
      final payload = <String, dynamic>{
        'version': _kProductsLocalCacheVersion,
        'owner_key': _productsLocalCacheOwnerKey(),
        'saved_at': DateTime.now().toIso8601String(),
        'rows': compactRows,
      };

      final tempFile = File('${file.path}.tmp');
      await tempFile.writeAsString(jsonEncode(payload), flush: false);

      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }

      await tempFile.rename(file.path);
    } catch (_) {}
  }

  Future<void> _loadProducts() async {
    try {
      setState(() {
        _isLoadingProducts = true;
        _productsError = null;
      });

      // لا نعرض بيانات local/fast أولاً حتى لا تظهر الكاردات بترتيب مؤقت
      // ثم تعيد ترتيب نفسها بعد اكتمال media_items والكميات الحقيقية.
      // أول ظهور للمنتجات يكون من البيانات الكاملة فقط.
      try {
        final fullRows = await _fetchFullProductsRows();
        await _applyLoadedProductRows(fullRows, stopLoading: true);
        unawaited(_saveProductsRowsToLocalFirstCache(fullRows));
      } catch (fullError) {
        // هذا fallback فقط عند فشل التحميل الكامل، وليس مرحلة عرض أولى.
        // لذلك لا يوجد hydrate لاحق يبدل ترتيب الكاردات أمام المستخدم.
        final localRows = await _loadProductsRowsFromLocalFirstCache();
        if (localRows.isNotEmpty) {
          await _applyLoadedProductRows(localRows, stopLoading: true);
          return;
        }

        try {
          final fastRows = await _fetchFastProductsRows();
          await _applyLoadedProductRows(fastRows, stopLoading: true);
          unawaited(_saveProductsRowsToLocalFirstCache(fastRows));
          return;
        } catch (_) {
          throw fullError;
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _productsError = e.toString();
        _products = const <_SupabaseProduct>[];
        _privateProductIds = <String>{};
        _markProductsCacheDirty();
      });
    } finally {
      if (mounted && _isLoadingProducts) {
        setState(() {
          _isLoadingProducts = false;
        });
      }
    }
  }


  void _scheduleVisibleProductsStockRefresh({bool force = false}) {
    if (!mounted || _products.isEmpty) return;

    final ids = _products
        .map((product) => product.id.trim())
        .where((id) => id.isNotEmpty)
        .take(500)
        .toList(growable: false);
    if (ids.isEmpty) return;

    final signature = ids.join('|');
    if (!force && signature == _lastVisibleProductsStockRefreshSignature) return;

    _lastVisibleProductsStockRefreshSignature = signature;
    _visibleProductsStockRefreshTimer?.cancel();
    _visibleProductsStockRefreshTimer = Timer(
      force ? Duration.zero : _kVisibleProductsStockRefreshCooldown,
      () {
        unawaited(_refreshVisibleProductsStockOnly(ids));
      },
    );
  }

  Future<void> _refreshVisibleProductsStockOnly(List<String> productIds) async {
    if (_isRefreshingVisibleProductsStock) {
      _hasPendingVisibleProductsStockRefresh = true;
      return;
    }

    final ids = productIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return;

    _isRefreshingVisibleProductsStock = true;

    try {
      final response = await supabase
          .from(_kProductsTable)
          .select('id, stock_qty, reserved_qty, available_qty, is_available, is_hidden, updated_at, media_items, colors, sizes')
          .inFilter('id', ids);

      final rows = (response as List)
          .whereType<Map>()
          .map((item) => item.map((key, value) => MapEntry(key.toString(), value)))
          .toList(growable: false);

      if (!mounted || rows.isEmpty) return;

      final visibilityKeys = await _buildCurrentProductVisibilityKeys();
      if (!mounted) return;

      setState(() {
        var changed = false;
        final updatedProducts = List<_SupabaseProduct>.from(_products);

        for (final row in rows) {
          final productId = _asString(row['id'] ?? row['product_id']).trim();
          if (productId.isEmpty) continue;

          final index = updatedProducts.indexWhere((item) => item.id == productId);
          if (index < 0) continue;

          if (!_productRowVisibleForCurrentUser(row, visibilityKeys)) {
            updatedProducts.removeAt(index);
            _privateProductIds = <String>{..._privateProductIds}..remove(productId);
            changed = true;
            continue;
          }

          updatedProducts[index] = _patchProductInventoryOnly(
            updatedProducts[index],
            row,
          );
          changed = true;
        }

        if (!changed) return;
        _products = updatedProducts;
        _markInventoryPresentationDirty();
      });
    } catch (_) {
    } finally {
      _isRefreshingVisibleProductsStock = false;
      if (_hasPendingVisibleProductsStockRefresh) {
        _hasPendingVisibleProductsStockRefresh = false;
        _scheduleVisibleProductsStockRefresh(force: true);
      }
    }
  }

  Future<void> _loadOrders() async {
    try {
      setState(() => _isLoadingOrders = true);

      final rows = await _fetchCurrentUserOrdersRows();

      if (!mounted) return;
      setState(() {
        _orders = rows.map(_OrderSnapshot.fromMap).toList();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _orders = [];
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingOrders = false);
      }
    }
  }

  Future<void> _loadDashboardMedia() async {
    try {
      setState(() => _isLoadingDashboardMedia = true);

      final response = await supabase
          .from(_kDashboardMediaTable)
          .select()
          .order('created_at', ascending: false);

      final rows = (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final items = await Future.wait(
        rows.map(_dashboardMediaItemFromRow),
      );

      final visibleItems = items
          .where((e) => e.mediaUrl.trim().isNotEmpty)
          .toList(growable: false);

      if (!mounted) return;

      setState(() {
        _dashboardMedia = visibleItems;
        if (_dashboardMedia.isEmpty) {
          _heroMediaIndex = 0;
        } else if (_heroMediaIndex >= _dashboardMedia.length) {
          _heroMediaIndex = _dashboardMedia.length - 1;
        }
      });
      if (_heroMediaIndexNotifier.value != _heroMediaIndex) {
        _heroMediaIndexNotifier.value = _heroMediaIndex;
      }

      _syncDashboardMediaAutoFlip();
      _jumpToHeroPage();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _dashboardMedia = [];
        _heroMediaIndex = 0;
      });
      if (_heroMediaIndexNotifier.value != 0) {
        _heroMediaIndexNotifier.value = 0;
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingDashboardMedia = false);
      }
    }
  }

  Future<_DashboardMediaItem> _dashboardMediaItemFromRow(
    Map<String, dynamic> row,
  ) async {
    final item = _DashboardMediaItem.fromMap(row);
    final resolvedUrl = await _resolveDashboardMediaUrl(
      storagePath: item.storagePath,
      fallbackUrl: item.mediaUrl,
    );

    return item.copyWith(
      mediaUrl: resolvedUrl ?? '',
    );
  }

  Future<String?> _resolveDashboardMediaUrl({
    required String? storagePath,
    required String? fallbackUrl,
  }) async {
    if (storagePath != null && storagePath.trim().isNotEmpty) {
      try {
        return await supabase.storage
            .from(_kDashboardMediaBucket)
            .createSignedUrl(storagePath, 60 * 60 * 24 * 7);
      } catch (_) {
        try {
          return supabase.storage
              .from(_kDashboardMediaBucket)
              .getPublicUrl(storagePath);
        } catch (_) {}
      }
    }

    if (fallbackUrl != null && fallbackUrl.trim().isNotEmpty) {
      return fallbackUrl;
    }

    return null;
  }

  void _syncDashboardMediaAutoFlip() {
    _heroMediaTimer?.cancel();

    if (_dashboardMedia.length <= 1) return;

    _heroMediaTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted ||
          !_heroMediaPageController.hasClients ||
          _dashboardMedia.length <= 1) {
        return;
      }

      final next = (_heroMediaIndex + 1) % _dashboardMedia.length;
      _heroMediaPageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOut,
      );
    });
  }

  void _jumpToHeroPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_heroMediaPageController.hasClients || _dashboardMedia.isEmpty) {
        return;
      }
      _heroMediaPageController.jumpToPage(_heroMediaIndex);
    });
  }

  void _setHeroMediaIndex(int index) {
    if (_heroMediaIndex == index) return;
    _heroMediaIndex = index;
    if (_heroMediaIndexNotifier.value != index) {
      _heroMediaIndexNotifier.value = index;
    }
  }

  List<String> get categories => _cachedCategories;

  List<_CategoryCardData> get _categoriesItems => _cachedCategoryItems;

  List<_CategoryCardData> get _featuredCategoriesItems {
    final items = _categoriesItems;
    if (items.length <= 3) return items;
    return items.take(3).toList(growable: false);
  }

  int _categoryProductsCount(String categoryTitle) {
    final normalized = categoryTitle.trim().toLowerCase();
    if (normalized.isEmpty) return 0;

    return _cachedCategoryProductCounts[normalized] ?? 0;
  }

  String _categorySubtitle(String categoryTitle) {
    final text = categoryTitle.trim().toLowerCase();
    if (text.contains('ملابس') || text.contains('fashion') || text.contains('dress')) {
      return 'مختارات مرتبة بعناية';
    }
    if (text.contains('عطر') || text.contains('perfume')) {
      return 'اختيارات أنيقة وواضحة';
    }
    if (text.contains('إلكترون') || text.contains('tech') || text.contains('phone')) {
      return 'منتجات عملية ومحدّثة';
    }
    if (text.contains('منزل') || text.contains('home') || text.contains('kitchen')) {
      return 'كل ما تحتاجه للبيت';
    }
    if (text.contains('أطفال') || text.contains('baby') || text.contains('kids')) {
      return 'اختيارات مريحة للصغار';
    }
    if (text.contains('جمال') || text.contains('beauty') || text.contains('makeup')) {
      return 'تفاصيل ناعمة كل يوم';
    }
    return 'تصفح مختارات هذا القسم';
  }

  List<_SupabaseProduct> _filteredProducts() {
    final q = _activeSearchQuery;
    final currentCategories = categories;
    final hasCategoryFilter =
        _selectedCategory != 0 && _selectedCategory < currentCategories.length;
    final selectedCategoryName =
        hasCategoryFilter ? currentCategories[_selectedCategory] : null;

    if (!hasCategoryFilter && q.isEmpty) {
      return _applyStableHomeProductsOrderIfNeeded(
        _sortProductsByHomeTotalQty(_products),
      );
    }

    final results = <_SupabaseProduct>[];

    for (final product in _products) {
      if (selectedCategoryName != null &&
          product.category.trim() != selectedCategoryName) {
        continue;
      }

      if (q.isNotEmpty &&
          !(_cachedProductSearchText[product.id] ?? '').contains(q)) {
        continue;
      }

      results.add(product);
    }

    return _applyStableHomeProductsOrderIfNeeded(
      _sortProductsByHomeTotalQty(results),
    );
  }

  String _homeProductsStableViewKey() {
    return <String>[
      _selectedCategory.toString(),
      _activeSearchQuery,
      _productsVersion.toString(),
    ].join('|');
  }

  void _captureHomeProductsStableOrder(
    List<_SupabaseProduct> products, {
    required String viewKey,
  }) {
    final ids = products
        .map((product) => product.id.trim())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);

    _homeProductsStableOrderKey = viewKey;
    _homeProductsStableOrderIds = ids;
  }

  List<_SupabaseProduct> _applyStableHomeProductsOrderIfNeeded(
    List<_SupabaseProduct> products,
  ) {
    final viewKey = _homeProductsStableViewKey();

    // أول build بعد فتح الصفحة / تغيير القسم / البحث / إعادة تحميل المنتجات:
    // ناخذ snapshot للترتيب المرتب أصلاً حسب الكمية. بعدها أي تغيير مخزون/سلة
    // يحدث الأرقام فقط ولا يعيد ترتيب الكاردات.
    if (_homeProductsStableOrderKey != viewKey) {
      _captureHomeProductsStableOrder(products, viewKey: viewKey);
      return products;
    }

    if (_homeProductsStableOrderIds.isEmpty || products.length <= 1) {
      if (_homeProductsStableOrderIds.isEmpty && products.isNotEmpty) {
        _captureHomeProductsStableOrder(products, viewKey: viewKey);
      }
      return products;
    }

    final stableIndexById = <String, int>{};
    for (var index = 0; index < _homeProductsStableOrderIds.length; index++) {
      final id = _homeProductsStableOrderIds[index].trim();
      if (id.isEmpty || stableIndexById.containsKey(id)) continue;
      stableIndexById[id] = index;
    }

    if (stableIndexById.isEmpty) return products;

    final lockedProducts = <MapEntry<int, _SupabaseProduct>>[];
    final newProducts = <_SupabaseProduct>[];

    for (final product in products) {
      final id = product.id.trim();
      final stableIndex = stableIndexById[id];
      if (stableIndex == null) {
        newProducts.add(product);
      } else {
        lockedProducts.add(MapEntry(stableIndex, product));
      }
    }

    if (lockedProducts.isEmpty) return products;

    lockedProducts.sort((a, b) => a.key.compareTo(b.key));

    return <_SupabaseProduct>[
      ...lockedProducts.map((entry) => entry.value),
      ...newProducts,
    ];
  }

  void _lockHomeProductsOrderDuringAdd() {
    // صار lock حقيقي إلى أن يتغير viewKey عبر refresh/reload/search/category.
    // لا نستخدم Timer حتى لا يرجع الترتيب يتغير بعد ثواني من ضغط +.
    _captureHomeProductsStableOrder(
      _filteredProducts(),
      viewKey: _homeProductsStableViewKey(),
    );
  }

  List<_SupabaseProduct> _sortProductsByHomeTotalQty(
    List<_SupabaseProduct> products,
  ) {
    final indexed = <MapEntry<int, _SupabaseProduct>>[];

    for (int index = 0; index < products.length; index++) {
      indexed.add(MapEntry(index, products[index]));
    }

    indexed.sort((a, b) {
      final qtyCompare = _homeProductTotalAvailableQty(b.value)
          .compareTo(_homeProductTotalAvailableQty(a.value));
      if (qtyCompare != 0) return qtyCompare;

      return a.key.compareTo(b.key);
    });

    return indexed.map((entry) => entry.value).toList(growable: false);
  }

  int _homeProductTotalAvailableQty(_SupabaseProduct product) {
    final liveDetails = _mapToDetails(product);
    final rawMediaItems = liveDetails.mediaItems
        .map((raw) => Map<String, dynamic>.from(raw))
        .where((item) {
          final displayUrl = (_mediaMapDisplayUrl(item) ?? '').trim();
          final rawUrl = (_mediaMapRawFileUrl(item) ?? '').trim();
          return displayUrl.isNotEmpty || rawUrl.isNotEmpty;
        })
        .toList(growable: false);

    if (rawMediaItems.isNotEmpty) {
      final countedKeys = <String>{};
      var total = 0;

      for (final item in rawMediaItems) {
        final stockSource = _mediaMapStockSource(rawMediaItems, item);
        final key = _normalizeCartMediaKey(
          _mediaMapInventoryKey(
                stockSource,
                fallback: _mediaMapIdentityKey(stockSource),
              ) ??
              _mediaMapIdentityKey(stockSource),
        );

        if (key.isEmpty || !countedKeys.add(key)) continue;

        total += _mediaMapAvailableQty(stockSource);
      }

      return total < 0 ? 0 : total;
    }

    final availableQty = liveDetails.stockQty - liveDetails.reservedQty;
    return availableQty < 0 ? 0 : availableQty;
  }

  String _buildCartItemKey({
    required String productId,
    String? colorId,
    String? sizeId,
    String? mediaKey,
  }) {
    return '$productId::${colorId ?? 'none'}::${sizeId ?? 'none'}::${mediaKey ?? 'none'}';
  }

  String _cartReservationKeyForItem(_CartItemModel item) {
    return _buildCartItemKey(
      productId: item.product.id,
      colorId: item.selectedColorId,
      sizeId: item.selectedSizeId,
      mediaKey: item.selectedMediaKey,
    );
  }

  List<_StockReservation> _activeStockReservations({String? excludeCartKey}) {
    final reservations = <_StockReservation>[];

    for (final item in _cartItems) {
      final cartKey = _cartReservationKeyForItem(item);
      if (excludeCartKey != null && cartKey == excludeCartKey) continue;

      reservations.add(
        _StockReservation(
          productId: item.product.id,
          quantity: item.quantity,
          selectedColorId: item.selectedColorId,
          selectedSizeId: item.selectedSizeId,
          selectedMediaKey: item.selectedMediaKey,
          cartKey: cartKey,
        ),
      );
    }

    reservations.addAll(_committedStockReservations);
    return reservations;
  }

  int _localReservedQtyForProduct(
    String productId, {
    String? excludeCartKey,
  }) {
    return _activeStockReservations(excludeCartKey: excludeCartKey)
        .where((reservation) => reservation.productId == productId)
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _localReservedQtyForColor(
    String productId,
    String? colorId, {
    String? excludeCartKey,
  }) {
    final normalizedColorId = (colorId ?? '').trim();
    if (normalizedColorId.isEmpty) return 0;

    return _activeStockReservations(excludeCartKey: excludeCartKey)
        .where(
          (reservation) =>
              reservation.productId == productId &&
              (reservation.selectedColorId ?? '').trim() == normalizedColorId,
        )
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _localReservedQtyForSize(
    String productId,
    String? sizeId, {
    String? excludeCartKey,
  }) {
    final normalizedSizeId = (sizeId ?? '').trim();
    if (normalizedSizeId.isEmpty) return 0;

    return _activeStockReservations(excludeCartKey: excludeCartKey)
        .where(
          (reservation) =>
              reservation.productId == productId &&
              (reservation.selectedSizeId ?? '').trim() == normalizedSizeId,
        )
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _localReservedQtyForMediaKey(
    String productId,
    String? mediaKey, {
    String? excludeCartKey,
  }) {
    final normalizedMediaKey = _normalizeCartMediaKey(mediaKey);
    if (normalizedMediaKey.isEmpty) return 0;

    return _activeStockReservations(excludeCartKey: excludeCartKey)
        .where(
          (reservation) =>
              reservation.productId == productId &&
              _normalizeCartMediaKey(reservation.selectedMediaKey) == normalizedMediaKey,
        )
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _localReservedQtyForMediaMap(
    String productId,
    Map<String, dynamic> mediaMap, {
    String? excludeCartKey,
  }) {
    var total = 0;

    for (final reservation
        in _activeStockReservations(excludeCartKey: excludeCartKey)) {
      if (reservation.productId != productId) continue;

      final normalizedReservationMediaKey =
          _normalizeCartMediaKey(reservation.selectedMediaKey);
      if (normalizedReservationMediaKey.isEmpty) continue;

      if (_mediaMapMatchesKey(mediaMap, normalizedReservationMediaKey)) {
        total += reservation.quantity;
      }
    }

    return total;
  }

  ProductVariantOption _copyVariantOptionWithReserved(
    ProductVariantOption option,
    int reservedQty,
  ) {
    final availableQty = option.stockQty - reservedQty;

    return ProductVariantOption(
      id: option.id,
      label: option.label,
      value: option.value,
      color: option.color,
      isAvailable: option.isAvailable && availableQty > 0,
      stockQty: option.stockQty,
      reservedQty: reservedQty,
      code: option.code,
    );
  }

  ProductDetailsModel _copyProductDetailsWithDynamicState(
    ProductDetailsModel product, {
    int? stockQty,
    int? reservedQty,
    bool? isAvailable,
    List<ProductVariantOption>? colors,
    List<ProductVariantOption>? sizes,
    List<Map<String, dynamic>>? mediaItems,
  }) {
    return ProductDetailsModel(
      id: product.id,
      title: product.title,
      sku: product.sku,
      category: product.category,
      brand: product.brand,
      description: product.description,
      imageUrls: product.imageUrls,
      salePrice: product.salePrice,
      wholesalePrice: product.wholesalePrice,
      purchasePrice: product.purchasePrice,
      minPrice: product.minPrice,
      oldPrice: product.oldPrice,
      stockQty: stockQty ?? product.stockQty,
      reservedQty: reservedQty ?? product.reservedQty,
      isAvailable: isAvailable ?? product.isAvailable,
      isFeatured: product.isFeatured,
      isNew: product.isNew,
      hasDiscount: product.hasDiscount,
      colors: colors ?? product.colors,
      sizes: sizes ?? product.sizes,
      productCode: product.productCode,
      mediaItems: mediaItems ?? product.mediaItems,
      material: product.material,
      source: product.source,
      addedDate: product.addedDate,
    );
  }

  ProductDetailsModel _applyLiveStockAdjustments(
    ProductDetailsModel product, {
    String? excludeCartKey,
  }) {
    final productReservedQty =
        product.reservedQty + _localReservedQtyForProduct(
          product.id,
          excludeCartKey: excludeCartKey,
        );

    final colors = product.colors
        .map(
          (option) => _copyVariantOptionWithReserved(
            option,
            option.reservedQty +
                _localReservedQtyForColor(
                  product.id,
                  option.id,
                  excludeCartKey: excludeCartKey,
                ),
          ),
        )
        .toList(growable: false);

    final sizes = product.sizes
        .map(
          (option) => _copyVariantOptionWithReserved(
            option,
            option.reservedQty +
                _localReservedQtyForSize(
                  product.id,
                  option.id,
                  excludeCartKey: excludeCartKey,
                ),
          ),
        )
        .toList(growable: false);

    final rawMediaItems = product.mediaItems
        .map((rawItem) => Map<String, dynamic>.from(rawItem))
        .toList(growable: false);

    final mediaItems = rawMediaItems.map((rawItem) {
      final item = Map<String, dynamic>.from(rawItem);
      final stockSource = _mediaMapStockSource(rawMediaItems, item);

      final reservedQty =
          _mediaMapReservedQty(stockSource, 0) +
          _localReservedQtyForMediaMap(
            product.id,
            stockSource,
            excludeCartKey: excludeCartKey,
          );
      final stockQty = _mediaMapStockQty(stockSource, product.stockQty);
      final availableQty = stockQty - reservedQty;
      final baseIsAvailable = stockSource.containsKey('is_available') ||
              stockSource.containsKey('isAvailable')
          ? _asBool(stockSource['is_available'] ?? stockSource['isAvailable'])
          : true;

      final safeAvailableQty = availableQty < 0 ? 0 : availableQty;
      item['stock_qty'] = stockQty;
      item['stockQty'] = stockQty;
      item['reserved_qty'] = reservedQty;
      item['reservedQty'] = reservedQty;
      item['available_qty'] = safeAvailableQty;
      item['availableQty'] = safeAvailableQty;
      item['is_available'] = baseIsAvailable && safeAvailableQty > 0;
      item['isAvailable'] = baseIsAvailable && safeAvailableQty > 0;
      return item;
    }).toList(growable: false);

    final availableQty = product.stockQty - productReservedQty;

    return _copyProductDetailsWithDynamicState(
      product,
      reservedQty: productReservedQty,
      isAvailable: product.isAvailable && availableQty > 0,
      colors: colors,
      sizes: sizes,
      mediaItems: mediaItems,
    );
  }

  ProductDetailsModel _resolveLiveDetailsForProduct(
    ProductDetailsModel product, {
    double? forcedSalePrice,
    String? excludeCartKey,
  }) {
    for (final sourceProduct in _products) {
      if (sourceProduct.id != product.id) continue;

      final liveDetails = _mapToDetails(
        sourceProduct,
        excludeCartKey: excludeCartKey,
      );

      return _copyDetailsWithSalePrice(
        liveDetails,
        forcedSalePrice ?? product.salePrice,
      );
    }

    final adjustedProduct = _applyLiveStockAdjustments(
      product,
      excludeCartKey: excludeCartKey,
    );

    return _copyDetailsWithSalePrice(
      adjustedProduct,
      forcedSalePrice ?? product.salePrice,
    );
  }

  int _effectiveStockQtyForProduct(_SupabaseProduct product) {
    final details = _mapToDetails(product);
    return math.max(0, details.stockQty - details.reservedQty);
  }

  ProductVariantOption? _findVariantOption(
    List<ProductVariantOption> options,
    String? id,
  ) {
    if (id == null || id.trim().isEmpty) return null;
    for (final option in options) {
      if (option.id == id) return option;
    }
    return null;
  }

  String? _variantDisplayLabel(
    List<ProductVariantOption> options,
    String? id,
  ) {
    final option = _findVariantOption(options, id);
    if (option == null) return null;

    final label = option.label.trim();
    final value = (option.value ?? '').trim();
    if (label.isEmpty && value.isEmpty) return null;
    if (value.isEmpty || value == label) return label.isEmpty ? value : label;
    if (label.isEmpty) return value;
    return '$label - $value';
  }

  String? _resolvedOrderItemCode(
    ProductDetailsModel product, {
    String? explicitMediaCode,
  }) {
    final mediaCode = (explicitMediaCode ?? '').trim();
    if (mediaCode.isNotEmpty) return mediaCode;

    final productCode = (product.productCode ?? '').trim();
    if (productCode.isNotEmpty) return productCode;

    final sku = product.sku.trim();
    if (sku.isNotEmpty) return sku;

    return null;
  }

  String? _resolvedOrderItemImageUrl(ProductDetailsModel product) {
    if (product.imageUrls.isNotEmpty && product.imageUrls.first.trim().isNotEmpty) {
      return product.imageUrls.first.trim();
    }
    return null;
  }

  String? _firstAvailableVariantId(List<ProductVariantOption> options) {
    for (final option in options) {
      if (option.hasAvailableStock) return option.id;
    }
    return options.isNotEmpty ? options.first.id : null;
  }

  int _minIntList(List<int> values) {
    if (values.isEmpty) return 0;
    int minValue = values.first;
    for (final value in values.skip(1)) {
      if (value < minValue) {
        minValue = value;
      }
    }
    return minValue < 0 ? 0 : minValue;
  }

  int _resolveAvailableQty(
    ProductDetailsModel product, {
    String? selectedColorId,
    String? selectedSizeId,
  }) {
    final limits = <int>[product.availableQty];

    final selectedColor = _findVariantOption(product.colors, selectedColorId);
    if (selectedColor != null) {
      limits.add(selectedColor.availableQty);
    }

    final selectedSize = _findVariantOption(product.sizes, selectedSizeId);
    if (selectedSize != null) {
      limits.add(selectedSize.availableQty);
    }

    return _minIntList(limits);
  }

  String _normalizeCartMediaKey(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  String _colorToHex(Color? color) {
    if (color == null) return '';
    final r = color.red.toRadixString(16).padLeft(2, '0');
    final g = color.green.toRadixString(16).padLeft(2, '0');
    final b = color.blue.toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  String _normalizeColorHex(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    final parsed = _parseHexColor(value);
    if (parsed != null) {
      return _colorToHex(parsed).toLowerCase();
    }
    return value.trim().toLowerCase();
  }

  List<String> _uniqueNonEmptyStrings(Iterable<String> values) {
    final seen = <String>{};
    final result = <String>[];

    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      final key = value.toLowerCase();
      if (seen.add(key)) {
        result.add(value);
      }
    }

    return result;
  }

  List<ProductVariantOption> _prioritizeVariantOptions(
    List<ProductVariantOption> options, {
    String? preferredId,
  }) {
    if (options.isEmpty || preferredId == null || preferredId.trim().isEmpty) {
      return options.toList(growable: false);
    }

    final prioritized = <ProductVariantOption>[];
    for (final option in options) {
      if (option.id == preferredId) {
        prioritized.add(option);
      }
    }
    for (final option in options) {
      if (option.id != preferredId) {
        prioritized.add(option);
      }
    }
    return prioritized;
  }

  String? _extractPrimaryMediaKey(ProductDetailsModel product) {
    if (product.mediaItems.isNotEmpty) {
      final rawMediaItems = product.mediaItems
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);

      final firstKey = _mediaMapInventoryKey(rawMediaItems.first);
      final orderableMedia = _resolveOrderableMediaMap(
            rawMediaItems,
            firstKey,
          ) ??
          rawMediaItems.first;

      final mediaKey = _mediaMapInventoryKey(orderableMedia);
      if (mediaKey != null && mediaKey.trim().isNotEmpty) {
        return mediaKey.trim();
      }
    }

    if (product.imageUrls.isNotEmpty && product.imageUrls.first.trim().isNotEmpty) {
      return product.imageUrls.first.trim();
    }

    final code = product.productCode?.trim();
    if (code != null && code.isNotEmpty) return code;

    final sku = product.sku.trim();
    return sku.isEmpty ? null : sku;
  }

  String? _mediaMapDisplayUrl(Map<String, dynamic> map) {
    return _firstNonEmptyString([
      map['thumbnail_url'],
      map['thumbnailUrl'],
      map['preview_url'],
      map['previewUrl'],
      map['image_url'],
      map['imageUrl'],
      map['poster_url'],
      map['posterUrl'],
      map['media_url'],
      map['mediaUrl'],
      map['url'],
      map['src'],
    ]);
  }

  String? _mediaMapRawFileUrl(Map<String, dynamic> map) {
    return _firstNonEmptyString([
      map['video_url'],
      map['videoUrl'],
      map['original_media_url'],
      map['originalMediaUrl'],
      map['file_url'],
      map['fileUrl'],
      map['media_url'],
      map['mediaUrl'],
      map['url'],
      map['src'],
    ]);
  }

  String? _mediaMapLightPreviewUrl(
    List<Map<String, dynamic>> mediaItems,
    Map<String, dynamic> mediaMap,
  ) {
    final directPreview = _firstNonEmptyString([
      mediaMap['thumbnail_url'],
      mediaMap['thumbnailUrl'],
      mediaMap['preview_url'],
      mediaMap['previewUrl'],
      mediaMap['image_url'],
      mediaMap['imageUrl'],
      mediaMap['poster_url'],
      mediaMap['posterUrl'],
    ]);

    if (directPreview != null && directPreview.trim().isNotEmpty) {
      return directPreview.trim();
    }

    if (!_mediaMapIsVideo(mediaMap)) {
      return _mediaMapDisplayUrl(mediaMap);
    }

    final linkedImage = _findLinkedImageMediaMap(mediaItems, mediaMap);
    if (linkedImage == null) return null;

    final linkedUrl = _mediaMapDisplayUrl(linkedImage);
    if (linkedUrl == null || linkedUrl.trim().isEmpty) return null;
    return linkedUrl.trim();
  }

  String? _mediaMapCode(Map<String, dynamic> map) {
    return _firstNonEmptyString([
      map['media_code'],
      map['code'],
      map['product_code'],
      map['sku_code'],
      map['sku'],
    ]);
  }

  bool _mediaMapIsVideo(Map<String, dynamic> map) {
    if (map.containsKey('is_video') || map.containsKey('isVideo')) {
      return _asBool(map['is_video'] ?? map['isVideo']);
    }

    final mediaUrl = _mediaMapDisplayUrl(map) ?? '';
    final extension = _extractExtension(mediaUrl);
    return extension.isNotEmpty && _isVideoExtension(extension);
  }

  String _normalizeMediaCode(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  String? _mediaMapInventoryKey(
    Map<String, dynamic> map, {
    String? fallback,
  }) {
    final code = _mediaMapCode(map);
    if (code != null && code.trim().isNotEmpty) {
      return code.trim();
    }

    return _firstNonEmptyString([
      map['id'],
      map['storage_path'],
      map['file_name'],
      _mediaMapDisplayUrl(map),
      fallback,
    ]);
  }

  String _mediaMapIdentityKey(Map<String, dynamic> map) {
    return _normalizeCartMediaKey(
      _firstNonEmptyString([
            map['id'],
            map['storage_path'],
            _mediaMapDisplayUrl(map),
            map['file_name'],
            _mediaMapInventoryKey(map),
          ]) ??
          '',
    );
  }

  Map<String, dynamic>? _findLinkedImageMediaMap(
    List<Map<String, dynamic>> mediaItems,
    Map<String, dynamic> mediaMap,
  ) {
    final mediaCode = _normalizeMediaCode(_mediaMapCode(mediaMap));
    if (mediaCode.isEmpty) return null;

    Map<String, dynamic>? firstMatch;
    Map<String, dynamic>? availableMatch;

    for (final rawItem in mediaItems) {
      final item = Map<String, dynamic>.from(rawItem);
      if (_mediaMapIsVideo(item)) continue;

      final itemCode = _normalizeMediaCode(_mediaMapCode(item));
      if (itemCode != mediaCode) continue;

      firstMatch ??= item;
      final availableQty = _mediaMapAvailableQty(item);
      final isAvailable =
          item.containsKey('is_available') || item.containsKey('isAvailable')
              ? _asBool(item['is_available'] ?? item['isAvailable'])
              : availableQty > 0;

      if (isAvailable && availableQty > 0) {
        availableMatch = item;
        break;
      }
    }

    return availableMatch ?? firstMatch;
  }

  Map<String, dynamic>? _resolveOrderableMediaMap(
    List<Map<String, dynamic>> mediaItems,
    String? mediaKey,
  ) {
    if (mediaItems.isEmpty) return null;

    final matched = _findMediaMapByKey(mediaItems, mediaKey) ??
        (mediaItems.isNotEmpty ? mediaItems.first : null);

    if (matched == null) return null;

    if (!_mediaMapIsVideo(matched)) {
      return matched;
    }

    return _findLinkedImageMediaMap(mediaItems, matched) ?? matched;
  }

  Map<String, dynamic> _mediaMapStockSource(
    List<Map<String, dynamic>> mediaItems,
    Map<String, dynamic> mediaMap,
  ) {
    if (!_mediaMapIsVideo(mediaMap)) {
      return mediaMap;
    }

    return _findLinkedImageMediaMap(mediaItems, mediaMap) ?? mediaMap;
  }

  int _mediaMapAvailableQty(Map<String, dynamic> map) {
    if (map.containsKey('available_qty') || map.containsKey('availableQty')) {
      return _asInt(map['available_qty'] ?? map['availableQty']);
    }

    final stockQty = _mediaMapStockQty(map, 0);
    final reservedQty = _mediaMapReservedQty(map, 0);
    final availableQty = stockQty - reservedQty;
    return availableQty < 0 ? 0 : availableQty;
  }

  bool _mediaMapMatchesKey(Map<String, dynamic> map, String normalizedKey) {
    if (normalizedKey.isEmpty) return false;

    final candidates = <String?>[
      _asNullableString(map['id']),
      _asNullableString(map['media_code']),
      _asNullableString(map['code']),
      _asNullableString(map['product_code']),
      _asNullableString(map['sku_code']),
      _asNullableString(map['sku']),
      _asNullableString(map['file_name']),
      _mediaMapDisplayUrl(map),
    ];

    for (final candidate in candidates) {
      final text = _normalizeCartMediaKey(candidate);
      if (text.isNotEmpty && text == normalizedKey) {
        return true;
      }
    }

    return false;
  }

  Map<String, dynamic>? _findMediaMapByKey(
    List<Map<String, dynamic>> mediaItems,
    String? mediaKey,
  ) {
    final normalizedKey = _normalizeCartMediaKey(mediaKey);
    if (normalizedKey.isEmpty) return null;

    for (final item in mediaItems) {
      if (_mediaMapMatchesKey(item, normalizedKey)) {
        return item;
      }
    }

    return null;
  }

  List<Map<String, dynamic>> _prioritizeMediaItems(
    List<Map<String, dynamic>> mediaItems,
    String? mediaKey,
  ) {
    final matched = _resolveOrderableMediaMap(mediaItems, mediaKey) ??
        _findMediaMapByKey(mediaItems, mediaKey);
    if (matched == null) {
      return mediaItems.toList(growable: false);
    }

    final matchedIdentity = _mediaMapIdentityKey(matched);

    return [
      Map<String, dynamic>.from(matched),
      ...mediaItems
          .where((item) => _mediaMapIdentityKey(item) != matchedIdentity)
          .map((item) => Map<String, dynamic>.from(item)),
    ];
  }

  int _mediaMapStockQty(Map<String, dynamic> map, int fallback) {
    return _asInt(map['stock_qty'] ?? map['qty'] ?? map['quantity'] ?? fallback);
  }

  int _mediaMapReservedQty(Map<String, dynamic> map, int fallback) {
    return _asInt(map['reserved_qty'] ?? map['reservedQty'] ?? fallback);
  }

  String? _findColorIdForMediaMap(
    List<ProductVariantOption> options,
    Map<String, dynamic>? mediaMap,
  ) {
    if (mediaMap == null) return null;

    final mediaLabel = (_firstNonEmptyString([
          mediaMap['color_label'],
          mediaMap['color_name'],
          mediaMap['label'],
        ]) ?? '')
        .trim()
        .toLowerCase();
    final mediaHex = _normalizeColorHex(
      _firstNonEmptyString([mediaMap['color_hex'], mediaMap['hex_color']]),
    );

    for (final option in options) {
      final optionLabel = option.label.trim().toLowerCase();
      final optionHex = _normalizeColorHex(_colorToHex(option.color));

      final matchesLabel = mediaLabel.isNotEmpty && optionLabel == mediaLabel;
      final matchesHex = mediaHex.isNotEmpty && optionHex == mediaHex;

      if (matchesLabel || matchesHex) {
        return option.id;
      }
    }

    return null;
  }

  ProductDetailsModel _applyCartMediaSelection(
    ProductDetailsModel product, {
    String? selectedMediaKey,
    String? selectedColorId,
    String? selectedSizeId,
  }) {
    final rawMediaItems = product.mediaItems
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
    final matchedMedia = _resolveOrderableMediaMap(
      rawMediaItems,
      selectedMediaKey,
    );
    final orderableMediaKey =
        matchedMedia == null ? selectedMediaKey : _mediaMapInventoryKey(matchedMedia);
    final mediaItems = _prioritizeMediaItems(rawMediaItems, orderableMediaKey);

    final primaryUrl =
        matchedMedia == null ? null : _mediaMapDisplayUrl(matchedMedia);
    final imageUrls = _uniqueNonEmptyStrings([
      if (primaryUrl != null) primaryUrl,
      ...mediaItems.map((item) => _mediaMapDisplayUrl(item) ?? ''),
      ...product.imageUrls,
    ]);

    final preferredColorId =
        _findColorIdForMediaMap(product.colors, matchedMedia) ?? selectedColorId;
    final colors = _prioritizeVariantOptions(
      product.colors,
      preferredId: preferredColorId,
    );
    final sizes = _prioritizeVariantOptions(
      product.sizes,
      preferredId: selectedSizeId,
    );

    return ProductDetailsModel(
      id: product.id,
      title: product.title,
      sku: product.sku,
      category: product.category,
      brand: product.brand,
      description: product.description,
      imageUrls: imageUrls,
      salePrice: product.salePrice,
      wholesalePrice: product.wholesalePrice,
      purchasePrice: product.purchasePrice,
      minPrice: product.minPrice,
      oldPrice: product.oldPrice,
      stockQty: matchedMedia == null
          ? product.stockQty
          : _mediaMapStockQty(matchedMedia, product.stockQty),
      reservedQty: matchedMedia == null
          ? product.reservedQty
          : _mediaMapReservedQty(matchedMedia, product.reservedQty),
      isAvailable: product.isAvailable,
      isFeatured: product.isFeatured,
      isNew: product.isNew,
      hasDiscount: product.hasDiscount,
      colors: colors,
      sizes: sizes,
      productCode: matchedMedia == null
          ? product.productCode
          : (_mediaMapCode(matchedMedia) ?? product.productCode),
      mediaItems: mediaItems,
      material: product.material,
      source: product.source,
      addedDate: product.addedDate,
    );
  }

  ProductDetailsModel _resolveLatestCartProduct(
    _CartItemModel item, {
    bool excludeSelfReservation = false,
  }) {
    final excludeCartKey = excludeSelfReservation
        ? _cartReservationKeyForItem(item)
        : null;

    final liveProduct = _resolveLiveDetailsForProduct(
      item.product,
      forcedSalePrice: item.product.salePrice,
      excludeCartKey: excludeCartKey,
    );

    return _applyCartMediaSelection(
      liveProduct,
      selectedMediaKey: item.selectedMediaKey,
      selectedColorId: item.selectedColorId,
      selectedSizeId: item.selectedSizeId,
    );
  }

  _CartItemModel _cartItemForCurrentPresentation(_CartItemModel item) {
    // العرض فقط يأخذ أحدث قراءة من نفس مصدر الهوم والطلب السريع.
    // لا نخزن هذه النسخة داخل السلة هنا حتى لا نكرر حجز الكمية أو نجمّدها.
    try {
      return item.copyWith(
        product: _resolveLatestCartProduct(item),
      );
    } catch (_) {
      return item;
    }
  }

  double _displayProductPrice(_SupabaseProduct product) {
    if (product.salePrice > 0) return product.salePrice;
    if ((product.wholesalePrice ?? 0) > 0) return product.wholesalePrice!;
    if ((product.oldPrice ?? 0) > 0) return product.oldPrice!;
    return 0;
  }

  List<QuickOrderProductMedia> _quickOrderMediaItemsFromDetails(
    _SupabaseProduct sourceProduct,
    ProductDetailsModel liveDetails,
  ) {
    final mediaItems = <QuickOrderProductMedia>[];
    final rawMediaItems = liveDetails.mediaItems
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);

    for (int index = 0; index < rawMediaItems.length; index++) {
      final item = Map<String, dynamic>.from(rawMediaItems[index]);
      final mediaUrl = _mediaMapDisplayUrl(item) ?? '';
      final isVideo = _mediaMapIsVideo(item);
      final stockSource = _mediaMapStockSource(rawMediaItems, item);
      final sourceCode = (_mediaMapCode(stockSource) ?? '').trim();
      final originalMediaCode = (_mediaMapCode(item) ?? '').trim();
      final mediaKey = _mediaMapInventoryKey(
            stockSource,
            fallback: '${sourceProduct.id}_$index',
          ) ??
          '${sourceProduct.id}_$index';
      final stockQty = _mediaMapStockQty(stockSource, liveDetails.stockQty);
      final reservedQty = _mediaMapReservedQty(stockSource, 0);
      final availableQty = stockQty - reservedQty;
      final baseIsAvailable = stockSource.containsKey('is_available') ||
              stockSource.containsKey('isAvailable')
          ? _asBool(stockSource['is_available'] ?? stockSource['isAvailable'])
          : availableQty > 0;

      mediaItems.add(
        QuickOrderProductMedia(
          key: mediaKey,
          mediaUrl: mediaUrl,
          isVideo: isVideo,
          code: isVideo ? '' : sourceCode,
          relatedCodes: [
            if (originalMediaCode.isNotEmpty) originalMediaCode,
            if (sourceCode.isNotEmpty) sourceCode,
            if ((sourceProduct.productCode ?? '').trim().isNotEmpty)
              sourceProduct.productCode!.trim(),
            if (sourceProduct.sku.trim().isNotEmpty) sourceProduct.sku.trim(),
          ],
          searchAliases: [
            _asString(item['color_label']),
            _asString(item['file_name']),
            _asString(item['label']),
            _asString(item['name']),
            _asString(stockSource['color_label']),
            _asString(stockSource['file_name']),
            _asString(stockSource['label']),
            _asString(stockSource['name']),
          ].where((e) => e.trim().isNotEmpty).toList(growable: false),
          imageFingerprints: const [],
          description: _firstNonEmptyString([
                stockSource['description'],
                stockSource['desc'],
                stockSource['details'],
                stockSource['product_description'],
                item['description'],
                item['desc'],
                item['details'],
                item['product_description'],
                sourceProduct.description,
              ]) ??
              '',
          measurements: _firstNonEmptyString([
                stockSource['measurements'],
                stockSource['measurement'],
                stockSource['dimensions'],
                stockSource['size_label'],
                stockSource['sizes'],
                item['measurements'],
                item['measurement'],
                item['dimensions'],
                item['size_label'],
                item['sizes'],
              ]) ??
              '',
          stockQty: stockQty,
          reservedQty: reservedQty,
          isAvailable: baseIsAvailable && availableQty > 0,
          hasStockData: true,
        ),
      );
    }

    return mediaItems;
  }

  List<QuickOrderProductSizeOption> _quickOrderSizesFromDetails(
    ProductDetailsModel liveDetails,
  ) {
    return liveDetails.sizes
        .map(
          (size) => QuickOrderProductSizeOption(
            id: size.id,
            label: size.label,
            value: (size.value ?? '').trim(),
            isAvailable: size.hasAvailableStock || size.isAvailable,
            stockQty: size.stockQty,
            reservedQty: size.reservedQty,
            hasStockData: true,
          ),
        )
        .toList(growable: false);
  }

  List<QuickOrderProduct> get _quickOrderProducts {
    // هذه القائمة ثقيلة إذا تُعاد صناعتها بكل build، خصوصاً مع media_items والقياسات.
    // نحفظها بالكاش حسب نسخ المنتجات/المخزون فقط، لأن _markInventoryPresentationDirty()
    // تُستدعى عند أي تغيير بالسلة أو الكميات، لذلك المتاح يبقى حي بدون لاگ.
    final cached = _quickOrderProductsCache;
    if (cached != null &&
        _quickOrderProductsCacheProductsVersion == _productsVersion &&
        _quickOrderProductsCacheInventoryVersion == _inventoryPresentationVersion) {
      return cached;
    }

    final products = _products.map((product) {
      final liveDetails = _mapToDetails(product);

      final aliases = <String>{
        if ((product.brand ?? '').trim().isNotEmpty) product.brand!.trim(),
        if ((product.material ?? '').trim().isNotEmpty) product.material!.trim(),
        if ((product.source ?? '').trim().isNotEmpty) product.source!.trim(),
        if ((product.productCode ?? '').trim().isNotEmpty)
          product.productCode!.trim(),
        if ((product.discountLabel ?? '').trim().isNotEmpty)
          product.discountLabel!.trim(),
        if ((product.offerTitle ?? '').trim().isNotEmpty)
          product.offerTitle!.trim(),
        if ((product.offerSubtitle ?? '').trim().isNotEmpty)
          product.offerSubtitle!.trim(),
        if ((product.challengeTitle ?? '').trim().isNotEmpty)
          product.challengeTitle!.trim(),
        if ((product.challengeText ?? '').trim().isNotEmpty)
          product.challengeText!.trim(),
        if (product.searchText.trim().isNotEmpty) product.searchText.trim(),
        product.category.trim(),
        product.title.trim(),
        ...product.searchAliases,
      }..removeWhere((e) => e.trim().isEmpty);

      final relatedCodes = <String>{
        if ((product.productCode ?? '').trim().isNotEmpty)
          product.productCode!.trim(),
        if (product.sku.trim().isNotEmpty) product.sku.trim(),
      }..removeWhere((e) => e.trim().isEmpty);

      return QuickOrderProduct(
        id: product.id,
        title: product.title,
        category: product.category,
        code: (product.productCode ?? product.sku).trim(),
        relatedCodes: relatedCodes.toList(),
        price: _displayProductPrice(product),
        costPrice: product.purchasePrice ??
            product.wholesalePrice ??
            _displayProductPrice(product),
        imageUrl: liveDetails.imageUrls.isNotEmpty ? liveDetails.imageUrls.first : '',
        mediaItems: _quickOrderMediaItemsFromDetails(product, liveDetails),
        sizes: _quickOrderSizesFromDetails(liveDetails),
        searchAliases: aliases.toList(),
        imageFingerprints: product.imageFingerprints,
        isPrivate: _privateProductIds.contains(product.id.trim()),
        stockQty: liveDetails.stockQty,
        reservedQty: liveDetails.reservedQty,
        isAvailable: liveDetails.isAvailable,
        hasStockData: true,
      );
    }).toList(growable: false);

    _quickOrderProductsCache = products;
    _quickOrderProductsCacheProductsVersion = _productsVersion;
    _quickOrderProductsCacheInventoryVersion = _inventoryPresentationVersion;
    return products;
  }

  _SupabaseProduct? _findProductByQuickOrderProduct(QuickOrderProduct item) {
    for (final product in _products) {
      if (product.id == item.id) return product;
      if ((product.productCode ?? '').trim().isNotEmpty &&
          (product.productCode ?? '').trim() == item.code.trim()) {
        return product;
      }
      if (product.sku.trim().isNotEmpty &&
          product.sku.trim() == item.code.trim()) {
        return product;
      }
    }
    return null;
  }

  Future<void> _handleQuickOrderSubmitted(QuickOrderRequest request) async {
    if (_isSavingOrder) return;
    if (request.items.isEmpty) {
      if (!mounted) return;
      _showRizqTopToast(context, 'أضف منتجات أولًا');
      return;
    }

    final quickOrderPiecesCount = request.items.fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );
    if (quickOrderPiecesCount > _kMaxOrderTotalPieces) {
      if (!mounted) return;
      _showMaxOrderPiecesMessage();
      return;
    }

    for (final item in request.items) {
      final product = _findProductByQuickOrderProduct(item.product);
      if (product == null) continue;

      final details = _applyCartMediaSelection(
        _copyDetailsWithSalePrice(
          _mapToDetails(product),
          item.product.price,
        ),
        selectedMediaKey: item.selectedMediaKey,
        selectedSizeId: item.selectedSizeId,
      );
      final availableQty = _resolveAvailableQty(
        details,
        selectedSizeId: item.selectedSizeId,
      );

      if (details.sizes.isNotEmpty && (item.selectedSizeId ?? '').trim().isEmpty) {
        if (!mounted) return;
        _showRizqTopToast(context, 'اختر قياس ${details.title}');
        return;
      }

      if (!details.isAvailable || availableQty <= 0 || item.quantity > availableQty) {
        if (!mounted) return;
        _showRizqTopToast(context, 'المتاح من ${details.title}: $availableQty فقط');
        return;
      }
    }

    try {
      setState(() => _isSavingOrder = true);

      final orderId = DateTime.now().microsecondsSinceEpoch.toString();
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final normalizedCustomerName = request.customerName.trim();
      final normalizedPhone = _normalizeSubmittedPhone(request.phone);
      final normalizedAlternatePhone =
          _normalizeOptionalSubmittedPhone(request.alternatePhone);
      final normalizedGovernorate =
          _normalizeSubmittedGovernorate(request.governorate);
      final normalizedCity = _normalizeSubmittedCity(request.city);
      final normalizedLandmark = (request.landmark ?? '').trim().isEmpty
          ? null
          : request.landmark!.trim();
      final normalizedProcessingNumber = _normalizeSubmittedProcessingNumber(
        request.processingNumber,
        fallbackPhone: normalizedPhone,
      );
      final normalizedSourcePageName = request.sourcePageName.trim();
      final normalizedNotes =
          (request.notes ?? '').trim().isEmpty ? null : request.notes!.trim();
      final resolvedDeliveryFee = request.deliveryFee > 0
          ? request.deliveryFee
          : (_deliveryFee > 0 ? _deliveryFee : _kFixedDeliveryFeeToCustomer);
      double resolvedFinalTotal = request.finalTotal > 0
          ? request.finalTotal
          : (request.finalPrice > 0 ? request.finalPrice : 0);
      double subtotalWithoutDelivery = resolvedFinalTotal > 0
          ? math.max(0, resolvedFinalTotal - resolvedDeliveryFee)
          : 0;
      if (subtotalWithoutDelivery <= 0 && request.finalPrice > 0) {
        subtotalWithoutDelivery = request.finalPrice;
      }
      if (resolvedFinalTotal <= 0) {
        resolvedFinalTotal = subtotalWithoutDelivery + resolvedDeliveryFee;
      }
      double costTotal = 0;
      int itemsCount = 0;
      final totalQty = request.items.fold<int>(0, (sum, e) => sum + e.quantity);

      final orderItemsPayload = request.items
          .asMap()
          .entries
          .map((entry) {
            final index = entry.key;
            final item = entry.value;
            final product = _findProductByQuickOrderProduct(item.product);
            final resolvedDetails = product == null
                ? null
                : _applyCartMediaSelection(
                    _copyDetailsWithSalePrice(
                      _mapToDetails(product),
                      item.product.price,
                    ),
                    selectedMediaKey: item.selectedMediaKey,
                    selectedSizeId: item.selectedSizeId,
                  );
            final salePrice = item.quantity <= 0 || totalQty <= 0
                ? 0.0
                : (subtotalWithoutDelivery / totalQty);
            final costPrice = item.unitCost > 0
                ? item.unitCost
                : (product?.purchasePrice ?? product?.wholesalePrice ?? item.product.price);
            final safeSizeId = (item.selectedSizeId ?? '').trim();
            final safeMediaKey = (item.selectedMediaKey ?? '').trim();

            costTotal += costPrice * item.quantity;
            itemsCount += item.quantity;

            return <String, dynamic>{
              'id': '${orderId}_${item.product.id}_${index}_${safeSizeId.isEmpty ? 'nosize' : safeSizeId}_${safeMediaKey.isEmpty ? 'nomedia' : safeMediaKey}',
              'order_id': orderId,
              'product_id': product?.id ?? item.product.id,
              'title': resolvedDetails?.title ?? product?.title ?? item.product.title,
              'image_url': resolvedDetails == null
                  ? null
                  : _resolvedOrderItemImageUrl(resolvedDetails),
              'quantity': item.quantity,
              'sale_price': salePrice,
              'cost_price': costPrice,
              'selected_color_id': null,
              'selected_size_id': safeSizeId.isEmpty ? null : safeSizeId,
              'selected_size_label': (item.selectedSizeLabel ?? '').trim().isEmpty
                  ? null
                  : item.selectedSizeLabel!.trim(),
              'product_code': _firstNonEmptyString([
                item.selectedMediaCode,
                resolvedDetails?.productCode,
                product?.productCode,
                product?.sku,
                item.product.code,
              ]),
              'category': resolvedDetails?.category ?? product?.category ?? item.product.category,
              'created_at': nowIso,
            };
          })
          .toList(growable: false);

      final accountPayload = await _buildOrderAccountPayload();

      final mergedQuickOrderNotes = [
        if (normalizedSourcePageName.isNotEmpty)
          'البيج: $normalizedSourcePageName',
        if ((normalizedProcessingNumber ?? '').trim().isNotEmpty)
          'رقم المعالجة: ${normalizedProcessingNumber!.trim()}',
        if ((normalizedNotes ?? '').trim().isNotEmpty) normalizedNotes!.trim(),
      ].join('\n');

      final orderPayload = <String, dynamic>{
        'id': orderId,
        'customer_name': normalizedCustomerName,
        'phone': normalizedPhone,
        'alternate_phone': normalizedAlternatePhone,
        'governorate': normalizedGovernorate,
        'city': normalizedCity,
        'landmark': normalizedLandmark,
        'notes': mergedQuickOrderNotes.isEmpty ? null : mergedQuickOrderNotes,
        'sale_price': subtotalWithoutDelivery,
        'subtotal': subtotalWithoutDelivery,
        'delivery_fee': resolvedDeliveryFee,
        'discount': 0,
        'total_amount': resolvedFinalTotal,
        'total_final': resolvedFinalTotal,
        'final_total': resolvedFinalTotal,
        'cost_total': costTotal,
        'profit_total': _merchantProfitAmount(
          subtotalWithoutDelivery: subtotalWithoutDelivery,
          baseCostTotal: costTotal,
          deliveryFee: resolvedDeliveryFee,
        ),
        'items_count': itemsCount,
        'source_page_id': request.sourcePageId,
        'source_page_name': normalizedSourcePageName.isEmpty
            ? null
            : normalizedSourcePageName,
        'processing_number': normalizedProcessingNumber,
        'order_source': 'quick_order',
        'status': 'reviewing',
        'status_changed_at': nowIso,
        'created_at': nowIso,
        ...accountPayload,
      };

      await _insertCustomerOrderWithFallback(orderPayload);
      if (orderItemsPayload.isNotEmpty) {
        await supabase.from(_kOrderItemsTable).insert(orderItemsPayload);
      }

      final inventoryReserved = await _reserveOrderInventoryForOrder(orderId);
      if (!inventoryReserved) return;

      final snapshot = _OrderSnapshot(
        id: orderId,
        customerName: normalizedCustomerName,
        saleTotal: resolvedFinalTotal,
        costTotal: costTotal,
        status: _OrderStatus.reviewing,
        createdAt: DateTime.now(),
      );

      if (!mounted) return;
      setState(() {
        _orders = [snapshot, ..._orders];
        _markInventoryPresentationDirty();
        _committedStockReservations.clear();
        _currentBottomIndex = 0;
      });

      _showTopOrderSuccessMessage('تم إرسال طلب $normalizedCustomerName');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scheduleVisibleProductsStockRefresh(force: true);
      });
    } catch (e) {
      if (!mounted) return;
      _showRizqTopToast(context, 'تعذر إرسال الطلب: $e');
    } finally {
      if (mounted) {
        setState(() => _isSavingOrder = false);
      }
    }
  }

  Future<void> _insertCustomerOrderWithFallback(
    Map<String, dynamic> orderPayload,
  ) async {
    try {
      await supabase.from(_kOrdersTable).insert(orderPayload);
    } catch (_) {
      final fallbackPayload = Map<String, dynamic>.from(orderPayload)
        ..remove('processing_number')
        ..remove('order_source')
        ..remove('status_changed_at')
        ..remove('total_final')
        ..remove('final_total');

      await supabase.from(_kOrdersTable).insert(fallbackPayload);
    }
  }

  Future<bool> _reserveOrderInventoryForOrder(String orderId) async {
    final safeOrderId = orderId.trim();
    if (safeOrderId.isEmpty) return false;

    try {
      await supabase.rpc(
        _kReserveOrderInventoryRpc,
        params: <String, dynamic>{
          'p_order_id': safeOrderId,
        },
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      _showRizqTopToast(context, 'تم إرسال الطلب، لكن تعذر تثبيت حجز المخزون. تحقق من إعدادات المخزون ثم أعد المحاولة: $e');
      return false;
    }
  }

  void _openSupportSheet() {
    if (!mounted) return;

    setState(() {
      _supportUnreadMessagesCount = 0;
      _currentBottomIndex = 4;
      _visitedBottomTabs.add(4);
    });
  }


  void _openMyOrdersPage() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: MyOrdersPage(
              effectiveAccountUserId: _effectiveAccountUserId,
              effectiveAccountPhone: _effectiveAccountPhone,
              effectiveAccountFullName: _isEmployeeAccount &&
                      _linkedOwnerFullName.trim().isNotEmpty
                  ? _linkedOwnerFullName.trim()
                  : _profileName(),
              effectiveAccountEmail: _isEmployeeAccount ? _firstCurrentUserMeta(['owner_email', 'ownerEmail', 'account_email', 'accountEmail']) : _currentUser?.email,
            ),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }


  void _openTablighatPage() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: TablighatPage(
              effectiveAccountUserId: _effectiveAccountUserId,
            ),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _openProfileStatsPage() {
    if (!_canViewStats) {
      _showRestrictedAccessMessage('الإحصائيات');
      return;
    }

    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: const ProfileStatsPage(),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _openWalletPage() {
    if (!_canViewWallet) {
      _showRestrictedAccessMessage('المحفظة');
      return;
    }

    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: const WalletPage(),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }


  void _openStorsPage() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: StorsPage(),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }


  void _openFavPage() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: FavPage(
              onAddToCart: _addDetailsToCart,
            ),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _openKhasaPage() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: KhasaPage(
              onAddToCart: _addDetailsToCart,
            ),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _openEmployeesPage() {
    if (!_canManageEmployees) {
      _showRestrictedAccessMessage('إدارة الموظفين');
      return;
    }

    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: const EmployeesPage(),
          );
        },
        transitionsBuilder: (_, animation, __, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Future<void> _performLogout() async {
    try {
      await supabase.auth.signOut();

      if (!mounted) return;

      _closeSearchBar();

      setState(() {
        _markInventoryPresentationDirty();
        _cartItems.clear();
        _committedStockReservations.clear();
        _orders = [];
        _currentBottomIndex = 0;
        _selectedCategory = 0;
        _heroMediaIndex = 0;
      });
      if (_heroMediaIndexNotifier.value != 0) {
        _heroMediaIndexNotifier.value = 0;
      }
    } catch (e) {
      if (!mounted) return;
      _showRizqTopToast(context, 'تعذر تسجيل الخروج: $e');
    }
  }

  void _goToCategoriesTab() => setState(() {
        _currentBottomIndex = 1;
        _visitedBottomTabs.add(1);
      });

  void _goToCartTab() => setState(() {
        _currentBottomIndex = 2;
        _visitedBottomTabs.add(2);
      });

  void _backFromCart() => setState(() {
        _currentBottomIndex = 0;
        _visitedBottomTabs.add(0);
      });

  void _openCategoryProfile(_CategoryCardData item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfileCategoryPage(
          categoryTitle: item.title,
          coverUrl: item.coverUrl,
          onAddToCart: _addDetailsToCart,
        ),
      ),
    );
  }

  ProductDetailsModel _mapToDetails(
    _SupabaseProduct product, {
    String? excludeCartKey,
  }) {
    final availableQty = product.stockQty - product.reservedQty;

    final details = ProductDetailsModel(
      id: product.id,
      title: product.title,
      sku: product.sku,
      category: product.category,
      brand: product.brand,
      description: product.description,
      imageUrls: product.imageUrls,
      salePrice: _displayProductPrice(product),
      wholesalePrice: product.wholesalePrice,
      minPrice: product.minPrice,
      oldPrice: product.oldPrice,
      stockQty: product.stockQty,
      reservedQty: product.reservedQty,
      isAvailable: product.isAvailable && availableQty > 0,
      isFeatured: product.isFeatured,
      isNew: product.isNew,
      hasDiscount: product.hasDiscount,
      colors: product.colors,
      sizes: product.sizes,
      productCode: product.productCode,
      purchasePrice: product.purchasePrice,
      mediaItems: product.mediaItems,
      material: product.material,
      source: product.source,
      addedDate: product.addedDate,
    );

    return _applyLiveStockAdjustments(
      details,
      excludeCartKey: excludeCartKey,
    );
  }

  ProductDetailsModel _copyDetailsWithSalePrice(
    ProductDetailsModel product,
    double salePrice,
  ) {
    return ProductDetailsModel(
      id: product.id,
      title: product.title,
      sku: product.sku,
      category: product.category,
      brand: product.brand,
      description: product.description,
      imageUrls: product.imageUrls,
      salePrice: salePrice,
      wholesalePrice: product.wholesalePrice,
      purchasePrice: product.purchasePrice,
      minPrice: product.minPrice,
      oldPrice: product.oldPrice,
      stockQty: product.stockQty,
      reservedQty: product.reservedQty,
      isAvailable: product.isAvailable,
      isFeatured: product.isFeatured,
      isNew: product.isNew,
      hasDiscount: product.hasDiscount,
      colors: product.colors,
      sizes: product.sizes,
      productCode: product.productCode,
      mediaItems: product.mediaItems,
      material: product.material,
      source: product.source,
      addedDate: product.addedDate,
    );
  }

  void _openProductDetails(_SupabaseProduct product) {
    unawaited(_openProductDetailsSafe(product));
  }

  Future<void> _openProductDetailsSafe(_SupabaseProduct product) async {
    final readyProduct = await _loadFullProductById(product);
    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
          product: _mapToDetails(readyProduct),
          onAddToCart: _addDetailsToCart,
        ),
      ),
    );
  }

  void _addDetailsToCart(
    ProductDetailsModel product,
    int quantity,
    String? selectedColorId,
    String? selectedSizeId,
  ) {
    final mediaKey = _extractPrimaryMediaKey(product);
    final incomingKey = _buildCartItemKey(
      productId: product.id,
      colorId: selectedColorId,
      sizeId: selectedSizeId,
      mediaKey: mediaKey,
    );

    final existingIndex = _cartItems.indexWhere(
      (e) =>
          _buildCartItemKey(
            productId: e.product.id,
            colorId: e.selectedColorId,
            sizeId: e.selectedSizeId,
            mediaKey: e.selectedMediaKey,
          ) ==
          incomingKey,
    );

    final cartProduct = _applyCartMediaSelection(
      _resolveLiveDetailsForProduct(
        product,
        forcedSalePrice: product.salePrice,
        excludeCartKey: existingIndex != -1 ? incomingKey : null,
      ),
      selectedMediaKey: mediaKey,
      selectedColorId: selectedColorId,
      selectedSizeId: selectedSizeId,
    );

    final availableQty = _resolveAvailableQty(
      cartProduct,
      selectedColorId: selectedColorId,
      selectedSizeId: selectedSizeId,
    );

    if (!cartProduct.isAvailable || availableQty <= 0) {
      _showRizqTopToast(context, '${cartProduct.title} غير متوفر حاليًا');
      return;
    }

    if (quantity <= 0) {
      _showRizqTopToast(context, 'تحقق من الكمية');
      return;
    }

    if (!_canAddCartPieces(quantity)) return;

    _lockHomeProductsOrderDuringAdd();

    if (existingIndex != -1) {
      final existing = _cartItems[existingIndex];
      final nextQuantity = existing.quantity + quantity;

      if (nextQuantity > availableQty) {
        _showRizqTopToast(context, 'المتاح من ${cartProduct.title}: $availableQty فقط');
        return;
      }

      setState(() {
        _markInventoryPresentationDirty();
        _cartItems[existingIndex] = existing.copyWith(
          product: _applyCartMediaSelection(
            cartProduct,
            selectedMediaKey: mediaKey ?? existing.selectedMediaKey,
            selectedColorId: selectedColorId ?? existing.selectedColorId,
            selectedSizeId: selectedSizeId ?? existing.selectedSizeId,
          ),
          quantity: nextQuantity,
          selectedColorId: selectedColorId ?? existing.selectedColorId,
          selectedSizeId: selectedSizeId ?? existing.selectedSizeId,
          selectedMediaKey: mediaKey ?? existing.selectedMediaKey,
        );
      });
      return;
    }

    if (quantity > availableQty) {
      _showRizqTopToast(context, 'المتاح من ${cartProduct.title}: $availableQty فقط');
      return;
    }

    setState(() {
      _markInventoryPresentationDirty();
      _cartItems.add(
        _CartItemModel(
          product: cartProduct,
          quantity: quantity,
          selectedColorId: selectedColorId,
          selectedSizeId: selectedSizeId,
          selectedMediaKey: mediaKey,
        ),
      );
    });
  }

  void _addToCart(
    _SupabaseProduct product,
    double customerPrice, {
    String? preferredMediaKey,
  }) {
    final presentation = _buildLiveProductCardPresentation(product);
    final previewDetails = _copyDetailsWithSalePrice(
      _mapToDetails(product),
      customerPrice,
    );

    final defaultColorId = _firstAvailableVariantId(previewDetails.colors);
    final defaultSizeId = _firstAvailableVariantId(previewDetails.sizes);
    final mediaKey = (preferredMediaKey ?? '').trim().isNotEmpty
        ? preferredMediaKey!.trim()
        : presentation.primaryMediaKey;
    final incomingKey = _buildCartItemKey(
      productId: product.id,
      colorId: defaultColorId,
      sizeId: defaultSizeId,
      mediaKey: mediaKey,
    );

    final existingIndex = _cartItems.indexWhere(
      (e) =>
          _buildCartItemKey(
            productId: e.product.id,
            colorId: e.selectedColorId,
            sizeId: e.selectedSizeId,
            mediaKey: e.selectedMediaKey,
          ) ==
          incomingKey,
    );

    final details = _copyDetailsWithSalePrice(
      _mapToDetails(
        product,
        excludeCartKey: existingIndex != -1 ? incomingKey : null,
      ),
      customerPrice,
    );

    final cartDetails = _applyCartMediaSelection(
      details,
      selectedMediaKey: mediaKey,
      selectedColorId: defaultColorId,
      selectedSizeId: defaultSizeId,
    );

    final availableQty = _resolveAvailableQty(
      cartDetails,
      selectedColorId: defaultColorId,
      selectedSizeId: defaultSizeId,
    );

    if (!cartDetails.isAvailable || availableQty <= 0) {
      _showRizqTopToast(context, '${cartDetails.title} غير متوفر حاليًا');
      return;
    }

    if (!_canAddCartPieces(1)) return;

    _lockHomeProductsOrderDuringAdd();

    if (existingIndex != -1) {
      final existing = _cartItems[existingIndex];
      final nextQuantity = existing.quantity + 1;

      if (nextQuantity > availableQty) {
        _showRizqTopToast(context, 'المتاح من ${cartDetails.title}: $availableQty فقط');
        return;
      }

      setState(() {
        _markInventoryPresentationDirty();
        _cartItems[existingIndex] = existing.copyWith(
          product: _applyCartMediaSelection(
            _copyDetailsWithSalePrice(cartDetails, customerPrice),
            selectedMediaKey: mediaKey,
            selectedColorId: existing.selectedColorId ?? defaultColorId,
            selectedSizeId: existing.selectedSizeId ?? defaultSizeId,
          ),
          quantity: nextQuantity,
          selectedColorId: existing.selectedColorId ?? defaultColorId,
          selectedSizeId: existing.selectedSizeId ?? defaultSizeId,
          selectedMediaKey: mediaKey,
        );
      });
    } else {
      setState(() {
        _markInventoryPresentationDirty();
        _cartItems.add(
          _CartItemModel(
            product: cartDetails,
            quantity: 1,
            selectedColorId: defaultColorId,
            selectedSizeId: defaultSizeId,
            selectedMediaKey: mediaKey,
          ),
        );
      });
    }
    _showRizqTopToast(context, 'أضيف ${product.title} إلى السلة');
  }

  void _increaseCartQty(int index) {
    final item = _cartItems[index];
    final liveProduct = _resolveLatestCartProduct(
      item,
      excludeSelfReservation: true,
    );
    final availableQty = _resolveAvailableQty(
      liveProduct,
      selectedColorId: item.selectedColorId,
      selectedSizeId: item.selectedSizeId,
    );

    final isOutOfStock = !liveProduct.isAvailable || availableQty <= 0;
    if (isOutOfStock || item.quantity >= availableQty) return;
    if (!_canAddCartPieces(1)) return;

    setState(() {
      _markInventoryPresentationDirty();
      _cartItems[index] = item.copyWith(
        product: liveProduct,
        quantity: item.quantity + 1,
      );
    });
  }

  void _decreaseCartQty(int index) {
    final item = _cartItems[index];
    if (item.quantity <= 1) return;

    setState(() {
      _markInventoryPresentationDirty();
      _cartItems[index] = item.copyWith(quantity: item.quantity - 1);
    });
  }

  void _changeCartSize(int index, String? newSizeId) {
    if (index < 0 || index >= _cartItems.length) return;

    final current = _cartItems[index];
    final resolvedSizeId = (newSizeId ?? '').trim().isEmpty ? null : newSizeId;
    if (resolvedSizeId == current.selectedSizeId) return;

    final liveProduct = _applyCartMediaSelection(
      _resolveLatestCartProduct(
        current,
        excludeSelfReservation: true,
      ),
      selectedMediaKey: current.selectedMediaKey,
      selectedColorId: current.selectedColorId,
      selectedSizeId: resolvedSizeId,
    );

    final availableQty = _resolveAvailableQty(
      liveProduct,
      selectedColorId: current.selectedColorId,
      selectedSizeId: resolvedSizeId,
    );

    if (!liveProduct.isAvailable || availableQty <= 0) {
      _showRizqTopToast(context, 'هذا القياس غير متوفر لـ ${liveProduct.title}');
      return;
    }

    final nextKey = _buildCartItemKey(
      productId: current.product.id,
      colorId: current.selectedColorId,
      sizeId: resolvedSizeId,
      mediaKey: current.selectedMediaKey,
    );

    final existingIndex = _cartItems.indexWhere(
      (item) =>
          _buildCartItemKey(
            productId: item.product.id,
            colorId: item.selectedColorId,
            sizeId: item.selectedSizeId,
            mediaKey: item.selectedMediaKey,
          ) ==
              nextKey &&
          item != current,
    );

    if (existingIndex != -1) {
      final existing = _cartItems[existingIndex];
      final mergedQty = existing.quantity + current.quantity;
      if (mergedQty > availableQty) {
        _showRizqTopToast(context, 'المتاح لهذا القياس: $availableQty فقط');
        return;
      }

      setState(() {
        _markInventoryPresentationDirty();
        final minIndex = existingIndex < index ? existingIndex : index;
        final maxIndex = existingIndex < index ? index : existingIndex;
        _cartItems[minIndex] = existing.copyWith(
          product: liveProduct,
          quantity: mergedQty,
          selectedSizeId: resolvedSizeId,
        );
        _cartItems.removeAt(maxIndex);
      });
      return;
    }

    if (current.quantity > availableQty) {
      _showRizqTopToast(context, 'المتاح لهذا القياس: $availableQty فقط');
      return;
    }

    setState(() {
      _markInventoryPresentationDirty();
      _cartItems[index] = current.copyWith(
        product: liveProduct,
        selectedSizeId: resolvedSizeId,
      );
    });
  }

  void _removeCartItem(int index) {
    if (index < 0 || index >= _cartItems.length) return;
    final removedItem = _cartItems[index];
    final title = removedItem.product.title;
    setState(() {
      _markInventoryPresentationDirty();
      _cartItems.removeAt(index);
    });
    _showRizqTopToast(context, 'تم حذف $title من السلة');
  }

  void _clearCart() {
    if (_cartItems.isEmpty) return;
    setState(() {
      _markInventoryPresentationDirty();
      _cartItems.clear();
    });
    _showRizqTopToast(context, 'السلة فارغة الآن');
  }

  void _showMaxOrderPiecesMessage() {
    _showRizqTopToast(context, 'لا يمكن إنشاء طلب يحتوي على أكثر من 40 قطعة.');
  }

  bool _canAddCartPieces(int quantityToAdd) {
    if (quantityToAdd <= 0) return true;

    if (_itemsCount + quantityToAdd > _kMaxOrderTotalPieces) {
      _showMaxOrderPiecesMessage();
      return false;
    }

    return true;
  }

  void _openCartProduct(_CartItemModel item) {
    final liveProduct = _resolveLatestCartProduct(item);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
          product: liveProduct,
          onAddToCart: _addDetailsToCart,
        ),
      ),
    );
  }
  Future<void> _checkout() async {
    if (_cartItems.isEmpty || _isSavingOrder) return;

    if (_itemsCount > _kMaxOrderTotalPieces) {
      _showMaxOrderPiecesMessage();
      return;
    }

    await _loadBusinessSettings();
    if (!mounted) return;

    final result = await showDialog<_CheckoutCustomerData>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CheckoutCustomerDialog(
        subtotal: _subtotal,
        deliveryFee: _deliveryFee > 0 ? _deliveryFee : _kFixedDeliveryFeeToCustomer,
        discount: _discount,
        itemsCount: _itemsCount,
        baseCostTotal: _currentCartCostTotal,
        effectiveAccountUserId: _effectiveAccountUserId,
        effectiveAccountPhone: _effectiveAccountPhone,
        effectiveAccountFullName: _isEmployeeAccount &&
                _linkedOwnerFullName.trim().isNotEmpty
            ? _linkedOwnerFullName.trim()
            : _profileName(),
        effectiveAccountEmail: _isEmployeeAccount ? _firstCurrentUserMeta(['owner_email', 'ownerEmail', 'account_email', 'accountEmail']) : _currentUser?.email,
      ),
    );

    if (!mounted || result == null) return;
    await _submitOrder(result);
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

  Future<void> _submitOrder(_CheckoutCustomerData result) async {
    if (_cartItems.isEmpty) return;

    if (_itemsCount > _kMaxOrderTotalPieces) {
      _showMaxOrderPiecesMessage();
      return;
    }

    final liveCartItems = _cartItems
        .map(
          (item) {
            final latestProduct = _resolveLatestCartProduct(
              item,
              excludeSelfReservation: true,
            );
            final adjustedProduct = _applyCartMediaSelection(
              latestProduct,
              selectedMediaKey: item.selectedMediaKey,
              selectedColorId: item.selectedColorId,
              selectedSizeId: item.selectedSizeId,
            );
            return item.copyWith(
              product: adjustedProduct,
            );
          },
        )
        .toList(growable: false);

    for (final item in liveCartItems) {
      final availableQty = _resolveAvailableQty(
        item.product,
        selectedColorId: item.selectedColorId,
        selectedSizeId: item.selectedSizeId,
      );

      if (!item.product.isAvailable || availableQty <= 0 || item.quantity > availableQty) {
        if (!mounted) return;
        _showRizqTopToast(context, 'المتاح من ${item.product.title}: $availableQty فقط');
        return;
      }
    }

    try {
      setState(() => _isSavingOrder = true);

      final orderId = DateTime.now().microsecondsSinceEpoch.toString();
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final costTotal = liveCartItems.fold<double>(
        0,
        (sum, item) => sum + (_cartItemBaseUnitPrice(item) * item.quantity),
      );
      final cartBaseSubtotal = liveCartItems.fold<double>(
        0,
        (sum, item) => sum + (item.product.salePrice * item.quantity),
      );
      final resolvedDeliveryFee = result.deliveryFee > 0
          ? result.deliveryFee
          : (_deliveryFee > 0 ? _deliveryFee : _kFixedDeliveryFeeToCustomer);
      final resolvedFinalTotal = result.finalTotal > 0
          ? result.finalTotal
          : (result.finalPrice > 0
              ? result.finalPrice + resolvedDeliveryFee - _discount
              : _subtotal + resolvedDeliveryFee - _discount);
      final derivedSubtotalWithoutDelivery =
          resolvedFinalTotal - resolvedDeliveryFee + _discount;
      final subtotalWithoutDelivery = result.finalPrice > 0
          ? result.finalPrice
          : (derivedSubtotalWithoutDelivery > 0
              ? derivedSubtotalWithoutDelivery
              : _subtotal);
      final normalizedCustomerName = result.customerName.trim();
      final normalizedPhone = _normalizeSubmittedPhone(result.phone);
      final normalizedAlternatePhone =
          _normalizeOptionalSubmittedPhone(result.alternatePhone);
      final normalizedGovernorate =
          _normalizeSubmittedGovernorate(result.governorate);
      final normalizedCity = _normalizeSubmittedCity(result.city);
      final normalizedLandmark = (result.landmark ?? '').trim().isEmpty
          ? null
          : result.landmark!.trim();
      final normalizedProcessingNumber = _normalizeSubmittedProcessingNumber(
        result.processingNumber,
        fallbackPhone: normalizedPhone,
      );
      final normalizedSourcePageName = result.sourcePageName.trim();
      final normalizedNotes =
          (result.notes ?? '').trim().isEmpty ? null : result.notes!.trim();

      final accountPayload = await _buildOrderAccountPayload();

      final mergedCartNotes = [
        if (normalizedSourcePageName.isNotEmpty)
          'البيج: $normalizedSourcePageName',
        if ((normalizedProcessingNumber ?? '').trim().isNotEmpty)
          'رقم المعالجة: ${normalizedProcessingNumber!.trim()}',
        if ((normalizedNotes ?? '').trim().isNotEmpty) normalizedNotes!.trim(),
      ].join('\n');

      final orderPayload = <String, dynamic>{
        'id': orderId,
        'customer_name': normalizedCustomerName,
        'phone': normalizedPhone,
        'alternate_phone': normalizedAlternatePhone,
        'governorate': normalizedGovernorate,
        'city': normalizedCity,
        'landmark': normalizedLandmark,
        'notes': mergedCartNotes.isEmpty ? null : mergedCartNotes,
        'sale_price': subtotalWithoutDelivery,
        'subtotal': subtotalWithoutDelivery,
        'delivery_fee': resolvedDeliveryFee,
        'discount': _discount,
        'total_amount': resolvedFinalTotal,
        'total_final': resolvedFinalTotal,
        'final_total': resolvedFinalTotal,
        'cost_total': costTotal,
        'profit_total': _merchantProfitAmount(
          subtotalWithoutDelivery: subtotalWithoutDelivery,
          baseCostTotal: costTotal,
          deliveryFee: resolvedDeliveryFee,
        ),
        'items_count': _itemsCount,
        'source_page_id': result.sourcePageId,
        'source_page_name': normalizedSourcePageName.isEmpty
            ? null
            : normalizedSourcePageName,
        'processing_number': normalizedProcessingNumber,
        'order_source': 'cart',
        'status': 'reviewing',
        'status_changed_at': nowIso,
        'created_at': nowIso,
        ...accountPayload,
      };

      double remainingDistributedTotal = subtotalWithoutDelivery;

      final orderItemsPayload = liveCartItems
          .asMap()
          .entries
          .map(
            (entry) {
              final index = entry.key;
              final item = entry.value;
              final safeSizeId = (item.selectedSizeId ?? '').trim();
              final safeMediaKey = (item.selectedMediaKey ?? '').trim();
              final itemBaseLineTotal = item.product.salePrice * item.quantity;

              double lineTotalForOrder;
              if (entry.key == liveCartItems.length - 1) {
                lineTotalForOrder = remainingDistributedTotal;
              } else if (cartBaseSubtotal > 0) {
                lineTotalForOrder =
                    (subtotalWithoutDelivery * itemBaseLineTotal) / cartBaseSubtotal;
              } else if (_itemsCount > 0) {
                lineTotalForOrder =
                    subtotalWithoutDelivery * (item.quantity / _itemsCount);
              } else {
                lineTotalForOrder = 0;
              }

              lineTotalForOrder = math.max(0, lineTotalForOrder);
              remainingDistributedTotal -= lineTotalForOrder;

              final effectiveUnitSalePrice = item.quantity > 0
                  ? (lineTotalForOrder / item.quantity)
                  : 0.0;

              final matchedMedia = _findMediaMapByKey(
                item.product.mediaItems
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList(growable: false),
                item.selectedMediaKey,
              );

              return <String, dynamic>{
                'id':
                    '${orderId}_${item.product.id}_${index}_${safeSizeId.isEmpty ? 'nosize' : safeSizeId}_${safeMediaKey.isEmpty ? 'nomedia' : safeMediaKey}',
                'order_id': orderId,
                'product_id': item.product.id,
                'title': item.product.title,
                'image_url': _resolvedOrderItemImageUrl(item.product),
                'quantity': item.quantity,
                'sale_price': effectiveUnitSalePrice,
                'cost_price': _cartItemBaseUnitPrice(item),
                'selected_color_id': null,
                'selected_size_id': safeSizeId.isEmpty ? null : safeSizeId,
                'selected_size_label': _variantDisplayLabel(
                  item.product.sizes,
                  item.selectedSizeId,
                ),
                'product_code': _resolvedOrderItemCode(
                  item.product,
                  explicitMediaCode: matchedMedia == null ? null : _mediaMapCode(matchedMedia),
                ),
                'category': item.product.category,
                'created_at': nowIso,
              };
            },
          )
          .toList(growable: false);
      await _insertCustomerOrderWithFallback(orderPayload);
      if (orderItemsPayload.isNotEmpty) {
        await supabase.from(_kOrderItemsTable).insert(orderItemsPayload);
      }

      final inventoryReserved = await _reserveOrderInventoryForOrder(orderId);
      if (!inventoryReserved) return;

      final snapshot = _OrderSnapshot(
        id: orderId,
        customerName: result.customerName,
        saleTotal: resolvedFinalTotal,
        costTotal: costTotal,
        status: _OrderStatus.reviewing,
        createdAt: DateTime.now(),
      );

      if (!mounted) return;
      setState(() {
        _orders = [snapshot, ..._orders];
        _markInventoryPresentationDirty();
        _committedStockReservations.clear();
        _cartItems.clear();
        _currentBottomIndex = 0;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showTopOrderSuccessMessage('تم إرسال طلب $normalizedCustomerName');
        _scheduleVisibleProductsStockRefresh(force: true);
      });
    } catch (e) {
      if (!mounted) return;
      _showRizqTopToast(context, 'تعذر إرسال الطلب: $e');
    } finally {
      if (mounted) {
        setState(() => _isSavingOrder = false);
      }
    }
  }

  double get _subtotal => _cartItems.fold(
        0,
        (sum, item) => sum + (item.product.salePrice * item.quantity),
      );

  double get _total => _subtotal + _deliveryFee - _discount;

  int get _itemsCount => _cartItems.fold(0, (sum, item) => sum + item.quantity);

  double _cartItemBaseUnitPrice(_CartItemModel item) {
    return item.product.wholesalePrice ??
        item.product.purchasePrice ??
        item.product.salePrice;
  }

  double _itemCost(_CartItemModel item) {
    return _cartItemBaseUnitPrice(item) * item.quantity;
  }

  double get _currentCartCostTotal {
    return _cartItems.fold<double>(
      0,
      (sum, item) => sum + _itemCost(item),
    );
  }

  double _merchantProfitAmount({
    required double subtotalWithoutDelivery,
    required double baseCostTotal,
    required double deliveryFee,
  }) {
    final finalTotalWithDelivery = subtotalWithoutDelivery + deliveryFee;
    final profit = finalTotalWithDelivery - baseCostTotal - deliveryFee;
    return profit < 0 ? 0 : profit;
  }

  int get _ordersCount => _orders.length;

  int get _reviewingOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.reviewing).length;

  int get _preparingOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.preparing).length;

  int get _readyForCourierOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.readyForCourier).length;

  int get _deliveringOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.delivering).length;

  int get _deliveredOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.delivered).length;

  int get _returnedOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.returned).length;

  int get _partialReturnedOrdersCount =>
      _orders.where((e) => e.status == _OrderStatus.partialReturned).length;

  double get _totalBalance {
    return _orders
        .where(
          (order) =>
              order.status != _OrderStatus.returned &&
              order.status != _OrderStatus.partialReturned,
        )
        .fold<double>(0, (sum, order) => sum + order.saleTotal);
  }

  double get _profitsTotal {
    return _orders
        .where(
          (order) =>
              order.status != _OrderStatus.returned &&
              order.status != _OrderStatus.partialReturned,
        )
        .fold<double>(0, (sum, order) => sum + order.profit);
  }

  double get _walletBalance => _profitsTotal;

  double _homeBottomSpace(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final width = MediaQuery.sizeOf(context).width;
    if (width < 360) return 178 + bottomInset;
    if (width < 390) return 170 + bottomInset;
    if (width < 430) return 162 + bottomInset;
    if (width < 600) return 148 + bottomInset;
    return 136 + bottomInset;
  }

  double _homeGridAspectRatio(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 340) return 0.60;
    if (width < 360) return 0.64;
    if (width < 390) return 0.68;
    if (width < 430) return 0.72;
    if (width < 600) return 0.84;
    if (width < 900) return 0.96;
    return 1.06;
  }


  int _cardMediaAvailableQty(Map<String, dynamic> rawItem) {
    final item = Map<String, dynamic>.from(rawItem);
    if (item.containsKey('available_qty') || item.containsKey('availableQty')) {
      return _asInt(item['available_qty'] ?? item['availableQty']);
    }

    final stockQty = _asInt(item['stock_qty'] ?? item['stockQty']);
    final reservedQty = _asInt(item['reserved_qty'] ?? item['reservedQty']);
    final availableQty = stockQty - reservedQty;
    return availableQty < 0 ? 0 : availableQty;
  }

  bool _cardMediaIsVideo(Map<String, dynamic> rawItem) {
    final item = Map<String, dynamic>.from(rawItem);
    if (item.containsKey('is_video') || item.containsKey('isVideo')) {
      return _asBool(item['is_video'] ?? item['isVideo']);
    }

    final mediaUrl = _mediaMapDisplayUrl(item) ?? '';
    return _extractExtension(mediaUrl).isNotEmpty
        ? _isVideoExtension(_extractExtension(mediaUrl))
        : false;
  }

  String _homeCardMediaStableKey(Map<String, dynamic> rawItem) {
    final item = Map<String, dynamic>.from(rawItem);
    return _normalizeCartMediaKey(
      _firstNonEmptyString(<dynamic>[
            item['inventory_media_key'],
            item['inventoryMediaKey'],
            _mediaMapInventoryKey(item),
            item['id'],
            item['media_id'],
            item['mediaId'],
            item['media_code'],
            item['code'],
            _mediaMapDisplayUrl(item),
            _mediaMapRawFileUrl(item),
          ]) ??
          '',
    );
  }

  List<Map<String, dynamic>> _applyStableHomeCardMediaOrder(
    String productId,
    List<Map<String, dynamic>> sortedItems,
  ) {
    final cleanProductId = productId.trim();
    if (cleanProductId.isEmpty || sortedItems.length <= 1) return sortedItems;

    final storedOrder = _homeCardMediaStableOrderKeys[cleanProductId];
    if (storedOrder == null || storedOrder.isEmpty) {
      _homeCardMediaStableOrderKeys[cleanProductId] = sortedItems
          .map(_homeCardMediaStableKey)
          .where((key) => key.isNotEmpty)
          .toList(growable: false);
      return sortedItems;
    }

    final indexByKey = <String, Map<String, dynamic>>{};
    final duplicateItems = <Map<String, dynamic>>[];

    for (final item in sortedItems) {
      final key = _homeCardMediaStableKey(item);
      if (key.isEmpty || indexByKey.containsKey(key)) {
        duplicateItems.add(item);
      } else {
        indexByKey[key] = item;
      }
    }

    final lockedItems = <Map<String, dynamic>>[];
    final usedKeys = <String>{};

    for (final key in storedOrder) {
      final item = indexByKey[key];
      if (item == null) continue;
      lockedItems.add(item);
      usedKeys.add(key);
    }

    final newItems = sortedItems.where((item) {
      final key = _homeCardMediaStableKey(item);
      return key.isEmpty || !usedKeys.contains(key);
    }).toList(growable: false);

    if (lockedItems.isEmpty) return sortedItems;

    return <Map<String, dynamic>>[
      ...lockedItems,
      ...newItems.where((item) => !duplicateItems.contains(item)),
      ...duplicateItems,
    ];
  }

  List<Map<String, dynamic>> _buildLiveCardMediaItems(_SupabaseProduct product) {
    final liveDetails = _mapToDetails(product);
    final rawMediaItems = liveDetails.mediaItems
        .map((raw) => Map<String, dynamic>.from(raw))
        .where((item) {
          final displayUrl = (_mediaMapDisplayUrl(item) ?? '').trim();
          final rawUrl = (_mediaMapRawFileUrl(item) ?? '').trim();
          return displayUrl.isNotEmpty || rawUrl.isNotEmpty;
        })
        .toList(growable: false);

    final items = rawMediaItems
        .map((item) {
          final isVideo = _mediaMapIsVideo(item);
          final rawMediaUrl = (_mediaMapRawFileUrl(item) ?? _mediaMapDisplayUrl(item) ?? '').trim();
          final lightDisplayUrl = (_mediaMapLightPreviewUrl(rawMediaItems, item) ?? '').trim();
          final previewUrl = lightDisplayUrl.isNotEmpty ? lightDisplayUrl : rawMediaUrl;

          if (isVideo && (previewUrl.isEmpty || _urlLooksLikePlayableVideo(previewUrl))) {
            return <String, dynamic>{};
          }

          if (!isVideo && rawMediaUrl.isNotEmpty && _urlLooksLikePlayableVideo(rawMediaUrl)) {
            return <String, dynamic>{};
          }

          final safeDisplayUrl = previewUrl.isNotEmpty ? previewUrl : rawMediaUrl;
          if (safeDisplayUrl.isEmpty || _urlLooksLikePlayableVideo(safeDisplayUrl)) {
            return <String, dynamic>{};
          }

          final stockSource = _mediaMapStockSource(rawMediaItems, item);
          final availableQty = _mediaMapAvailableQty(stockSource);
          final displayItem = <String, dynamic>{
            ...item,
            'media_url': safeDisplayUrl,
            'mediaUrl': safeDisplayUrl,
            'image_url': safeDisplayUrl,
            'imageUrl': safeDisplayUrl,
            'thumbnail_url': safeDisplayUrl,
            'thumbnailUrl': safeDisplayUrl,
            'preview_url': safeDisplayUrl,
            'previewUrl': safeDisplayUrl,
            'poster_url': safeDisplayUrl,
            'posterUrl': safeDisplayUrl,
            'url': safeDisplayUrl,
            'original_media_url': rawMediaUrl,
            'originalMediaUrl': rawMediaUrl,
            'video_url': isVideo ? rawMediaUrl : null,
            'videoUrl': isVideo ? rawMediaUrl : null,
            'stock_qty': availableQty,
            'stockQty': availableQty,
            'reserved_qty': 0,
            'reservedQty': 0,
            'available_qty': availableQty,
            'availableQty': availableQty,
            'is_video': false,
            'isVideo': false,
            'is_original_video': isVideo,
            'isOriginalVideo': isVideo,
            'is_available': availableQty > 0,
            'isAvailable': availableQty > 0,
            'use_light_preview': isVideo,
            'disable_card_video_autoplay': isVideo,
          };

          if (isVideo) {
            displayItem['media_code'] = null;
            displayItem['code'] = null;
            displayItem['product_code'] = null;
            displayItem['sku_code'] = null;
            displayItem['sku'] = null;
            displayItem['inventory_media_key'] = _mediaMapInventoryKey(stockSource);
          }

          return displayItem;
        })
        .where((item) => (_mediaMapDisplayUrl(item) ?? '').trim().isNotEmpty)
        .toList(growable: true);

    if (items.isEmpty) {
      final fallbackAvailableQty = math.max(0, liveDetails.stockQty - liveDetails.reservedQty);
      final fallbackUrl = liveDetails.imageUrls.isNotEmpty ? liveDetails.imageUrls.first.trim() : '';
      if (fallbackUrl.isNotEmpty && !_urlLooksLikePlayableVideo(fallbackUrl)) {
        items.add(<String, dynamic>{
          'id': '${product.id}_fallback_media',
          'media_url': fallbackUrl,
          'mediaUrl': fallbackUrl,
          'image_url': fallbackUrl,
          'imageUrl': fallbackUrl,
          'thumbnail_url': fallbackUrl,
          'thumbnailUrl': fallbackUrl,
          'preview_url': fallbackUrl,
          'previewUrl': fallbackUrl,
          'poster_url': fallbackUrl,
          'posterUrl': fallbackUrl,
          'url': fallbackUrl,
          'is_video': false,
          'isVideo': false,
          'media_code': liveDetails.productCode,
          'product_code': liveDetails.productCode,
          'stock_qty': fallbackAvailableQty,
          'stockQty': fallbackAvailableQty,
          'reserved_qty': 0,
          'reservedQty': 0,
          'available_qty': fallbackAvailableQty,
          'availableQty': fallbackAvailableQty,
          'is_available': fallbackAvailableQty > 0,
          'isAvailable': fallbackAvailableQty > 0,
        });
      }
    }

    final hasImageItems = items.any((item) => !_cardMediaIsVideo(item));
    items.sort((a, b) {
      final aIsVideo = _cardMediaIsVideo(a);
      final bIsVideo = _cardMediaIsVideo(b);

      if (hasImageItems && aIsVideo != bIsVideo) {
        return aIsVideo ? 1 : -1;
      }

      final qtyCompare = _cardMediaAvailableQty(b).compareTo(_cardMediaAvailableQty(a));
      if (qtyCompare != 0) return qtyCompare;

      final aUrl = (_mediaMapDisplayUrl(a) ?? '').trim();
      final bUrl = (_mediaMapDisplayUrl(b) ?? '').trim();
      return aUrl.compareTo(bUrl);
    });

    return _applyStableHomeCardMediaOrder(product.id, items);
  }

  List<String> _buildLiveCardImageUrls(
    _SupabaseProduct product,
    List<Map<String, dynamic>> cardMediaItems,
  ) {
    final urls = cardMediaItems
        .map((item) => (_mediaMapDisplayUrl(item) ?? '').trim())
        .where((url) => url.isNotEmpty && !_urlLooksLikePlayableVideo(url))
        .toList(growable: false);

    if (urls.isNotEmpty) return urls;

    final liveDetails = _mapToDetails(product);
    return liveDetails.imageUrls
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty && !_urlLooksLikePlayableVideo(url))
        .toList(growable: false);
  }

  int _buildLiveCardPrimaryQty(
    _SupabaseProduct product,
    List<Map<String, dynamic>> cardMediaItems,
  ) {
    if (cardMediaItems.isNotEmpty) {
      return _cardMediaAvailableQty(cardMediaItems.first);
    }

    final liveDetails = _mapToDetails(product);
    final availableQty = liveDetails.stockQty - liveDetails.reservedQty;
    return availableQty < 0 ? 0 : availableQty;
  }

  String? _buildLiveCardPrimaryMediaKey(
    _SupabaseProduct product,
    List<Map<String, dynamic>> cardMediaItems,
  ) {
    if (cardMediaItems.isNotEmpty) {
      final first = Map<String, dynamic>.from(cardMediaItems.first);
      final mediaKey = _firstNonEmptyString([
        first['inventory_media_key'],
        _mediaMapInventoryKey(first),
      ]);
      if (mediaKey != null && mediaKey.trim().isNotEmpty) {
        return mediaKey.trim();
      }
    }

    final liveDetails = _mapToDetails(product);
    return _extractPrimaryMediaKey(liveDetails);
  }

  _ProductCardPresentation _buildLiveProductCardPresentation(
    _SupabaseProduct product,
  ) {
    final cardMediaItems = _buildLiveCardMediaItems(product);

    if (cardMediaItems.isNotEmpty) {
      final imageUrls = cardMediaItems
          .map((item) => (_mediaMapDisplayUrl(item) ?? '').trim())
          .where((url) => url.isNotEmpty && !_urlLooksLikePlayableVideo(url))
          .toList(growable: false);

      final first = Map<String, dynamic>.from(cardMediaItems.first);
      final mediaKey = _firstNonEmptyString([
        first['inventory_media_key'],
        _mediaMapInventoryKey(first),
      ]);

      if (imageUrls.isNotEmpty && mediaKey != null && mediaKey.trim().isNotEmpty) {
        return _ProductCardPresentation(
          mediaItems: cardMediaItems,
          imageUrls: imageUrls,
          primaryQty: _cardMediaAvailableQty(cardMediaItems.first),
          primaryMediaKey: mediaKey.trim(),
        );
      }

      final liveDetails = _mapToDetails(product);
      final fallbackImageUrls = imageUrls.isNotEmpty
          ? imageUrls
          : liveDetails.imageUrls
              .map((url) => url.trim())
              .where((url) => url.isNotEmpty && !_urlLooksLikePlayableVideo(url))
              .toList(growable: false);

      return _ProductCardPresentation(
        mediaItems: cardMediaItems,
        imageUrls: fallbackImageUrls,
        primaryQty: _cardMediaAvailableQty(cardMediaItems.first),
        primaryMediaKey: mediaKey?.trim() ?? _extractPrimaryMediaKey(liveDetails),
      );
    }

    final liveDetails = _mapToDetails(product);
    final fallbackImageUrls = liveDetails.imageUrls
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty && !_urlLooksLikePlayableVideo(url))
        .toList(growable: false);
    final availableQty = liveDetails.stockQty - liveDetails.reservedQty;

    return _ProductCardPresentation(
      mediaItems: const <Map<String, dynamic>>[],
      imageUrls: fallbackImageUrls,
      primaryQty: availableQty < 0 ? 0 : availableQty,
      primaryMediaKey: _extractPrimaryMediaKey(liveDetails),
    );
  }

  Widget _buildHomeCategoriesFilterBar() {
    final items = categories;
    if (items.isEmpty) return const SizedBox.shrink();

    final safeSelectedIndex = _selectedCategory >= 0 && _selectedCategory < items.length
        ? _selectedCategory
        : 0;

    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final label = items[index];
          return _HomeCategoryChip(
            label: label,
            selected: safeSelectedIndex == index,
            onTap: () {
              if (_selectedCategory == index) return;
              setState(() => _selectedCategory = index);
            },
          );
        },
      ),
    );
  }

  Widget _buildHomeBody() {
    if (_isLoadingProducts) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_productsError != null) {
      return ListView(
        padding: EdgeInsets.fromLTRB(10, 8, 10, _homeBottomSpace(context)),
        children: [
          _ErrorStateCard(
            message: _productsError!,
            onRetry: _loadProducts,
          ),
        ],
      );
    }

    final filtered = _filteredProducts();
    final paginationFingerprint = _homeProductsPaginationKey(filtered);
    final visibleLimit = _resolvedHomeProductsLimit(
      fingerprint: paginationFingerprint,
      totalCount: filtered.length,
    );
    final visibleProducts = filtered.take(visibleLimit).toList(growable: false);
    final hasMoreProducts = visibleLimit < filtered.length;

    _syncHomeProductsPagination(
      fingerprint: paginationFingerprint,
      totalCount: filtered.length,
    );

    final homePrecacheBuildSignature = [
      _productsVersion,
      _inventoryPresentationVersion,
      visibleLimit,
      filtered.length,
      _activeSearchQuery,
      _selectedCategory,
      visibleProducts.map((product) => product.id.trim()).join('|'),
    ].join('::');

    if (_lastHomeImagePrecacheBuildSignature != homePrecacheBuildSignature) {
      _lastHomeImagePrecacheBuildSignature = homePrecacheBuildSignature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scheduleHomeImagePrecache(visibleProducts);
      });
    }

    return RefreshIndicator(
      onRefresh: _loadEverything,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) => _handleHomeProductsScrollNotification(
          notification,
          filtered.length,
        ),
        child: ListView(
          key: const PageStorageKey('figer_home_body'),
          controller: _homeScrollController,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(8, 0, 8, _homeBottomSpace(context)),
          children: [
          _HeroBanner(
            items: _dashboardMedia,
            isLoading: _isLoadingDashboardMedia,
            pageController: _heroMediaPageController,
            currentIndexListenable: _heroMediaIndexNotifier,
            onPageChanged: (index) {
              if (!mounted) return;
              _setHeroMediaIndex(index);
            },
            onPrimaryTap: _goToCategoriesTab,
            onSecondaryTap: _openSupportSheet,
          ),
          const SizedBox(height: 8),
          _buildHomeCategoriesFilterBar(),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            const _EmptyProductsState()
          else
            GridView.builder(
              itemCount: visibleProducts.length,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 8,
                childAspectRatio: _homeGridAspectRatio(context),
              ),
              itemBuilder: (context, index) {
                final product = visibleProducts[index];
                final presentation = _buildLiveProductCardPresentation(product);

                final productCard = ProductCard(
                  key: ValueKey<String>(
                    'figer_product_card_${_productsVersion}_${product.id.trim()}',
                  ),
                  title: product.title,
                  price: '${_formatMoney(_displayProductPrice(product))} دينار عراقي',
                  icon: _iconForCategory(product.category),
                  stockQty: presentation.primaryQty,
                  imageUrls: presentation.imageUrls,
                  mediaItems: presentation.mediaItems,
                  isPrivate: _privateProductIds.contains(product.id.trim()),
                  onTap: () => _openProductDetails(product),
                  onAdd: (customerPrice) => _addToCart(product, customerPrice),
                  onAddSelectedMedia: (customerPrice, selectedMedia) =>
                      _addToCart(
                    product,
                    customerPrice,
                    preferredMediaKey: selectedMedia.mediaKey,
                  ),
                );

                return productCard;
              },
            ),
          if (hasMoreProducts) ...[
            const SizedBox(height: 12),
            _HomeLoadMoreProductsButton(
              visibleCount: visibleProducts.length,
              totalCount: filtered.length,
              onPressed: () => _loadMoreHomeProducts(filtered.length),
            ),
          ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategoriesBody() {
    final width = MediaQuery.sizeOf(context).width;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final allItems = _categoriesItems;

    int gridCount() {
      if (width >= 1100) return 4;
      if (width >= 760) return 3;
      return 2;
    }

    double gridAspectRatio() {
      if (width >= 1100) return 1.02;
      if (width >= 760) return 0.98;
      if (width >= 430) return 0.92;
      return 0.88;
    }

    final spacing = width < 390 ? 9.0 : 10.0;

    return RefreshIndicator(
      onRefresh: _loadEverything,
      child: ListView(
        key: const PageStorageKey('figer_categories_body'),
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(12, 8, 12, 112 + bottomInset),
        children: [
          _CategoriesIntroCard(
            totalCategories: allItems.length,
            totalProducts: _products.length,
          ),
          const SizedBox(height: 12),
          const _CategoriesSectionHeader(
            title: 'الأقسام كلها',
            subtitle: 'تصفّح الأقسام بسرعة واختر اللي يناسبك.',
          ),
          const SizedBox(height: 10),
          if (_isLoadingCategories && _dbCategories.isEmpty)
            const _CategoriesGridLoading()
          else if (allItems.isEmpty)
            const _EmptyProductsState()
          else
            GridView.builder(
              itemCount: allItems.length,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: gridCount(),
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                childAspectRatio: gridAspectRatio(),
              ),
              itemBuilder: (context, index) {
                final item = allItems[index];
                return _CategoryCard(
                  title: item.title,
                  coverUrl: item.coverUrl,
                  subtitle: _categorySubtitle(item.title),
                  productsCount: _categoryProductsCount(item.title),
                  onTap: () => _openCategoryProfile(item),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildCartBody() {
    final isEmpty = _cartItems.isEmpty;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    if (isEmpty) {
      return _CartEmptyState(onStartShopping: _backFromCart);
    }

    return ListView(
      key: const PageStorageKey('figer_cart_body'),
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 8, 16, 126 + bottomInset),
      children: [
        _CartOverviewCard(
          itemsCount: _itemsCount,
          uniqueItemsCount: _cartItems.length,
          subtotal: _subtotal,
          onClear: _clearCart,
        ),
        const SizedBox(height: 16),
        ...List.generate(_cartItems.length, (index) {
          final rawItem = _cartItems[index];
          final item = _cartItemForCurrentPresentation(rawItem);
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Dismissible(
                key: ValueKey(
                  'cart_${item.product.id}_${item.selectedColorId}_${item.selectedSizeId}_${item.selectedMediaKey}_$index',
                ),
                direction: DismissDirection.endToStart,
                background: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF4F6F),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 16),
                  child: Container(
                    width: 58,
                    height: 96,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
                onDismissed: (_) => _removeCartItem(index),
                child: _CartLineItem(
                  item: item,
                  onTap: () => _openCartProduct(item),
                  onIncrease: () => _increaseCartQty(index),
                  onDecrease: () => _decreaseCartQty(index),
                  onRemove: () => _removeCartItem(index),
                  onSizeChanged: (value) => _changeCartSize(index, value),
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 4),
        _CouponBox(
          onTap: () {
            _showRizqTopToast(context, 'الكوبون غير متاح حاليًا');
          },
        ),
        const SizedBox(height: 14),
        _CartTotalsCard(
          total: _total,
          subtotal: _subtotal,
          deliveryFee: _deliveryFee,
          merchantProfit: _merchantProfitAmount(
            subtotalWithoutDelivery: _subtotal,
            baseCostTotal: _currentCartCostTotal,
            deliveryFee: _deliveryFee,
          ),
          baseCostTotal: _currentCartCostTotal,
          itemsCount: _itemsCount,
          isLoading: _isSavingOrder,
          onCheckout: _checkout,
        ),
      ],
    );
  }

  Widget _buildProfileBody() {
    final profileName = _profileName();
    final profilePhone = _profilePhone();
    final profileImageUrl = _profileImageUrl();

    return RefreshIndicator(
      onRefresh: _refreshProfileAccessAndOrders,
      child: ListView(
        key: const PageStorageKey('figer_profile_body'),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 112),
        children: [
          _ProfileHeroCard(
            name: profileName,
            phone: profilePhone,
            imageUrl: profileImageUrl,
          ),
          if (_isEmployeeAccount) ...[
            const SizedBox(height: 10),
            _ProfileNoticeCard(
              icon: Icons.badge_outlined,
              title: 'وضع الموظف',
              message: _linkedOwnerFullName.trim().isEmpty
                  ? 'تظهر لك الأدوات المتاحة حسب صلاحياتك.'
                  : 'تعمل الآن ضمن حساب ${_linkedOwnerFullName.trim()} حسب صلاحياتك.',
            ),
          ],
          if (_isLoadingEmployeeAccess) ...[
            const SizedBox(height: 8),
            const Center(child: CircularProgressIndicator()),
          ] else ...[
            const SizedBox(height: 8),
            const _ProfileSectionTitle(
              title: 'أدواتك',
              subtitle: 'كل ما تحتاجه لإدارة شغلك.',
            ),
            const SizedBox(height: 8),
            if (_canViewWallet) ...[
              _ProfileWideActionButton(
                icon: Icons.account_balance_wallet_outlined,
                title: 'المحفظة',
                subtitle: 'تابع رصيدك وحركاتك المالية.',
                onTap: _openWalletPage,
              ),
              const SizedBox(height: 8),
            ],
            if (_canManageEmployees) ...[
              _ProfileWideActionButton(
                icon: Icons.groups_2_outlined,
                title: 'الموظفون',
                subtitle: 'أضف فريقك وحدد صلاحياته.',
                onTap: _openEmployeesPage,
              ),
              const SizedBox(height: 8),
            ],
            _ProfileWideActionButton(
              icon: Icons.groups_rounded,
              title: 'تكوين فريق',
              subtitle: 'قريبًا نوفرها لك.',
              onTap: () => _showComingSoonMessage('تكوين فريق'),
            ),
            const SizedBox(height: 8),
            _ProfileWideActionButton(
              icon: Icons.campaign_rounded,
              title: 'إدارة البيجات',
              subtitle: 'نظّم صفحاتك التسويقية.',
              onTap: _openStorsPage,
            ),
            const SizedBox(height: 8),
            _ProfileWideActionButton(
              icon: Icons.receipt_long_rounded,
              title: 'طلباتي',
              subtitle: 'تابع طلباتك خطوة بخطوة.',
              onTap: _openMyOrdersPage,
            ),
            const SizedBox(height: 8),
            _ProfileWideActionButton(
              icon: Icons.campaign_outlined,
              title: 'التبليغات',
              subtitle: 'تابع تحديثات طلباتك وشحناتك أولاً بأول.',
              badgeCount: _tablighatShadeUnreadCount,
              onTap: _openTablighatPage,
            ),
            const SizedBox(height: 8),
            _ProfileWideActionButton(
              icon: Icons.favorite_border_rounded,
              title: 'المنتجات المفضلة',
              subtitle: 'ارجع لمنتجاتك المفضلة بسرعة.',
              onTap: _openFavPage,
            ),
            const SizedBox(height: 8),
            _ProfileWideActionButton(
              icon: Icons.lock_person_rounded,
              title: 'المنتجات الخاصة',
              subtitle: 'منتجات مخصصة لحسابك فقط.',
              onTap: _openKhasaPage,
            ),
            const SizedBox(height: 8),
            if (_canViewStats) ...[
              _ProfileWideActionButton(
                icon: Icons.query_stats_rounded,
                title: 'عرض الإحصائيات',
                subtitle: 'شوف أداءك بالأرقام.',
                onTap: _openProfileStatsPage,
              ),
              const SizedBox(height: 8),
            ],
            _ProfileWideActionButton(
              icon: Icons.trending_up_rounded,
              title: 'استثمر الآن',
              subtitle: 'قريبًا نوفرها لك.',
              onTap: () => _showComingSoonMessage('استثمر الآن'),
            ),
            const SizedBox(height: 8),
            _ProfileWideActionButton(
              icon: Icons.support_agent_rounded,
              title: 'الدعم',
              subtitle: 'نحن قريبون متى ما احتجت.',
              badgeCount: _supportUnreadMessagesCount,
              onTap: _openSupportSheet,
            ),
          ],
          const SizedBox(height: 8),
          const _ProfileSectionTitle(
            title: 'الحساب',
            subtitle: 'إعدادات الحساب والجلسة.',
          ),
          const SizedBox(height: 8),
          _ProfileWideActionButton(
            icon: Icons.logout_rounded,
            title: 'تسجيل الخروج',
            subtitle: 'إنهاء الجلسة الحالية.',
            onTap: _performLogout,
            isDanger: true,
          ),
          if (_isLoadingOrders) ...[
            const SizedBox(height: 8),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }

  void _showStatsDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) {
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSoft,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'إحصائيات الحساب',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  childAspectRatio: 1.55,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _StatCard(
                      title: 'إجمالي الطلبات',
                      value: '$_ordersCount',
                      icon: Icons.shopping_bag_outlined,
                    ),
                    _StatCard(
                      title: 'قيد المراجعة',
                      value: '$_reviewingOrdersCount',
                      icon: Icons.manage_search_rounded,
                    ),
                    _StatCard(
                      title: 'قيد التجهيز',
                      value: '$_preparingOrdersCount',
                      icon: Icons.inventory_2_outlined,
                    ),
                    _StatCard(
                      title: 'جاهز للتسليم',
                      value: '$_readyForCourierOrdersCount',
                      icon: Icons.move_to_inbox_outlined,
                    ),
                    _StatCard(
                      title: 'قيد التوصيل',
                      value: '$_deliveringOrdersCount',
                      icon: Icons.local_shipping_outlined,
                    ),
                    _StatCard(
                      title: 'تم التوصيل',
                      value: '$_deliveredOrdersCount',
                      icon: Icons.verified_rounded,
                    ),
                    _StatCard(
                      title: 'راجع',
                      value: '$_returnedOrdersCount',
                      icon: Icons.assignment_return_outlined,
                    ),
                    _StatCard(
                      title: 'راجع جزئي',
                      value: '$_partialReturnedOrdersCount',
                      icon: Icons.keyboard_return_rounded,
                    ),
                    _StatCard(
                      title: 'الرصيد الكلي',
                      value: '${_formatMoney(_totalBalance)} د.ع',
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                    _StatCard(
                      title: 'الأرباح',
                      value: '${_formatMoney(_profitsTotal)} د.ع',
                      icon: Icons.trending_up_rounded,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCurrentBody() {
    _visitedBottomTabs.add(_currentBottomIndex);

    return IndexedStack(
      index: _currentBottomIndex,
      sizing: StackFit.expand,
      children: [
        _buildVisitedBottomTab(0, _buildHomeBody),
        _buildVisitedBottomTab(1, _buildCategoriesBody),
        _buildVisitedBottomTab(2, _buildCartBody),
        _buildVisitedBottomTab(3, _buildProfileBody),
        _buildVisitedBottomTab(4, _buildSupportBody),
      ],
    );
  }

  Widget _buildVisitedBottomTab(int index, Widget Function() builder) {
    if (!_visitedBottomTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    return builder();
  }

  Widget _buildSupportBody() {
    return SupportPage(
      effectiveAccountUserId: _effectiveAccountUserId,
    );
  }


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final showHomeFloatingActions = _currentBottomIndex == 0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Theme(
        data: theme.copyWith(
          textTheme: _withTajawalTextTheme(theme.textTheme),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _handleHomeScreenTap,
          child: Scaffold(
            backgroundColor: AppTheme.background,
            resizeToAvoidBottomInset: false,
            body: SafeArea(
              bottom: false,
              child: Stack(
                children: [
                  Column(
                    children: [
                      if (_currentBottomIndex == 0) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          child: _MainHomeHeader(
                            displayName: _profileFirstName(),
                            onOpenNotifications: _openNotificationsShade,
                            onOpenTablighat: _openTablighatShade,
                            unreadNotificationsCount: _notificationShadeUnreadCount,
                            unreadTablighatCount: _tablighatShadeUnreadCount,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ] else
                        const SizedBox(height: 8),
                      Expanded(child: _buildCurrentBody()),
                    ],
                  ),
                  PositionedDirectional(
                    start: 8,
                    bottom: 18 + bottomInset,
                    child: IgnorePointer(
                      ignoring: !showHomeFloatingActions,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: showHomeFloatingActions ? 1 : 0,
                        child: SizedBox(
                          width: 60,
                          height: 60,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned.fill(
                                child: Opacity(
                                  opacity: 0,
                                  child: QuickOrderFab(
                                    key: const ValueKey('quick_order_fab_fast'),
                                    onTap: () {},
                                    onSubmitted: _handleQuickOrderSubmitted,
                                    products: _quickOrderProducts,
                                    useSupabase: false,
                                    ownerUserId: _effectiveAccountUserId,
                                    ownerPhone: _effectiveAccountPhone,
                                    ownerFullName: _isEmployeeAccount &&
                                            _linkedOwnerFullName.trim().isNotEmpty
                                        ? _linkedOwnerFullName.trim()
                                        : _profileName(),
                                    ownerEmail: _currentUser?.email,
                                  ),
                                ),
                              ),
                              const IgnorePointer(
                                child: _FloatingActionIconButton(
                                  icon: Icons.bolt_rounded,
                                  backgroundColor: Color(0xFF30FF9C),
                                  iconColor: Color(0xFF0F5132),
                                  borderColor: Color(0xFF30FF9C),
                                  iconSize: 28,
                                  size: 60,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    end: 8,
                    bottom: 18 + bottomInset,
                    child: IgnorePointer(
                      ignoring: !showHomeFloatingActions,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: showHomeFloatingActions ? 1 : 0,
                        child: Opacity(
                          opacity: 0.76,
                          child: Transform.scale(
                            scale: 0.88,
                            alignment: Alignment.bottomCenter,
                            child: const TaleemDialogFab(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: _BottomBar(
              currentIndex: _currentBottomIndex,
              supportBadgeCount: _supportUnreadMessagesCount,
              onChanged: (index) {
                if (index == 0 && _currentBottomIndex == 0) {
                  _scrollHomeToTop();
                  return;
                }

                if (index == 4) {
                  _openSupportSheet();
                  return;
                }

                setState(() {
                  _currentBottomIndex = index;
                  _visitedBottomTabs.add(index);
                });
              },
            ),
          ),
        ),
      ),
    );
  }
}



class _MainHomeHeader extends StatelessWidget {
  final String displayName;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenTablighat;
  final int unreadNotificationsCount;
  final int unreadTablighatCount;

  const _MainHomeHeader({
    required this.displayName,
    required this.onOpenNotifications,
    required this.onOpenTablighat,
    required this.unreadNotificationsCount,
    required this.unreadTablighatCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft.withOpacity(0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppTheme.border.withOpacity(0.52),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _HomeBrandBlock(
              key: const ValueKey('home-brand-block'),
              displayName: displayName,
            ),
          ),
          const SizedBox(width: 5),
          _HeaderCrescentButton(
            icon: Icons.notifications_rounded,
            onTap: onOpenNotifications,
            badgeCount: unreadNotificationsCount,
          ),
          const SizedBox(width: 5),
          _HeaderCrescentButton(
            icon: Icons.campaign_outlined,
            iconColor: const Color(0xFF7C3AED),
            onTap: onOpenTablighat,
            badgeCount: unreadTablighatCount,
          ),
          const SizedBox(width: 5),
          const _BrandBadgeCircle(),
        ],
      ),
    );
  }
}


class _BrandBadgeCircle extends StatelessWidget {
  const _BrandBadgeCircle();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            AppTheme.primary.withOpacity(0.94),
            AppTheme.primaryDark,
          ],
        ),
        border: Border.all(
          color: Colors.white.withOpacity(0.86),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.12),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: const Text(
        'رزق',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: 10.8,
          letterSpacing: -0.15,
          fontFamily: _kAppFontFamily,
        ),
      ),
    );
  }
}


class _HeaderCrescentButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  final int badgeCount;
  final Color iconColor;

  const _HeaderCrescentButton({
    required this.icon,
    required this.onTap,
    required this.badgeCount,
    this.iconColor = AppTheme.primaryDark,
  });

  @override
  State<_HeaderCrescentButton> createState() => _HeaderCrescentButtonState();
}

class _HeaderCrescentButtonState extends State<_HeaderCrescentButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _opacityAnimation;
  late final Animation<double> _rotationAnimation;
  late final Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );

    _scaleAnimation = TweenSequence<double>(
      [
        TweenSequenceItem(
          tween: Tween<double>(begin: 0.72, end: 1.14)
              .chain(CurveTween(curve: Curves.easeOutBack)),
          weight: 48,
        ),
        TweenSequenceItem(
          tween: Tween<double>(begin: 1.14, end: 0.96)
              .chain(CurveTween(curve: Curves.easeOutCubic)),
          weight: 22,
        ),
        TweenSequenceItem(
          tween: Tween<double>(begin: 0.96, end: 1.0)
              .chain(CurveTween(curve: Curves.easeOutCubic)),
          weight: 30,
        ),
      ],
    ).animate(_controller);

    _opacityAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.42, curve: Curves.easeOut),
    );

    _rotationAnimation = Tween<double>(begin: -0.26, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.74, curve: Curves.easeOutBack),
      ),
    );

    _glowAnimation = TweenSequence<double>(
      [
        TweenSequenceItem(
          tween: Tween<double>(begin: 0.0, end: 1.0)
              .chain(CurveTween(curve: Curves.easeOut)),
          weight: 30,
        ),
        TweenSequenceItem(
          tween: Tween<double>(begin: 1.0, end: 0.0)
              .chain(CurveTween(curve: Curves.easeOutCubic)),
          weight: 70,
        ),
      ],
    ).animate(_controller);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(999),
          child: Ink(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(
                color: AppTheme.border.withOpacity(0.56),
                width: 1.0,
              ),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(
                  widget.icon,
                  size: 17,
                  color: widget.iconColor,
                ),
                if (widget.badgeCount > 0)
                  PositionedDirectional(
                    top: -5,
                    end: -5,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 16,
                        minHeight: 16,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE11D48),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white, width: 1.2),
                      ),
                      child: Text(
                        widget.badgeCount > 99 ? '99+' : '${widget.badgeCount}',
                        style: const TextStyle(
                          fontFamily: _kAppFontFamily,
                          color: Colors.white,
                          fontSize: 8.5,
                          height: 1,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      builder: (context, child) {
        return SizedBox(
          width: 32,
          height: 32,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: Transform.scale(
                    scale: 1 + (_glowAnimation.value * 0.58),
                    child: Opacity(
                      opacity: _glowAnimation.value * 0.34,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.primary.withOpacity(0.16),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Transform.rotate(
                angle: _rotationAnimation.value,
                child: Transform.scale(
                  scale: _scaleAnimation.value,
                  child: Opacity(
                    opacity: _opacityAnimation.value,
                    child: child,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}



class _NotificationsShadePanel extends StatelessWidget {
  final String title;
  final String allReadText;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptySubtitle;
  final String dismissHint;
  final List<_NotificationShadeItem> items;
  final bool isLoading;
  final String? error;
  final Future<void> Function() onRefresh;
  final Future<void> Function(_NotificationShadeItem item) onDismiss;
  final Future<void> Function(_NotificationShadeItem item) onTapItem;
  final ValueChanged<_NotificationShadeItem> onItemVisible;

  const _NotificationsShadePanel({
    required this.title,
    required this.allReadText,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.dismissHint,
    required this.items,
    required this.isLoading,
    required this.error,
    required this.onRefresh,
    required this.onDismiss,
    required this.onTapItem,
    required this.onItemVisible,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final panelHeight = math.max(360.0, size.height * 0.86);
    final unreadCount = items.where((item) => !item.isRead).length;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: panelHeight,
        ),
        child: Container(
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          decoration: const BoxDecoration(
            color: Color(0xFFF4F5F7),
            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4D7DD),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontFamily: _kAppFontFamily,
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.w900,
                                fontSize: 17,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              unreadCount > 0
                                  ? '$unreadCount غير مقروء'
                                  : allReadText,
                              style: const TextStyle(
                                fontFamily: _kAppFontFamily,
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      _NotificationsShadeIconButton(
                        icon: Icons.refresh_rounded,
                        onTap: isLoading ? null : onRefresh,
                      ),
                      const SizedBox(width: 8),
                      _NotificationsShadeIconButton(
                        icon: Icons.close_rounded,
                        onTap: () async => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                if (isLoading)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  const SizedBox(height: 2),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: onRefresh,
                    child: _buildBody(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (error != null && items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 36, 16, 24),
        children: [
          _NotificationsShadeEmptyState(
            icon: Icons.wifi_off_rounded,
            title: 'تعذر تحميل الإشعارات',
            subtitle: error!,
          ),
        ],
      );
    }

    if (items.isEmpty && !isLoading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 36, 16, 24),
        children: [
          _NotificationsShadeEmptyState(
            icon: emptyIcon,
            title: emptyTitle,
            subtitle: emptySubtitle,
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      itemCount: items.length + 1,
      separatorBuilder: (_, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Center(
              child: Text(
                dismissHint,
                style: const TextStyle(
                  fontFamily: _kAppFontFamily,
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 11.5,
                ),
              ),
            ),
          );
        }

        final item = items[index];
        return Dismissible(
          key: ValueKey('shade_${item.uniqueKey}_${item.createdAt.microsecondsSinceEpoch}'),
          direction: DismissDirection.horizontal,
          background: const _NotificationDismissBackground(isStart: true),
          secondaryBackground: const _NotificationDismissBackground(isStart: false),
          onDismissed: (_) => onDismiss(item),
          child: _NotificationShadeTile(
            item: item,
            onTap: () => onTapItem(item),
            onVisible: onItemVisible,
          ),
        );
      },
    );
  }
}

class _NotificationsShadeIconButton extends StatelessWidget {
  final IconData icon;
  final Future<void> Function()? onTap;

  const _NotificationsShadeIconButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap == null ? null : () => onTap!.call(),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.border.withOpacity(0.72)),
          ),
          child: Icon(icon, color: AppTheme.textPrimary, size: 19),
        ),
      ),
    );
  }
}

class _NotificationShadeTile extends StatefulWidget {
  final _NotificationShadeItem item;
  final VoidCallback onTap;
  final ValueChanged<_NotificationShadeItem> onVisible;

  const _NotificationShadeTile({
    required this.item,
    required this.onTap,
    required this.onVisible,
  });

  @override
  State<_NotificationShadeTile> createState() => _NotificationShadeTileState();
}

class _NotificationShadeTileState extends State<_NotificationShadeTile> {
  bool _isExpanded = false;

  @override
  void initState() {
    super.initState();
    _notifyVisibleIfUnread();
  }

  @override
  void didUpdateWidget(covariant _NotificationShadeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.uniqueKey != widget.item.uniqueKey ||
        oldWidget.item.isRead != widget.item.isRead) {
      _notifyVisibleIfUnread();
    }
  }

  void _notifyVisibleIfUnread() {
    if (widget.item.isRead) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.item.isRead) return;
      widget.onVisible(widget.item);
    });
  }

  bool get _canExpand {
    final text = widget.item.body.trim();
    return text.contains('\n') || text.length > 72;
  }

  void _toggleExpanded() {
    if (!_canExpand) {
      widget.onTap();
      return;
    }

    setState(() => _isExpanded = !_isExpanded);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isUnread = !item.isRead;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _toggleExpanded,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: isUnread ? const Color(0xFFEAF2FF) : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isUnread
                  ? AppTheme.primary.withOpacity(0.30)
                  : AppTheme.border.withOpacity(0.76),
              width: isUnread ? 1.2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isUnread ? 0.045 : 0.025),
                blurRadius: isUnread ? 14 : 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isUnread
                          ? AppTheme.primary.withOpacity(0.12)
                          : AppTheme.surfaceSoft,
                      border: Border.all(
                        color: isUnread
                            ? AppTheme.primary.withOpacity(0.22)
                            : AppTheme.border.withOpacity(0.62),
                      ),
                    ),
                    child: Icon(
                      item.icon,
                      size: 20,
                      color: isUnread ? AppTheme.primaryDark : AppTheme.textSecondary,
                    ),
                  ),
                  if (isUnread)
                    PositionedDirectional(
                      top: 1,
                      end: 0,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFE11D48),
                          border: Border.all(color: Colors.white, width: 1.4),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: _kAppFontFamily,
                              color: AppTheme.textPrimary,
                              fontWeight: isUnread ? FontWeight.w900 : FontWeight.w800,
                              fontSize: 13.6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _notificationShadeTimeLabel(item.createdAt),
                          style: const TextStyle(
                            fontFamily: _kAppFontFamily,
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w700,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 170),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: Text(
                        item.body.trim(),
                        maxLines: _isExpanded ? null : 1,
                        overflow: _isExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: _kAppFontFamily,
                          color: isUnread ? AppTheme.textPrimary : AppTheme.textSecondary,
                          fontWeight: isUnread ? FontWeight.w700 : FontWeight.w600,
                          height: 1.35,
                          fontSize: 12.2,
                        ),
                      ),
                    ),
                    if (_canExpand) ...[
                      const SizedBox(height: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _isExpanded = !_isExpanded),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _isExpanded ? 'عرض أقل' : 'عرض المزيد',
                              style: const TextStyle(
                                fontFamily: _kAppFontFamily,
                                color: AppTheme.primaryDark,
                                fontWeight: FontWeight.w900,
                                fontSize: 11.2,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              _isExpanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: AppTheme.primaryDark,
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (isUnread) ...[
                      const SizedBox(height: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.86),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppTheme.primary.withOpacity(0.18),
                          ),
                        ),
                        child: const Text(
                          'جديد',
                          style: TextStyle(
                            fontFamily: _kAppFontFamily,
                            color: AppTheme.primaryDark,
                            fontWeight: FontWeight.w900,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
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

class _NotificationDismissBackground extends StatelessWidget {
  final bool isStart;

  const _NotificationDismissBackground({required this.isStart});

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: isStart ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: const Color(0xFFE11D48),
        borderRadius: BorderRadius.circular(22),
      ),
      child: const Icon(
        Icons.delete_outline_rounded,
        color: Colors.white,
        size: 22,
      ),
    );
  }
}

class _NotificationsShadeEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _NotificationsShadeEmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border.withOpacity(0.74)),
      ),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.surfaceSoft,
              border: Border.all(color: AppTheme.border.withOpacity(0.72)),
            ),
            child: Icon(icon, color: AppTheme.primaryDark, size: 26),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
              height: 1.45,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

String _notificationShadeTimeLabel(DateTime createdAt) {
  final now = DateTime.now();
  final diff = now.difference(createdAt);

  if (diff.inSeconds < 60) return 'الآن';
  if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} د';
  if (diff.inHours < 24) return 'قبل ${diff.inHours} س';
  if (diff.inDays < 7) return 'قبل ${diff.inDays} يوم';

  final day = createdAt.day.toString().padLeft(2, '0');
  final month = createdAt.month.toString().padLeft(2, '0');
  return '$day/$month';
}

class _HomeBrandBlock extends StatelessWidget {
  final String displayName;

  const _HomeBrandBlock({
    super.key,
    required this.displayName,
  });

  @override
  Widget build(BuildContext context) {
    final safeName = displayName.trim().isEmpty ? 'المستخدم' : displayName.trim();

    return Container(
      key: key,
      height: 30,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Text(
        'مرحبا، $safeName',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 14.2,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.12,
          fontFamily: _kAppFontFamily,
          height: 1.0,
        ),
      ),
    );
  }
}


class _HomeSearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onTapOutside;

  const _HomeSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onTapOutside,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: key,
      height: 58,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: AppTheme.border.withOpacity(0.72),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        onTapOutside: (_) => onTapOutside(),
        textInputAction: TextInputAction.search,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontWeight: FontWeight.w800,
          fontSize: 15,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: 'ابحث هنا',
          hintStyle: const TextStyle(
            color: AppTheme.textSecondary,
            fontWeight: FontWeight.w700,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppTheme.textSecondary,
            size: 24,
          ),
          suffixIcon: controller.text.trim().isEmpty
              ? null
              : IconButton(
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppTheme.textSecondary,
                    size: 18,
                  ),
                ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        ),
      ),
    );
  }
}

class _HomeLoadMoreProductsButton extends StatelessWidget {
  final int visibleCount;
  final int totalCount;
  final VoidCallback onPressed;

  const _HomeLoadMoreProductsButton({
    required this.visibleCount,
    required this.totalCount,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: const Color(0xFFE8EEF4)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.035),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.rtl,
              children: [
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: AppTheme.primary,
                ),
                const SizedBox(width: 5),
                Text(
                  'عرض المزيد $visibleCount من $totalCount',
                  style: const TextStyle(
                    fontFamily: _kAppFontFamily,
                    color: AppTheme.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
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

class _HomeCategoryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _HomeCategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppTheme.textPrimary : Colors.white.withOpacity(0.54),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minWidth: 54, minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppTheme.textPrimary : AppTheme.border.withOpacity(0.82),
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : AppTheme.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 11.2,
            ),
          ),
        ),
      ),
    );
  }
}


class _HomeHeaderIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isActive;

  const _HomeHeaderIconButton({
    required this.icon,
    required this.onTap,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? AppTheme.primary.withOpacity(0.10) : Colors.white.withOpacity(0.92),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isActive ? AppTheme.primary : AppTheme.border.withOpacity(0.86),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            icon,
            color: isActive ? AppTheme.primary : AppTheme.textPrimary,
            size: 18,
          ),
        ),
      ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  final List<_DashboardMediaItem> items;
  final bool isLoading;
  final PageController pageController;
  final ValueListenable<int> currentIndexListenable;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onPrimaryTap;
  final VoidCallback onSecondaryTap;

  const _HeroBanner({
    required this.items,
    required this.isLoading,
    required this.pageController,
    required this.currentIndexListenable,
    required this.onPageChanged,
    required this.onPrimaryTap,
    required this.onSecondaryTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: const Color(0xFFEDE7E1),
        borderRadius: BorderRadius.circular(34),
        border: Border.all(
          color: Colors.white.withOpacity(0.72),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (isLoading && items.isEmpty)
            Container(
              color: Colors.white,
              alignment: Alignment.center,
              child: const CircularProgressIndicator(),
            )
          else if (items.isEmpty)
            _HeroEmptyPreview(
              onPrimaryTap: onPrimaryTap,
              onSecondaryTap: onSecondaryTap,
            )
          else
            PageView.builder(
              controller: pageController,
              itemCount: items.length,
              onPageChanged: onPageChanged,
              itemBuilder: (context, index) {
                return _HeroMediaSlide(item: items[index]);
              },
            ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.06),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withOpacity(0.18),
                  ],
                  stops: const [0.0, 0.24, 0.58, 1.0],
                ),
              ),
            ),
          ),
          if (items.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(.28),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withOpacity(0.10),
                    ),
                  ),
                  child: ValueListenableBuilder<int>(
                    valueListenable: currentIndexListenable,
                    builder: (context, currentIndex, _) {
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(items.length, (index) {
                          final isActive = index == currentIndex;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: isActive ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: isActive
                                  ? Colors.white
                                  : Colors.white.withOpacity(.45),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          );
                        }),
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Uri? _normalizeDashboardMediaLinkUri(String rawLink) {
  final raw = rawLink.trim();
  if (raw.isEmpty) return null;

  String normalized = raw;
  if (normalized.startsWith('@') && normalized.length > 1) {
    normalized = 'https://t.me/${normalized.substring(1)}';
  } else if (normalized.toLowerCase().startsWith('t.me/') ||
      normalized.toLowerCase().startsWith('telegram.me/') ||
      normalized.toLowerCase().startsWith('wa.me/')) {
    normalized = 'https://$normalized';
  }

  final parsed = Uri.tryParse(normalized);
  if (parsed == null) return null;

  if (parsed.scheme.trim().isEmpty) {
    return Uri.tryParse('https://$normalized');
  }

  return parsed;
}

Future<void> _openDashboardMediaLink(
  BuildContext context,
  String rawLink,
) async {
  final uri = _normalizeDashboardMediaLinkUri(rawLink);
  if (uri == null) {
    _showRizqTopToast(context, 'الرابط غير صالح');
    return;
  }

  try {
    final openedExternal = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (openedExternal) return;

    final openedDefault = await launchUrl(
      uri,
      mode: LaunchMode.platformDefault,
    );
    if (openedDefault) return;
  } catch (_) {}

  if (!context.mounted) return;
  _showRizqTopToast(context, 'تعذر فتح الرابط');
}

class _HeroMediaSlide extends StatelessWidget {
  final _DashboardMediaItem item;

  const _HeroMediaSlide({
    required this.item,
  });

  bool get _canRenderImage {
    final ext = item.extension.toLowerCase();
    return !item.isVideo &&
        {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'}.contains(ext);
  }

  @override
  Widget build(BuildContext context) {
    final content = _canRenderImage
        ? Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                item.mediaUrl,
                fit: BoxFit.cover,
                cacheWidth: 1080,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    color: const Color(0xFFF4EFEA),
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(),
                  );
                },
                errorBuilder: (_, __, ___) => _videoLikeFallback(),
              ),
            ],
          )
        : _videoLikeFallback();

    if (!item.hasLink) return content;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(_openDashboardMediaLink(context, item.linkUrl)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          content,
          PositionedDirectional(
            top: 12,
            start: 12,
            child: IgnorePointer(
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.22),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.18),
                  ),
                ),
                child: const Icon(
                  Icons.open_in_new_rounded,
                  color: Colors.white,
                  size: 17,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoLikeFallback() {
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!item.isVideo && item.mediaUrl.trim().isNotEmpty)
            Image.network(
              item.mediaUrl,
              fit: BoxFit.cover,
              cacheWidth: 1080,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  Colors.black.withOpacity(0.22),
                  Colors.black.withOpacity(0.58),
                ],
              ),
            ),
          ),
          Center(
            child: Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.10),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withOpacity(.25),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 44,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMediaTypeBadge extends StatelessWidget {
  final String label;
  final IconData icon;

  const _HeroMediaTypeBadge({
    required this.label,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(.28),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withOpacity(.12),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: Colors.white,
            size: 13,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 10.5,
              letterSpacing: .4,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroEmptyPreview extends StatelessWidget {
  final VoidCallback onPrimaryTap;
  final VoidCallback onSecondaryTap;

  const _HeroEmptyPreview({
    required this.onPrimaryTap,
    required this.onSecondaryTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFF4EEE8),
            Color(0xFFE8DED6),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(
            Icons.perm_media_rounded,
            size: 34,
            color: AppTheme.primary,
          ),
          SizedBox(height: 10),
          Text(
            'لا توجد وسائط حاليًا',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  const _HeroButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = filled ? const Color(0xFFF6A94D) : Colors.white.withOpacity(.18);
    final border = filled ? Colors.transparent : Colors.white24;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 16),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeWelcomeCard extends StatelessWidget {
  final String firstName;
  final String city;
  final int ordersCount;
  final int reviewingCount;

  const _HomeWelcomeCard({
    required this.firstName,
    required this.city,
    required this.ordersCount,
    required this.reviewingCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFF4F7FB),
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مرحبا $firstName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      city == 'غير محدد'
                          ? 'كل شيء جاهز حتى تبدأ طلبك بسرعة.'
                          : 'ابدأ من $city وشوف المنتجات المتاحة لك.',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                        height: 1.55,
                        fontSize: 13.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.waving_hand_rounded,
                  color: AppTheme.primary,
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _HomeInfoTile(
                  icon: Icons.receipt_long_rounded,
                  label: 'طلباتك',
                  value: '$ordersCount',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _HomeInfoTile(
                  icon: Icons.pending_actions_rounded,
                  label: 'قيد المراجعة',
                  value: '$reviewingCount',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HomeInfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _HomeInfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppTheme.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeQuickActionsStrip extends StatelessWidget {
  final VoidCallback onOrdersTap;
  final VoidCallback onWalletTap;
  final VoidCallback onCategoriesTap;
  final VoidCallback onSupportTap;

  const _HomeQuickActionsStrip({
    required this.onOrdersTap,
    required this.onWalletTap,
    required this.onCategoriesTap,
    required this.onSupportTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _HomeQuickActionButton(
            icon: Icons.receipt_long_rounded,
            label: 'طلباتي',
            onTap: onOrdersTap,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _HomeQuickActionButton(
            icon: Icons.account_balance_wallet_outlined,
            label: 'المحفظة',
            onTap: onWalletTap,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _HomeQuickActionButton(
            icon: Icons.widgets_outlined,
            label: 'الأقسام',
            onTap: onCategoriesTap,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _HomeQuickActionButton(
            icon: Icons.support_agent_rounded,
            label: 'الدعم',
            onTap: onSupportTap,
          ),
        ),
      ],
    );
  }
}

class _HomeQuickActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _HomeQuickActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Column(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: AppTheme.primary, size: 22),
              ),
              const SizedBox(height: 9),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.8,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeCategoriesShowcase extends StatelessWidget {
  final List<_CategoryCardData> items;
  final String Function(String title) getSubtitle;
  final int Function(String title) getCount;
  final ValueChanged<_CategoryCardData> onTap;

  const _HomeCategoriesShowcase({
    required this.items,
    required this.getSubtitle,
    required this.getCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final featured = items.take(2).toList(growable: false);
    final compact = items.skip(2).take(4).toList(growable: false);

    return Column(
      children: [
        if (featured.isNotEmpty)
          SizedBox(
            height: 188,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: featured.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final item = featured[index];
                return _HomeCategoryFeatureCard(
                  item: item,
                  subtitle: getSubtitle(item.title),
                  count: getCount(item.title),
                  onTap: () => onTap(item),
                );
              },
            ),
          ),
        if (compact.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: compact.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = compact[index];
                return _HomeCategoryCompactCard(
                  item: item,
                  count: getCount(item.title),
                  onTap: () => onTap(item),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _HomeCategoryFeatureCard extends StatelessWidget {
  final _CategoryCardData item;
  final String subtitle;
  final int count;
  final VoidCallback onTap;

  const _HomeCategoryFeatureCard({
    required this.item,
    required this.subtitle,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final gradient = _categoryGradient(item.title);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Ink(
          width: 268,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _CategoryCardCover(
                  coverUrl: item.coverUrl,
                  title: item.title,
                ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        gradient.first.withOpacity(0.32),
                        Colors.black.withOpacity(0.12),
                        Colors.black.withOpacity(0.58),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 14,
                  right: 14,
                  child: _CategoryCountBadge(count: count),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white.withOpacity(0.22)),
                        ),
                        child: Icon(
                          _iconForCategory(item.title),
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFE5E7EB),
                          fontWeight: FontWeight.w600,
                          fontSize: 12.6,
                          height: 1.45,
                        ),
                      ),
                    ],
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

class _HomeCategoryCompactCard extends StatelessWidget {
  final _CategoryCardData item;
  final int count;
  final VoidCallback onTap;

  const _HomeCategoryCompactCard({
    required this.item,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final gradient = _categoryGradient(item.title);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          width: 128,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: gradient,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  _iconForCategory(item.title),
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const Spacer(),
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 13.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                count > 0 ? '$count منتج' : 'تصفح القسم',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 11.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrendingSectionHeader extends StatelessWidget {
  final String title;
  final String actionLabel;
  final VoidCallback onTap;

  const _TrendingSectionHeader({
    required this.title,
    required this.onTap,
    this.actionLabel = 'المزيد',
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 19,
            ),
          ),
        ),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  actionLabel,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_left_rounded,
                  color: AppTheme.textSecondary,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}


class _CategoriesHeroBanner extends StatelessWidget {
  final int totalCategories;
  final int totalProducts;

  const _CategoriesHeroBanner({
    required this.totalCategories,
    required this.totalProducts,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 186,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [
            Color(0xFF0F172A),
            Color(0xFF172554),
            Color(0xFF1D4ED8),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D4ED8).withOpacity(.16),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -26,
            left: -22,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.07),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            bottom: -38,
            right: -12,
            child: Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.06),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.widgets_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'الأقسام',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 24,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                const Text(
                  'اختر القسم المناسب وابدأ التصفح.',
                  style: TextStyle(
                    color: Color(0xFFE5E7EB),
                    fontWeight: FontWeight.w600,
                    fontSize: 13.6,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _HeroMetricChip(
                        icon: Icons.grid_view_rounded,
                        label: 'الأقسام',
                        value: '$totalCategories',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _HeroMetricChip(
                        icon: Icons.inventory_2_rounded,
                        label: 'المنتجات',
                        value: '$totalProducts',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMetricChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _HeroMetricChip({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.14)),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFFE5E7EB),
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoriesIntroCard extends StatelessWidget {
  final int totalCategories;
  final int totalProducts;

  const _CategoriesIntroCard({
    required this.totalCategories,
    required this.totalProducts,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.widgets_rounded,
                  color: AppTheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الأقسام',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'الأقسام مرتبة حتى توصل للمنتج أسرع.',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11.8,
                        height: 1.38,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _CategoriesIntroStat(
                  label: 'عدد الأقسام',
                  value: totalCategories.toString(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CategoriesIntroStat(
                  label: 'عدد المنتجات',
                  value: totalProducts.toString(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoriesIntroStat extends StatelessWidget {
  final String label;
  final String value;

  const _CategoriesIntroStat({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.05),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.primary.withOpacity(0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 16.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoriesGridLoading extends StatelessWidget {
  const _CategoriesGridLoading();

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      itemCount: 6,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.88,
      ),
      itemBuilder: (context, index) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(21),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.08),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(21),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                child: Column(
                  children: [
                    Container(
                      height: 11,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 9,
                      width: 64,
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CategoriesSectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _CategoriesSectionHeader({
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.textPrimary,
            fontWeight: FontWeight.w900,
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: const TextStyle(
            color: AppTheme.textSecondary,
            fontWeight: FontWeight.w500,
            fontSize: 12.1,
            height: 1.42,
          ),
        ),
      ],
    );
  }
}

class _FeaturedCategoriesRail extends StatelessWidget {
  final List<_CategoryCardData> items;
  final String Function(String title) getSubtitle;
  final int Function(String title) getCount;
  final ValueChanged<_CategoryCardData> onTap;

  const _FeaturedCategoriesRail({
    required this.items,
    required this.getSubtitle,
    required this.getCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 208,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          return _FeaturedCategoryWideCard(
            title: item.title,
            coverUrl: item.coverUrl,
            subtitle: getSubtitle(item.title),
            productsCount: getCount(item.title),
            onTap: () => onTap(item),
          );
        },
      ),
    );
  }
}

class _FeaturedCategoryWideCard extends StatelessWidget {
  final String title;
  final String? coverUrl;
  final String subtitle;
  final int productsCount;
  final VoidCallback onTap;

  const _FeaturedCategoryWideCard({
    required this.title,
    required this.coverUrl,
    required this.subtitle,
    required this.productsCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 292,
      child: _CategoryCard(
        title: title,
        coverUrl: coverUrl,
        subtitle: subtitle,
        productsCount: productsCount,
        onTap: onTap,
        compact: false,
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  final String title;
  final String? coverUrl;
  final String subtitle;
  final int productsCount;
  final VoidCallback onTap;
  final bool compact;

  const _CategoryCard({
    required this.title,
    required this.coverUrl,
    required this.subtitle,
    required this.productsCount,
    required this.onTap,
    this.compact = true,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(21),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(21),
        child: Ink(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(21),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(21),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _CategoryCardCover(
                        coverUrl: coverUrl,
                        title: title,
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: _CategoryCountBadge(count: productsCount),
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.92),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.arrow_outward_rounded,
                            color: AppTheme.textPrimary,
                            size: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 11),
                  child: Column(
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: compact ? 14.0 : 15.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        productsCount > 0 ? '$productsCount منتج' : 'تصفح القسم',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: 11.2,
                        ),
                      ),
                      if (!compact) ...[
                        const SizedBox(height: 6),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.2,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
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

class _CategoryCountBadge extends StatelessWidget {
  final int count;

  const _CategoryCountBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        count > 0 ? '$count' : 'جديد',
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontWeight: FontWeight.w900,
          fontSize: 10.4,
        ),
      ),
    );
  }
}

class _CategoryCardCover extends StatelessWidget {
  final String? coverUrl;
  final String title;

  const _CategoryCardCover({
    required this.coverUrl,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    if (coverUrl == null || coverUrl!.trim().isEmpty) {
      return _placeholder();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.network(
          coverUrl!,
          fit: BoxFit.cover,
          cacheWidth: 560,
          cacheHeight: 420,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => _placeholder(),
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return _placeholder(showLoader: true);
          },
        ),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withOpacity(0.04),
                Colors.transparent,
                Colors.black.withOpacity(0.14),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _placeholder({bool showLoader = false}) {
    final gradient = _categoryGradient(title);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            gradient.first.withOpacity(0.92),
            gradient.last.withOpacity(0.92),
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -20,
            right: -16,
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.10),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            bottom: -22,
            left: -18,
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Center(
            child: showLoader
                ? const CircularProgressIndicator(color: Colors.white)
                : Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Icon(
                      _iconForCategory(title),
                      size: 24,
                      color: Colors.white,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmptyProductsState extends StatelessWidget {
  const _EmptyProductsState();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(
            Icons.inventory_2_outlined,
            color: AppTheme.primary,
            size: 42,
          ),
          SizedBox(height: 12),
          Text(
            'لا توجد نتائج حاليًا',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'جرّب كلمة مختلفة أو اختر قسمًا آخر.',
            style: TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorStateCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorStateCard({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Colors.redAccent,
            size: 34,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: 140,
            child: ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartEmptyState extends StatelessWidget {
  final VoidCallback onStartShopping;

  const _CartEmptyState({
    required this.onStartShopping,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 28, 22, 160),
        children: [
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: AppTheme.border),
              boxShadow: AppTheme.softShadow,
            ),
            child: Column(
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        AppTheme.primary.withOpacity(.16),
                        const Color(0xFF8B5CF6).withOpacity(.08),
                      ],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.shopping_bag_outlined,
                    color: AppTheme.primary,
                    size: 44,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'السلة فارغة',
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'أضف منتجاتك وأكمل الطلب بخطوات قليلة.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: const [
                    _MiniHintChip(icon: Icons.local_fire_department_outlined, label: 'الأكثر طلبًا'),
                    _MiniHintChip(icon: Icons.auto_awesome_outlined, label: 'مختارات لك'),
                    _MiniHintChip(icon: Icons.flash_on_outlined, label: 'طلب سريع'),
                  ],
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: onStartShopping,
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('ابدأ التصفح'),
                    style: ElevatedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class _CartLineItem extends StatelessWidget {
  final _CartItemModel item;
  final VoidCallback onTap;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  final VoidCallback onRemove;
  final ValueChanged<String?>? onSizeChanged;

  const _CartLineItem({
    required this.item,
    required this.onTap,
    required this.onIncrease,
    required this.onDecrease,
    required this.onRemove,
    this.onSizeChanged,
  });

  IconData _fallbackIcon() => _iconForCategory(item.product.category);

  String _secondaryLine() {
    final productCode = item.product.productCode?.trim();
    if (productCode != null && productCode.isNotEmpty) {
      return productCode;
    }

    final sku = item.product.sku.trim();
    if (sku.isNotEmpty) return sku;

    final category = item.product.category.trim();
    if (category.isNotEmpty) return category;

    return 'منتج في السلة';
  }

  String _selectedSizeLabel() {
    if (item.product.sizes.isEmpty) return '';
    final selected = item.selectedSizeId;
    if (selected == null || selected.trim().isEmpty) {
      return '';
    }

    for (final option in item.product.sizes) {
      if (option.id != selected) continue;
      final label = option.label.trim();
      final value = (option.value ?? '').trim();
      if (value.isEmpty || value == label) {
        return label;
      }
      if (label.isEmpty) {
        return value;
      }
      return '$label - $value';
    }

    return '';
  }

  @override
  Widget build(BuildContext context) {
    final hasDiscount = (item.product.oldPrice ?? 0) > item.product.salePrice;
    final selectedSizeLabel = _selectedSizeLabel();
    final hasSizes = item.product.sizes.isNotEmpty;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 86,
                    height: hasSizes ? 126 : 104,
                    color: const Color(0xFFF7F7F7),
                    child: item.product.imageUrls.isNotEmpty
                        ? Image.network(
                            item.product.imageUrls.first,
                            fit: BoxFit.cover,
                            cacheWidth: 180,
                            cacheHeight: 260,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.low,
                            errorBuilder: (_, __, ___) => _thumbFallback(),
                          )
                        : _thumbFallback(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: hasSizes ? 126 : 104,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                item.product.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15.2,
                                  height: 1.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Material(
                              color: AppTheme.surfaceSoft,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                onTap: onRemove,
                                borderRadius: BorderRadius.circular(12),
                                child: const Padding(
                                  padding: EdgeInsets.all(7),
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    color: Color(0xFFE11D48),
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _secondaryLine(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.2,
                          ),
                        ),
                        if (hasSizes) ...[
                          const SizedBox(height: 8),
                          Container(
                            height: 38,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceSoft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: (item.selectedSizeId ?? '').trim().isEmpty
                                    ? null
                                    : item.selectedSizeId,
                                isExpanded: true,
                                hint: const Text(
                                  'اختر القياس',
                                  style: TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  ),
                                ),
                                items: item.product.sizes
                                    .map(
                                      (option) => DropdownMenuItem<String>(
                                        value: option.id,
                                        child: Text(
                                          (() {
                                            final label = option.label.trim();
                                            final value = (option.value ?? '').trim();
                                            if (value.isEmpty || value == label) {
                                              return label;
                                            }
                                            if (label.isEmpty) {
                                              return value;
                                            }
                                            return '$label - $value';
                                          })(),
                                          style: const TextStyle(
                                            color: AppTheme.textPrimary,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: onSizeChanged,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  color: AppTheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (selectedSizeLabel.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              selectedSizeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w700,
                                fontSize: 11.8,
                              ),
                            ),
                          ),
                        const Spacer(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${_formatMoney(item.product.salePrice)} د.ع',
                                    style: const TextStyle(
                                      color: AppTheme.primary,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 16,
                                    ),
                                  ),
                                  if (hasDiscount)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Text(
                                        '${_formatMoney(item.product.oldPrice ?? 0)} د.ع',
                                        style: const TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                          decoration: TextDecoration.lineThrough,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            _QtyPill(
                              quantity: item.quantity,
                              onIncrease: onIncrease,
                              onDecrease: onDecrease,
                            ),
                          ],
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
    );
  }

  Widget _thumbFallback() {
    return Center(
      child: Icon(
        _fallbackIcon(),
        color: AppTheme.primary,
        size: 28,
      ),
    );
  }
}

class _QtyPill extends StatelessWidget {
  final int quantity;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  const _QtyPill({
    required this.quantity,
    required this.onIncrease,
    required this.onDecrease,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 116,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: onDecrease,
            child: const Icon(Icons.remove_rounded, size: 18),
          ),
          Expanded(
            child: Text(
              '$quantity',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          InkWell(
            onTap: onIncrease,
            child: const Icon(Icons.add_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}


class _CartOverviewCard extends StatelessWidget {
  final int itemsCount;
  final int uniqueItemsCount;
  final double subtotal;
  final VoidCallback onClear;

  const _CartOverviewCard({
    required this.itemsCount,
    required this.uniqueItemsCount,
    required this.subtotal,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Colors.white,
            AppTheme.primary.withOpacity(.04),
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'السلة',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'تأكد من المنتجات قبل الإرسال.',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onClear,
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('تفريغ'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MiniCartMetric(
                  title: 'العناصر',
                  value: '$itemsCount',
                  icon: Icons.shopping_bag_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniCartMetric(
                  title: 'المنتجات',
                  value: '$uniqueItemsCount',
                  icon: Icons.grid_view_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniCartMetric(
                  title: 'المجموع',
                  value: '${_formatMoney(subtotal)}',
                  icon: Icons.account_balance_wallet_outlined,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniCartMetric extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _MiniCartMetric({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.primary, size: 18),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _VariantChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? colorDot;
  final bool isWarning;

  const _VariantChip({
    required this.icon,
    required this.label,
    this.colorDot,
    this.isWarning = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isWarning ? const Color(0xFFB45309) : AppTheme.textPrimary;
    final bg = isWarning
        ? const Color(0xFFFFF7ED)
        : AppTheme.surfaceSoft;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (colorDot != null) ...[
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: colorDot,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.4),
              ),
            ),
            const SizedBox(width: 6),
          ] else ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniHintChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MiniHintChip({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppTheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _CouponIconBadge extends StatelessWidget {
  const _CouponIconBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Icon(
        Icons.local_offer_outlined,
        color: AppTheme.primary,
      ),
    );
  }
}

class _CartCheckoutBar extends StatelessWidget {
  final int itemsCount;
  final double total;
  final bool isLoading;
  final VoidCallback onCheckout;

  const _CartCheckoutBar({
    required this.itemsCount,
    required this.total,
    required this.isLoading,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.96),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppTheme.border),
          boxShadow: [
            ...AppTheme.softShadow,
            BoxShadow(
              color: Colors.black.withOpacity(.05),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$itemsCount قطعة',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatMoney(total)} د.ع',
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 56,
                child: ElevatedButton(
                  onPressed: isLoading ? null : onCheckout,
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: const Color(0xFF111111),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: isLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'إتمام الطلب',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(width: 8),
                            Icon(Icons.arrow_forward_rounded),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CouponBox extends StatelessWidget {
  final VoidCallback onTap;

  const _CouponBox({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.softShadow,
        ),
        child: const Row(
          children: [
            _CouponIconBadge(),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'عندك كود خصم؟',
                    style: TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'أدخل الكود وسيتم احتساب الخصم إن وجد.',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    );
  }
}


class _CartTotalsCard extends StatelessWidget {
  final double total;
  final double subtotal;
  final double deliveryFee;
  final double merchantProfit;
  final double baseCostTotal;
  final int itemsCount;
  final bool isLoading;
  final VoidCallback onCheckout;

  const _CartTotalsCard({
    required this.total,
    required this.subtotal,
    required this.deliveryFee,
    required this.merchantProfit,
    required this.baseCostTotal,
    required this.itemsCount,
    required this.isLoading,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'مراجعة التسعير',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$itemsCount قطعة ضمن الطلب',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          _TotalRow(
            title: 'قيمة الطلب بعد استبعاد التوصيل',
            value: '${_formatMoney(subtotal)} د.ع',
          ),
          const SizedBox(height: 10),
          _TotalRow(
            title: 'التوصيل المشمول ضمن الإجمالي',
            value: '${_formatMoney(deliveryFee)} د.ع',
          ),
          const SizedBox(height: 10),
          _TotalRow(
            title: 'صافي الربح المتوقع',
            value: '${_formatMoney(merchantProfit)} د.ع',
          ),
          const SizedBox(height: 10),
          _TotalRow(
            title: 'تكلفة المنتجات المسجلة',
            value: '${_formatMoney(baseCostTotal)} د.ع',
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 12),
          _TotalRow(
            title: 'الإجمالي المطلوب من الزبون',
            value: '${_formatMoney(total)} د.ع',
            isPrimary: true,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(
              onPressed: isLoading ? null : onCheckout,
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: const Color(0xFF111111),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'إتمام الطلب',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String title;
  final String value;
  final bool isPrimary;

  const _TotalRow({
    required this.title,
    required this.value,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isPrimary ? AppTheme.textPrimary : AppTheme.textSecondary;
    final weight = isPrimary ? FontWeight.w900 : FontWeight.w700;

    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            color: color,
            fontWeight: weight,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: isPrimary ? AppTheme.primary : color,
            fontWeight: weight,
          ),
        ),
      ],
    );
  }
}

class _EmployeeQuickActionsSection extends StatelessWidget {
  final Future<void> Function() onRefreshTap;
  final VoidCallback onSupportTap;

  const _EmployeeQuickActionsSection({
    required this.onRefreshTap,
    required this.onSupportTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'أدوات الموظف',
            style: TextStyle(
              fontFamily: _kAppFontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 16,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'تظهر لك الأدوات المسموحة فقط.',
            style: TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onSupportTap,
                  icon: const Icon(Icons.support_agent_rounded),
                  label: const Text(
                    'الدعم',
                    style: TextStyle(
                      fontFamily: _kAppFontFamily,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    side: const BorderSide(color: AppTheme.border),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => onRefreshTap(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text(
                    'تحديث',
                    style: TextStyle(
                      fontFamily: _kAppFontFamily,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatsOpenButton extends StatelessWidget {
  final VoidCallback onTap;

  const _StatsOpenButton({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.softShadow,
        ),
        child: Row(
          children: const [
            Icon(Icons.query_stats_rounded, color: AppTheme.primary),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'عرض الإحصائيات',
                style: TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    );
  }
}

class _MyOrdersOpenButton extends StatelessWidget {
  final VoidCallback onTap;

  const _MyOrdersOpenButton({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.softShadow,
        ),
        child: Row(
          children: const [
            Icon(Icons.assignment_rounded, color: AppTheme.primary),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'طلباتي',
                style: TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    );
  }
}

class _EmployeesOpenButton extends StatelessWidget {
  final VoidCallback onTap;

  const _EmployeesOpenButton({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.softShadow,
        ),
        child: Row(
          children: const [
            Icon(Icons.groups_2_outlined, color: AppTheme.primary),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'الموظفون',
                style: TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    );
  }
}


class _ProfileSectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const _ProfileSectionTitle({
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontFamily: _kAppFontFamily,
            color: AppTheme.textPrimary,
            fontWeight: FontWeight.w900,
            fontSize: 15.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: const TextStyle(
            fontFamily: _kAppFontFamily,
            color: AppTheme.textSecondary,
            height: 1.45,
            fontSize: 11.8,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _ProfileHeroCard extends StatelessWidget {
  final String name;
  final String phone;
  final String imageUrl;

  const _ProfileHeroCard({
    required this.name,
    required this.phone,
    required this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Colors.white,
            AppTheme.primary.withOpacity(0.05),
          ],
        ),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              _ProfileAvatar(imageUrl: imageUrl),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'حسابك',
                      style: TextStyle(
                        fontFamily: _kAppFontFamily,
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _kAppFontFamily,
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _kAppFontFamily,
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  final String imageUrl;

  const _ProfileAvatar({
    required this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl.trim().isNotEmpty;

    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            AppTheme.primary.withOpacity(0.95),
            AppTheme.primaryDark,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.18),
            blurRadius: 12,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      padding: const EdgeInsets.all(2),
      child: Container(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
        ),
        child: ClipOval(
          child: hasImage
              ? Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  cacheWidth: 150,
                  cacheHeight: 150,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                  errorBuilder: (_, __, ___) => _avatarFallback(),
                )
              : _avatarFallback(),
        ),
      ),
    );
  }

  Widget _avatarFallback() {
    return Container(
      color: AppTheme.primary.withOpacity(0.10),
      alignment: Alignment.center,
      child: const Icon(
        Icons.person_rounded,
        color: AppTheme.primary,
        size: 28,
      ),
    );
  }
}

class _ProfileFeatureChip extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _ProfileFeatureChip({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surfaceSoft,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border),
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
                child: Icon(icon, color: AppTheme.primary, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _kAppFontFamily,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.6,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileWideActionButton extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isDanger;
  final int badgeCount;

  const _ProfileWideActionButton({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isDanger = false,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final accent = isDanger ? const Color(0xFFD92D20) : AppTheme.primary;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: accent, size: 18),
                  ),
                  if (badgeCount > 0)
                    PositionedDirectional(
                      top: -6,
                      end: -6,
                      child: _NotificationCountBadge(count: badgeCount),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: _kAppFontFamily,
                        color: isDanger ? accent : AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 13.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _kAppFontFamily,
                        color: AppTheme.textSecondary,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        fontSize: 11.2,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_left_rounded,
                size: 19,
                color: accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileInfoMiniCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _ProfileInfoMiniCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppTheme.primary, size: 18),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 13.4,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileNoticeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _ProfileNoticeCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppTheme.primary.withOpacity(0.14),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppTheme.primary, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: _kAppFontFamily,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: const TextStyle(
                    fontFamily: _kAppFontFamily,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 11.8,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppTheme.primary, size: 20),
          ),
          const Spacer(),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12.2,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}


class _BottomBar extends StatelessWidget {
  final int currentIndex;
  final int supportBadgeCount;
  final ValueChanged<int> onChanged;

  const _BottomBar({
    required this.currentIndex,
    required this.supportBadgeCount,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(10, 6, 10, 6 + bottomInset),
      decoration: const BoxDecoration(
        color: AppTheme.background,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.92),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: AppTheme.border.withOpacity(0.68),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.045),
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            _BottomBarItem(
              label: 'الرئيسية',
              icon: Icons.home_rounded,
              selected: currentIndex == 0,
              onTap: () => onChanged(0),
            ),
            _BottomBarItem(
              label: 'الأقسام',
              icon: Icons.widgets_rounded,
              selected: currentIndex == 1,
              onTap: () => onChanged(1),
            ),
            _BottomBarItem(
              label: 'الدعم',
              icon: Icons.support_agent_rounded,
              selected: currentIndex == 4,
              badgeCount: supportBadgeCount,
              onTap: () => onChanged(4),
            ),
            _BottomBarItem(
              label: 'السلة',
              icon: Icons.shopping_bag_rounded,
              selected: currentIndex == 2,
              onTap: () => onChanged(2),
            ),
            _BottomBarItem(
              label: 'الحساب',
              icon: Icons.person_rounded,
              selected: currentIndex == 3,
              onTap: () => onChanged(3),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomBarItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  const _BottomBarItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppTheme.primary : Colors.transparent;
    final fg = selected ? Colors.white : AppTheme.textSecondary;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppTheme.primary.withOpacity(0.16),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, color: fg, size: 18),
                  if (badgeCount > 0)
                    PositionedDirectional(
                      top: -8,
                      end: -9,
                      child: _NotificationCountBadge(count: badgeCount),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w800,
                  fontSize: 10.2,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}



class _NotificationCountBadge extends StatelessWidget {
  final int count;

  const _NotificationCountBadge({
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : count.toString();

    return Container(
      constraints: const BoxConstraints(
        minWidth: 18,
        minHeight: 18,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFFF2F5F),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF2F5F).withOpacity(0.28),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontFamily: _kAppFontFamily,
          color: Colors.white,
          fontSize: 9.5,
          height: 1.0,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _FloatingActionIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color iconColor;
  final Color borderColor;
  final double size;
  final double iconSize;
  final int badgeCount;

  const _FloatingActionIconButton({
    required this.icon,
    this.onTap,
    required this.backgroundColor,
    required this.iconColor,
    required this.borderColor,
    this.size = 54,
    this.iconSize = 24,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: backgroundColor,
            shape: BoxShape.circle,
            border: Border.all(
              color: borderColor,
              width: 1.15,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.12),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: backgroundColor.withOpacity(0.22),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                icon,
                size: iconSize,
                color: iconColor,
              ),
              if (badgeCount > 0)
                PositionedDirectional(
                  top: -14,
                  end: -14,
                  child: _NotificationCountBadge(count: badgeCount),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickOrderMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _QuickOrderMetricCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.primary, size: 20),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _SupportSheet extends StatelessWidget {
  const _SupportSheet();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'المساندة',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: AppTheme.border),
                    boxShadow: AppTheme.softShadow,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Icon(
                          Icons.support_agent_rounded,
                          size: 34,
                          color: AppTheme.primary,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'المساندة',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'الدعم جاهز لخدمتك قريبًا.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          height: 1.7,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 42,
                        child: ElevatedButton.icon(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back_rounded),
                          label: const Text('رجوع'),
                        ),
                      ),
                    ],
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


class _CheckoutCustomerData {
  final String customerName;
  final String phone;
  final String? alternatePhone;
  final String governorate;
  final String city;
  final String? landmark;
  final String? processingNumber;
  final String? notes;
  final double finalPrice;
  final double deliveryFee;
  final double finalTotal;
  final String? sourcePageId;
  final String sourcePageName;
  final QuickOrderPaymentMethod paymentMethod;
  final String paymentMethodLabel;
  final double walletPaymentAmount;
  final double cashOnDeliveryAmount;
  final double walletAvailableBalance;

  const _CheckoutCustomerData({
    required this.customerName,
    required this.phone,
    required this.alternatePhone,
    required this.governorate,
    required this.city,
    required this.landmark,
    required this.processingNumber,
    required this.notes,
    required this.finalPrice,
    required this.deliveryFee,
    required this.finalTotal,
    required this.sourcePageId,
    required this.sourcePageName,
    this.paymentMethod = QuickOrderPaymentMethod.cashOnDelivery,
    this.paymentMethodLabel = 'نقداً عند الاستلام',
    this.walletPaymentAmount = 0,
    this.cashOnDeliveryAmount = 0,
    this.walletAvailableBalance = 0,
  });
}

class _CartPaymentSelection {
  final QuickOrderPaymentMethod method;
  final double walletAmount;
  final String partialAmountText;

  const _CartPaymentSelection({
    required this.method,
    required this.walletAmount,
    required this.partialAmountText,
  });
}

class _CartPaymentMethodSheet extends StatefulWidget {
  final QuickOrderPaymentMethod initialMethod;
  final double initialPartialAmount;
  final double finalTotal;
  final double walletBalance;
  final bool isLoadingWalletBalance;
  final String Function(double value) formatMoney;
  final void Function(String message) onValidationMessage;

  const _CartPaymentMethodSheet({
    required this.initialMethod,
    required this.initialPartialAmount,
    required this.finalTotal,
    required this.walletBalance,
    required this.isLoadingWalletBalance,
    required this.formatMoney,
    required this.onValidationMessage,
  });

  @override
  State<_CartPaymentMethodSheet> createState() => _CartPaymentMethodSheetState();
}

class _CartPaymentMethodSheetState extends State<_CartPaymentMethodSheet> {
  static const String _fontFamily = 'Tajawal';

  late QuickOrderPaymentMethod _method;
  late final TextEditingController _partialController;

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod;
    _partialController = TextEditingController(
      text: widget.initialPartialAmount > 0
          ? widget.formatMoney(widget.initialPartialAmount)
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
      _CartPaymentSelection(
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
        color: Color(0xFF15803D),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
                          '${widget.formatMoney(widget.finalTotal)} د.ع',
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
                            : 'رصيد المحفظة: ${widget.formatMoney(widget.walletBalance)} د.ع',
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
                            borderSide: const BorderSide(
                              color: AppTheme.primary,
                              width: 1.2,
                            ),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 7),
                      _greenLine(
                        'الرصيد ${widget.formatMoney(widget.walletBalance)} • الباقي ${widget.formatMoney(_cashAmount)}',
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
                              side: const BorderSide(color: AppTheme.border),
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

class _DeliveryStateOption {
  final String stateCode;
  final String stateName;

  const _DeliveryStateOption({
    required this.stateCode,
    required this.stateName,
  });

  String get displayLabel => stateName.trim().isEmpty ? stateCode : stateName;
}

class _DeliveryDistrictOption {
  final String stateCode;
  final String districtId;
  final String districtName;

  const _DeliveryDistrictOption({
    required this.stateCode,
    required this.districtId,
    required this.districtName,
  });

  String get displayLabel {
    final name = districtName.trim();
    final id = districtId.trim();
    if (name.isEmpty) return id;
    if (id.isEmpty) return name;
    return '$name - $id';
  }
}

class _CheckoutCustomerDialog extends StatefulWidget {
  final double subtotal;
  final double deliveryFee;
  final double discount;
  final double baseCostTotal;
  final int itemsCount;
  final String? effectiveAccountUserId;
  final String? effectiveAccountPhone;
  final String? effectiveAccountFullName;
  final String? effectiveAccountEmail;

  const _CheckoutCustomerDialog({
    required this.subtotal,
    required this.deliveryFee,
    required this.discount,
    required this.baseCostTotal,
    required this.itemsCount,
    this.effectiveAccountUserId,
    this.effectiveAccountPhone,
    this.effectiveAccountFullName,
    this.effectiveAccountEmail,
  });

  @override
  State<_CheckoutCustomerDialog> createState() =>
      _CheckoutCustomerDialogState();
}

class _CheckoutCustomerDialogState extends State<_CheckoutCustomerDialog> {
  static const String _fontFamily = 'Tajawal';
  static const String _storsPagesTable = 'stors_pages';
  static const String _storePagesRpc = 'get_store_pages_for_current_account';
  static const String _deliveryStatesTable = 'delivery_states';
  static const String _deliveryDistrictsTable = 'delivery_districts';
  static const List<String> _fallbackGovernorates = <String>[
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

  final SupabaseClient _sb = Supabase.instance.client;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _altPhone = TextEditingController();
  final _city = TextEditingController();
  final _landmark = TextEditingController();
  final _processingNumber = TextEditingController();
  final _notes = TextEditingController();
  final _finalPrice = TextEditingController();
  final _partialWalletPayment = TextEditingController();

  bool _isLoadingPages = true;
  bool _isLoadingDeliveryStates = true;
  bool _isLoadingDeliveryDistricts = false;
  bool _isLoadingWalletBalance = false;
  bool _isProcessingNumberEditable = false;
  bool _processingNumberWasChanged = false;
  String? _selectedPageId;
  String? _selectedFallbackGovernorate;
  String? _selectedGovernorateCode;
  String? _selectedDistrictId;
  QuickOrderPaymentMethod _paymentMethod = QuickOrderPaymentMethod.cashOnDelivery;
  double _walletAvailableBalance = 0;
  double _walletPaymentAmount = 0;
  List<_CheckoutStorePage> _pages = const [];
  List<_DeliveryStateOption> _deliveryStates = const [];
  List<_DeliveryDistrictOption> _deliveryDistricts = const [];

  double get _effectiveDeliveryFee {
    return widget.deliveryFee > 0
        ? widget.deliveryFee
        : _kFixedDeliveryFeeToCustomer;
  }

  double get _typedFinalTotalWithDelivery =>
      double.tryParse(_finalPrice.text.replaceAll(',', '').trim()) ?? 0;

  double get _finalTotalWithDelivery {
    final typedTotal = _typedFinalTotalWithDelivery;
    if (typedTotal > 0) return typedTotal;
    return widget.subtotal + _effectiveDeliveryFee - widget.discount;
  }

  double get _effectiveSubtotalWithoutDelivery {
    final subtotal = _finalTotalWithDelivery - _effectiveDeliveryFee + widget.discount;
    if (subtotal > 0) return subtotal;
    return 0;
  }

  double get _merchantProfitPreview {
    final profit = _finalTotalWithDelivery - widget.baseCostTotal - _effectiveDeliveryFee;
    return profit < 0 ? 0 : profit;
  }

  bool get _usesDeliveryReferenceData => _deliveryStates.isNotEmpty;

  _CheckoutStorePage? get _selectedPage {
    for (final page in _pages) {
      if (page.id == _selectedPageId) return page;
    }
    return null;
  }

  _DeliveryStateOption? get _selectedGovernorateOption {
    for (final state in _deliveryStates) {
      if (state.stateCode == _selectedGovernorateCode) return state;
    }
    return null;
  }

  _DeliveryDistrictOption? get _selectedDistrictOption {
    for (final district in _deliveryDistricts) {
      if (district.districtId == _selectedDistrictId) return district;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _finalPrice.addListener(_handleFinalPriceChanged);
    _setProcessingNumberText(_defaultProcessingNumber());
    _loadPages();
    _loadDeliveryReferenceData();
    _loadWalletBalance();
  }

  void _handleFinalPriceChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _finalPrice.removeListener(_handleFinalPriceChanged);
    _name.dispose();
    _phone.dispose();
    _altPhone.dispose();
    _city.dispose();
    _landmark.dispose();
    _processingNumber.dispose();
    _notes.dispose();
    _finalPrice.dispose();
    _partialWalletPayment.dispose();
    super.dispose();
  }

  Future<void> _loadDeliveryReferenceData() async {
    try {
      setState(() => _isLoadingDeliveryStates = true);

      final response = await _sb
          .from(_deliveryStatesTable)
          .select('state_code, state_name')
          .eq('is_active', true)
          .order('state_name', ascending: true);

      final states = (response as List)
          .whereType<Map>()
          .map((raw) => Map<String, dynamic>.from(raw))
          .map((row) => _DeliveryStateOption(
                stateCode: _firstFilled([
                  row['state_code'],
                  row['stateCode'],
                ]),
                stateName: _firstFilled([
                  row['state_name'],
                  row['stateName'],
                ]),
              ))
          .where((item) => item.stateCode.trim().isNotEmpty)
          .toList(growable: false);

      if (!mounted) return;

      String? matchedGovernorateCode;
      final selectedFallback = (_selectedFallbackGovernorate ?? '').trim();
      if (selectedFallback.isNotEmpty) {
        final normalizedFallback = _normalizeSubmittedGovernorate(selectedFallback);
        for (final state in states) {
          if (_normalizeSubmittedGovernorate(state.stateName) == normalizedFallback) {
            matchedGovernorateCode = state.stateCode;
            break;
          }
        }
      }

      setState(() {
        _deliveryStates = states;
        _selectedGovernorateCode = matchedGovernorateCode;
      });

      if (matchedGovernorateCode != null && matchedGovernorateCode.trim().isNotEmpty) {
        await _loadDistrictsForState(matchedGovernorateCode);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deliveryStates = const [];
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingDeliveryStates = false);
      }
    }
  }

  Future<void> _loadDistrictsForState(String? stateCode) async {
    final safeStateCode = (stateCode ?? '').trim();
    if (safeStateCode.isEmpty) {
      if (!mounted) return;
      setState(() {
        _deliveryDistricts = const [];
        _selectedDistrictId = null;
      });
      return;
    }

    try {
      setState(() {
        _isLoadingDeliveryDistricts = true;
        _deliveryDistricts = const [];
        _selectedDistrictId = null;
      });

      final response = await _sb
          .from(_deliveryDistrictsTable)
          .select('state_code, district_id, district_name')
          .eq('state_code', safeStateCode)
          .eq('is_active', true)
          .order('district_name', ascending: true);

      final districts = (response as List)
          .whereType<Map>()
          .map((raw) => Map<String, dynamic>.from(raw))
          .map((row) => _DeliveryDistrictOption(
                stateCode: _firstFilled([
                  row['state_code'],
                  row['stateCode'],
                ]),
                districtId: _firstFilled([
                  row['district_id'],
                  row['districtId'],
                ]),
                districtName: _firstFilled([
                  row['district_name'],
                  row['districtName'],
                ]),
              ))
          .where((item) => item.districtId.trim().isNotEmpty)
          .toList(growable: false);

      if (!mounted) return;
      setState(() {
        _deliveryDistricts = districts;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deliveryDistricts = const [];
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingDeliveryDistricts = false);
      }
    }
  }

  Future<void> _loadPages() async {
    try {
      setState(() => _isLoadingPages = true);

      final currentUser = _sb.auth.currentUser;
      if (currentUser == null) {
        if (!mounted) return;
        setState(() {
          _pages = const [];
          _isLoadingPages = false;
        });
        return;
      }

      final rows = await _loadStorePageRows(currentUser);
      final pages = <_CheckoutStorePage>[];

      for (final row in rows) {
        if (!_rowMatchesOwnerContext(row)) {
          continue;
        }
        final page = _CheckoutStorePage.fromMap(row);
        if (page.title.trim().isEmpty) continue;
        pages.add(page);
      }

      final unique = <String, _CheckoutStorePage>{};
      for (final page in pages) {
        final key = page.id.trim().isNotEmpty ? page.id.trim() : page.title.trim();
        unique[key] = page;
      }

      if (!mounted) return;
      final resolvedPages = unique.values.toList();
      setState(() {
        _pages = resolvedPages;
        if (resolvedPages.length == 1) {
          _selectedPageId = resolvedPages.first.id;
        } else if (_selectedPageId != null &&
            resolvedPages.every((page) => page.id != _selectedPageId)) {
          _selectedPageId = null;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pages = const [];
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingPages = false);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _loadStorePageRowsViaRpc() async {
    try {
      final ownerUserId = (widget.effectiveAccountUserId ?? '').trim();
      final ownerPhone = (widget.effectiveAccountPhone ?? '').trim();
      final ownerFullName = (widget.effectiveAccountFullName ?? '').trim();
      final ownerEmail = (widget.effectiveAccountEmail ?? '').trim();

      final response = await _sb.rpc(
        _storePagesRpc,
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

  Future<List<Map<String, dynamic>>> _loadStorePageRows(User currentUser) async {
    final ownerId = (widget.effectiveAccountUserId ?? '').trim();
    final ownerPhoneCandidates = _expandLookupPhones(widget.effectiveAccountPhone);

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
        final key = _firstFilled([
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
            .from(_storsPagesTable)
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
        .from(_storsPagesTable)
        .select()
        .order('created_at', ascending: false);

    if (response is! List) return const [];

    return response
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  String _firstFilled(List<dynamic> values) {
    for (final value in values) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  String _normalizeLookupText(dynamic value) {
    return (value ?? '').toString().trim().toLowerCase();
  }

  String _normalizeLookupPhone(dynamic value) {
    var digits = (value ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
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
    final ownerId = _normalizeLookupText(widget.effectiveAccountUserId);
    final ownerTextKeys = <String>{
      _normalizeLookupText(widget.effectiveAccountFullName),
      _normalizeLookupText(widget.effectiveAccountEmail),
    }..removeWhere((e) => e.isEmpty);
    final ownerPhoneKeys = <String>{
      ..._expandLookupPhones(widget.effectiveAccountPhone),
    }..removeWhere((e) => e.isEmpty);

    final hasOwnerContext = ownerId.isNotEmpty || ownerTextKeys.isNotEmpty || ownerPhoneKeys.isNotEmpty;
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

  Future<void> _loadWalletBalance() async {
    if (!mounted) return;

    setState(() => _isLoadingWalletBalance = true);

    try {
      final fallbackUserId = _sb.auth.currentUser?.id ?? '';
      final walletUserId = (widget.effectiveAccountUserId ?? '').trim().isNotEmpty
          ? (widget.effectiveAccountUserId ?? '').trim()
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
      final available = _asDouble(data['available_balance'] ?? data['balance']);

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
        return 'محفظة ${_formatMoney(walletAmount)} • نقداً ${_formatMoney(cashAmount)}';
      case QuickOrderPaymentMethod.cashOnDelivery:
      default:
        return 'نقداً عند الاستلام';
    }
  }

  String _composeNotesWithPayment({
    required String userNotes,
    required double finalTotal,
    required double walletAmount,
    required double cashAmount,
  }) {
    final buffer = StringBuffer();
    final trimmedUserNotes = userNotes.trim();

    if (trimmedUserNotes.isNotEmpty) {
      buffer.writeln(trimmedUserNotes);
    }

    buffer.write('طريقة الدفع: ${_paymentMethodLabel(_paymentMethod)}');

    if (_paymentMethod != QuickOrderPaymentMethod.cashOnDelivery) {
      buffer.write(' - مدفوع من المحفظة: ${_formatMoney(walletAmount)} د.ع');
      buffer.write(' - المتبقي عند الاستلام: ${_formatMoney(cashAmount)} د.ع');
      buffer.write(' - إجمالي الطلب: ${_formatMoney(finalTotal)} د.ع');
    }

    return buffer.toString().trim();
  }

  bool _validatePaymentSelection(double finalTotal) {
    if (_paymentMethod == QuickOrderPaymentMethod.cashOnDelivery) return true;

    if (finalTotal <= 0) {
      _showRizqTopToast(context, 'أدخل مبلغ الطلب قبل اختيار الدفع من المحفظة');
      return false;
    }

    if (_paymentMethod == QuickOrderPaymentMethod.fullWallet) {
      if (_walletAvailableBalance < finalTotal) {
        _showRizqTopToast(context, 'رصيد المحفظة لا يغطي مبلغ الطلب الكامل');
        return false;
      }
      return true;
    }

    final walletAmount = _walletPaymentAmount;
    if (walletAmount <= 0) {
      _showRizqTopToast(context, 'أدخل مبلغ الدفع الجزئي من المحفظة');
      return false;
    }

    if (walletAmount > _walletAvailableBalance) {
      _showRizqTopToast(context, 'مبلغ الدفع الجزئي أكبر من رصيد المحفظة');
      return false;
    }

    if (walletAmount >= finalTotal) {
      _showRizqTopToast(context, 'للدفع الكامل اختَر دفع كامل من المحفظة');
      return false;
    }

    return true;
  }

  Future<void> _openPaymentMethodSheet(double finalTotal) async {
    FocusScope.of(context).unfocus();

    while (_isLoadingWalletBalance) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (!mounted) return;
    }

    await _loadWalletBalance();
    if (!mounted) return;

    final result = await showModalBottomSheet<_CartPaymentSelection>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return _CartPaymentMethodSheet(
          initialMethod: _paymentMethod,
          initialPartialAmount: _walletPaymentAmount,
          finalTotal: finalTotal,
          walletBalance: _walletAvailableBalance,
          isLoadingWalletBalance: _isLoadingWalletBalance,
          formatMoney: _formatMoney,
          onValidationMessage: (message) {
            _showRizqTopToast(context, message);
          },
        );
      },
    );

    if (!mounted || result == null) return;

    setState(() {
      _paymentMethod = result.method;
      _walletPaymentAmount = result.method == QuickOrderPaymentMethod.partialWallet
          ? result.walletAmount
          : 0;
      _partialWalletPayment.text =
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
                      fontSize: 12.8,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  if (hasWalletPayment) ...[
                    const SizedBox(height: 2),
                    Text(
                      _paymentSummaryText(finalTotal),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 10.8,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (hasWalletPayment)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF15803D).withOpacity(0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${_formatMoney(walletAmount)} / ${_formatMoney(cashAmount)}',
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 10.2,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF15803D),
                  ),
                ),
              ),
            const SizedBox(width: 6),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: AppTheme.textSecondary,
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildCheckoutPricingReviewCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  color: AppTheme.primary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مراجعة التسعير',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 14.5,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'تفاصيل المبلغ قبل إرسال الطلب',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        color: AppTheme.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F766E).withOpacity(0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'شامل التوصيل',
                  style: TextStyle(
                    fontFamily: _fontFamily,
                    color: Color(0xFF0F766E),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _pricingReviewRow(
            'إجمالي القطع',
            '${widget.itemsCount}',
          ),
          const SizedBox(height: 8),
          _pricingReviewRow(
            'تكلفة المنتجات المسجلة',
            '${_formatMoney(widget.baseCostTotal)} د.ع',
          ),
          const SizedBox(height: 8),
          _pricingReviewRow(
            'قيمة الطلب بعد استبعاد التوصيل',
            '${_formatMoney(_effectiveSubtotalWithoutDelivery)} د.ع',
          ),
          const SizedBox(height: 8),
          _pricingReviewRow(
            'التوصيل المشمول ضمن الإجمالي',
            '${_formatMoney(_effectiveDeliveryFee)} د.ع',
            valueColor: const Color(0xFF7C3AED),
          ),
          const SizedBox(height: 8),
          _pricingReviewRow(
            'صافي الربح المتوقع',
            '${_formatMoney(_merchantProfitPreview)} د.ع',
            valueColor: const Color(0xFF059669),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          _pricingReviewRow(
            'الإجمالي المطلوب من الزبون',
            '${_formatMoney(_finalTotalWithDelivery)} د.ع',
            isPrimary: true,
          ),
        ],
      ),
    );
  }

  Widget _pricingReviewRow(
    String title,
    String value, {
    bool isPrimary = false,
    Color? valueColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontFamily: _fontFamily,
              color: isPrimary ? AppTheme.textPrimary : AppTheme.textSecondary,
              fontSize: isPrimary ? 13.2 : 12,
              fontWeight: isPrimary ? FontWeight.w900 : FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          value,
          style: TextStyle(
            fontFamily: _fontFamily,
            color: valueColor ?? (isPrimary ? AppTheme.primary : AppTheme.textPrimary),
            fontSize: isPrimary ? 14.2 : 12.5,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  String _formatMoney(double value) {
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

  String _normalizeText(String value) {
    return value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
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
  String _phoneDigitsForExactValidation(String? value) {
    return _normalizeArabicDigits(value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  }

  String? _validateRequiredPhone11Digits(String? value) {
    final digits = _phoneDigitsForExactValidation(value);
    if (digits.length != 11) {
      return 'رقم الهاتف يجب أن يكون 11 رقم بالضبط';
    }
    return null;
  }

  String? _validateOptionalPhone11Digits(String? value) {
    final digits = _phoneDigitsForExactValidation(value);
    if (digits.isEmpty) return null;
    if (digits.length != 11) {
      return 'رقم الهاتف الاحتياطي يجب أن يكون 11 رقم بالضبط';
    }
    return null;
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

  String? _normalizeSubmittedProcessingNumber(String value, {required String fallbackPhone}) {
    final cleaned = _normalizeArabicDigits(value).trim();
    if (cleaned.isNotEmpty) {
      final digitsOnly = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
      return digitsOnly.isNotEmpty ? digitsOnly : cleaned;
    }

    return fallbackPhone.isEmpty ? null : fallbackPhone;
  }

  String _defaultProcessingNumber() {
    final effectivePhone = _normalizeSubmittedPhone(widget.effectiveAccountPhone ?? '');
    if (effectivePhone.isNotEmpty) return effectivePhone;

    final currentUser = _sb.auth.currentUser;
    final metadata = currentUser?.userMetadata ?? const <String, dynamic>{};

    for (final value in <Object?>[
      currentUser?.phone,
      metadata['phone'],
      metadata['phone_number'],
      metadata['mobile'],
    ]) {
      final normalized = _normalizeSubmittedPhone(value?.toString() ?? '');
      if (normalized.isNotEmpty) return normalized;
    }

    return '';
  }

  void _setProcessingNumberText(String value) {
    final next = _normalizeSubmittedPhone(value);
    if (_processingNumber.text == next) return;

    _processingNumber.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _toggleProcessingNumberEdit() {
    final defaultNumber = _defaultProcessingNumber();

    if (_isProcessingNumberEditable) {
      final current = _normalizeSubmittedPhone(_processingNumber.text);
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
      if (_processingNumber.text.trim().isEmpty) {
        _setProcessingNumberText(defaultNumber);
      }
    });
  }

  InputDecoration _dropdownDecoration({
    required String label,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(
        fontFamily: _fontFamily,
        color: AppTheme.textSecondary,
      ),
      prefixIcon: Icon(icon, color: AppTheme.primary),
      filled: true,
      fillColor: AppTheme.surfaceSoft,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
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
        borderSide: const BorderSide(color: AppTheme.primary, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.red, width: 1.4),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    int maxLines = 1,
    String? Function(String?)? validator,
    String? hintText,
    List<TextInputFormatter>? inputFormatters,
    bool readOnly = false,
    ValueChanged<String>? onChanged,
    Widget? suffixIcon,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      inputFormatters: inputFormatters,
      readOnly: readOnly,
      onChanged: onChanged,
      textDirection: TextDirection.rtl,
      style: const TextStyle(
        fontFamily: _fontFamily,
        color: AppTheme.textPrimary,
        fontSize: 14,
      ),
      decoration: _dropdownDecoration(label: label, icon: icon).copyWith(
        hintText: hintText,
        suffixIcon: suffixIcon,
        hintStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: AppTheme.textSecondary,
        ),
      ),
      validator: validator,
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    if (_pages.isNotEmpty && (_selectedPageId == null || _selectedPageId!.trim().isEmpty)) {
      _showRizqTopToast(context, 'اختر البيج');
      return;
    }

    if (_usesDeliveryReferenceData) {
      if ((_selectedGovernorateCode ?? '').trim().isEmpty) {
        _showRizqTopToast(context, 'اختر المحافظة');
        return;
      }

      if ((_selectedDistrictId ?? '').trim().isEmpty) {
        _showRizqTopToast(context, 'اختر المنطقة');
        return;
      }
    } else if ((_selectedFallbackGovernorate ?? '').trim().isEmpty) {
      _showRizqTopToast(context, 'اختر المحافظة');
      return;
    }

    final finalTotalWithDelivery = _finalTotalWithDelivery;
    final subtotalWithoutDelivery = _effectiveSubtotalWithoutDelivery;
    if (finalTotalWithDelivery <= 0 || subtotalWithoutDelivery <= 0) {
      _showRizqTopToast(context, 'أدخل المبلغ مع التوصيل');
      return;
    }

    if (!_validatePaymentSelection(finalTotalWithDelivery)) return;

    final walletAmount = _resolvedWalletPaymentAmount(finalTotalWithDelivery);
    final cashOnDeliveryAmount =
        _resolvedCashOnDeliveryAmount(finalTotalWithDelivery);
    final composedNotes = _composeNotesWithPayment(
      userNotes: _notes.text,
      finalTotal: finalTotalWithDelivery,
      walletAmount: walletAmount,
      cashAmount: cashOnDeliveryAmount,
    );

    final selectedStorePage = _selectedPage;
    final normalizedPhone = _normalizeSubmittedPhone(_phone.text);

    String normalizedGovernorate;
    String normalizedCity;

    if (_usesDeliveryReferenceData) {
      final selectedState = _selectedGovernorateOption!;
      final selectedDistrict = _selectedDistrictOption!;
      normalizedGovernorate = _normalizeSubmittedGovernorate(selectedState.stateName);
      normalizedCity = _normalizeSubmittedCity(selectedDistrict.districtId);
    } else {
      normalizedGovernorate = _normalizeSubmittedGovernorate(_selectedFallbackGovernorate!);
      normalizedCity = _normalizeSubmittedCity(_city.text);
    }

    Navigator.pop(
      context,
      _CheckoutCustomerData(
        customerName: _name.text.trim(),
        phone: normalizedPhone,
        alternatePhone: _normalizeOptionalSubmittedPhone(_altPhone.text),
        governorate: normalizedGovernorate,
        city: normalizedCity,
        landmark: _landmark.text.trim().isEmpty ? null : _landmark.text.trim(),
        processingNumber: _normalizeSubmittedProcessingNumber(
          _processingNumber.text,
          fallbackPhone: normalizedPhone,
        ),
        notes: composedNotes.isEmpty ? null : composedNotes,
        finalPrice: subtotalWithoutDelivery,
        deliveryFee: _effectiveDeliveryFee,
        finalTotal: finalTotalWithDelivery,
        sourcePageId: selectedStorePage?.id,
        sourcePageName: selectedStorePage?.title ?? '',
        paymentMethod: _paymentMethod,
        paymentMethodLabel: _paymentMethodLabel(_paymentMethod),
        walletPaymentAmount: walletAmount,
        cashOnDeliveryAmount: cashOnDeliveryAmount,
        walletAvailableBalance: _walletAvailableBalance,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'إتمام الطلب',
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 19,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_isLoadingPages)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      value: _selectedPageId,
                      style: const TextStyle(
                        fontFamily: _fontFamily,
                        color: AppTheme.textPrimary,
                        fontSize: 14,
                      ),
                      items: _pages
                          .map(
                            (page) => DropdownMenuItem<String>(
                              value: page.id,
                              child: Text(
                                page.title,
                                style: const TextStyle(fontFamily: _fontFamily),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _pages.isEmpty
                          ? null
                          : (value) {
                              setState(() => _selectedPageId = value);
                            },
                      decoration: _dropdownDecoration(
                        label: 'البيج',
                        icon: Icons.campaign_outlined,
                      ).copyWith(
                        hintText: _pages.isEmpty ? 'لا توجد صفحات مضافة' : 'اختر البيج',
                        hintStyle: const TextStyle(
                          fontFamily: _fontFamily,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _buildTextField(
                    controller: _name,
                    label: 'اسم الزبون',
                    icon: Icons.person_outline_rounded,
                    validator: (value) => (value ?? '').trim().isEmpty ? 'اكتب اسم الزبون' : null,
                  ),
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _phone,
                    label: 'رقم الهاتف',
                    icon: Icons.call_outlined,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]')),
                      LengthLimitingTextInputFormatter(11),
                    ],
                    validator: _validateRequiredPhone11Digits,
                  ),
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _altPhone,
                    label: 'رقم هاتف احتياطي',
                    icon: Icons.phone_callback_outlined,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]')),
                      LengthLimitingTextInputFormatter(11),
                    ],
                    validator: _validateOptionalPhone11Digits,
                  ),
                  const SizedBox(height: 12),
                  if (_isLoadingDeliveryStates)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  else if (_usesDeliveryReferenceData) ...[
                    _CheckoutSearchableDropdownField(
                      value: _selectedGovernorateCode,
                      title: 'اختيار المحافظة',
                      emptyMessage: 'لا توجد محافظات مطابقة للبحث',
                      items: _deliveryStates
                          .map(
                            (state) => _CheckoutSearchableDropdownItem(
                              value: state.stateCode,
                              label: state.displayLabel,
                              searchText: '${state.stateName} ${state.stateCode}',
                            ),
                          )
                          .toList(),
                      onChanged: (value) async {
                        if (value == _selectedGovernorateCode) return;
                        setState(() {
                          _selectedGovernorateCode = value;
                          _selectedDistrictId = null;
                        });
                        await _loadDistrictsForState(value);
                      },
                      decoration: _dropdownDecoration(
                        label: 'المحافظة',
                        icon: Icons.map_outlined,
                      ).copyWith(
                        hintText: 'اختر المحافظة',
                        hintStyle: const TextStyle(
                          fontFamily: _fontFamily,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_isLoadingDeliveryDistricts)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSoft,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else
                      _CheckoutSearchableDropdownField(
                        value: _selectedDistrictId,
                        title: 'اختيار المنطقة',
                        emptyMessage: 'لا توجد مناطق مطابقة للبحث',
                        enabled: _selectedGovernorateCode != null &&
                            _deliveryDistricts.isNotEmpty,
                        items: _deliveryDistricts
                            .map(
                              (district) => _CheckoutSearchableDropdownItem(
                                value: district.districtId,
                                label: district.displayLabel,
                                searchText:
                                    '${district.districtName} ${district.districtId} ${district.stateCode}',
                              ),
                            )
                            .toList(),
                        onChanged: _deliveryDistricts.isEmpty
                            ? null
                            : (value) {
                                setState(() => _selectedDistrictId = value);
                              },
                        decoration: _dropdownDecoration(
                          label: 'المنطقة',
                          icon: Icons.location_city_outlined,
                        ).copyWith(
                          hintText: _selectedGovernorateCode == null
                              ? 'اختر المحافظة أولًا'
                              : (_deliveryDistricts.isEmpty
                                  ? 'لا توجد مناطق لهذا الاختيار'
                                  : 'اختر المنطقة'),
                          hintStyle: const TextStyle(
                            fontFamily: _fontFamily,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                  ] else ...[
                    _CheckoutSearchableDropdownField(
                      value: _selectedFallbackGovernorate,
                      title: 'اختيار المحافظة',
                      emptyMessage: 'لا توجد محافظات مطابقة للبحث',
                      items: _fallbackGovernorates
                          .map(
                            (item) => _CheckoutSearchableDropdownItem(
                              value: item,
                              label: item,
                              searchText: item,
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setState(() => _selectedFallbackGovernorate = value);
                      },
                      decoration: _dropdownDecoration(
                        label: 'المحافظة',
                        icon: Icons.map_outlined,
                      ).copyWith(
                        hintText: 'اختر المحافظة',
                        hintStyle: const TextStyle(
                          fontFamily: _fontFamily,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildTextField(
                      controller: _city,
                      label: 'المنطقة',
                      icon: Icons.location_city_outlined,
                      validator: (value) => _normalizeSubmittedCity(value ?? '').isEmpty
                          ? 'اكتب المنطقة'
                          : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _landmark,
                    label: 'أقرب نقطة دالة',
                    icon: Icons.place_outlined,
                    validator: (value) => (value ?? '').trim().isEmpty ? 'اكتب أقرب نقطة دالة' : null,
                  ),
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _processingNumber,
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
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _notes,
                    label: 'ملاحظات',
                    icon: Icons.notes_rounded,
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  _buildTextField(
                    controller: _finalPrice,
                    label: 'المبلغ مع التوصيل',
                    icon: Icons.payments_outlined,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      const _ThousandsSeparatorInputFormatter(),
                    ],
                    validator: (value) {
                      final price = double.tryParse((value ?? '').replaceAll(',', '').trim()) ?? 0;
                      return price > 0 ? null : 'أدخل المبلغ مع التوصيل بشكل صحيح';
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildPaymentMethodSelector(_finalTotalWithDelivery),
                  const SizedBox(height: 12),
                  _buildCheckoutPricingReviewCard(),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'إلغاء',
                            style: TextStyle(fontFamily: _fontFamily),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _submit,
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'إرسال الطلب',
                            style: TextStyle(fontFamily: _fontFamily),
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
    );
  }
}


class _CheckoutSearchableDropdownItem {
  final String value;
  final String label;
  final String searchText;

  const _CheckoutSearchableDropdownItem({
    required this.value,
    required this.label,
    this.searchText = '',
  });
}

class _CheckoutSearchableDropdownField extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String? value;
  final String title;
  final String emptyMessage;
  final List<_CheckoutSearchableDropdownItem> items;
  final ValueChanged<String>? onChanged;
  final InputDecoration decoration;
  final String? Function(String?)? validator;
  final bool enabled;

  const _CheckoutSearchableDropdownField({
    required this.value,
    required this.title,
    required this.emptyMessage,
    required this.items,
    required this.onChanged,
    required this.decoration,
    this.validator,
    this.enabled = true,
  });

  _CheckoutSearchableDropdownItem? _selectedItem(String? selectedValue) {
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
        return _CheckoutSearchableDropdownSheet(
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
          borderRadius: BorderRadius.circular(16),
          onTap: canOpen ? () => _openPicker(context, fieldState) : null,
          child: InputDecorator(
            isEmpty: false,
            decoration: decoration.copyWith(
              enabled: canOpen,
              errorText: fieldState.errorText,
              suffixIcon: Icon(
                Icons.search_rounded,
                color: canOpen ? AppTheme.primary : AppTheme.textSecondary,
                size: 18,
              ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 38,
              ),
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
                fontSize: 14,
                fontWeight:
                    selectedLabel.isEmpty ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CheckoutSearchableDropdownSheet extends StatefulWidget {
  final String title;
  final String emptyMessage;
  final List<_CheckoutSearchableDropdownItem> items;
  final String? selectedValue;

  const _CheckoutSearchableDropdownSheet({
    required this.title,
    required this.emptyMessage,
    required this.items,
    required this.selectedValue,
  });

  @override
  State<_CheckoutSearchableDropdownSheet> createState() =>
      _CheckoutSearchableDropdownSheetState();
}

class _CheckoutSearchableDropdownSheetState
    extends State<_CheckoutSearchableDropdownSheet> {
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

  List<_CheckoutSearchableDropdownItem> get _filteredItems {
    final query = _normalizeSearchText(_controller.text);
    if (query.isEmpty) return widget.items;

    final tokens = query
        .split(' ')
        .where((item) => item.trim().isNotEmpty)
        .toList(growable: false);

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
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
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
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 38,
                    ),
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
                              visualDensity: const VisualDensity(
                                horizontal: -2,
                                vertical: -2,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 0,
                              ),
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
                                  fontWeight:
                                      selected ? FontWeight.w900 : FontWeight.w700,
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
    final normalizedDigits = _normalizeInputDigits(newValue.text);
    if (normalizedDigits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    final formatted = _formatDigitsWithCommas(normalizedDigits);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  static String _normalizeInputDigits(String value) {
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

    var text = value;
    arabicToEnglishDigits.forEach((from, to) {
      text = text.replaceAll(from, to);
    });

    return text.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static String _formatDigitsWithCommas(String digits) {
    final cleaned = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final chars = cleaned.split('').reversed.toList();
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

class _CheckoutStorePage {
  final String id;
  final String title;
  final String subtitle;

  const _CheckoutStorePage({
    required this.id,
    required this.title,
    this.subtitle = '',
  });

  factory _CheckoutStorePage.fromMap(Map<String, dynamic> map) {
    final title = _firstFilled([
      map['title'],
      map['name'],
      map['page_name'],
      map['store_name'],
      map['label'],
      map['username'],
      map['username_or_link'],
      map['page_handle'],
      map['link'],
      map['url'],
    ]);

    final subtitle = _firstFilled([
      map['username'],
      map['username_or_link'],
      map['page_handle'],
      map['phone'],
      map['owner_phone'],
      map['account_phone'],
      map['email'],
      map['slug'],
      map['link'],
      map['url'],
    ]);

    return _CheckoutStorePage(
      id: (map['id'] ?? '').toString().trim(),
      title: title.isEmpty ? 'صفحة بدون اسم' : title,
      subtitle: subtitle,
    );
  }
}

DateTime _bestProductDate(Map<String, dynamic> map) {
  final values = [
    map['updated_at'],
    map['created_at'],
    map['added_date'],
  ];

  for (final value in values) {
    final parsed = DateTime.tryParse((value ?? '').toString().trim());
    if (parsed != null) return parsed;
  }

  return DateTime.fromMillisecondsSinceEpoch(0);
}

String _firstFilled(List<dynamic> values) {
  for (final value in values) {
    final text = (value ?? '').toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}


class _DialogInput extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final int minLines;
  final int maxLines;

  const _DialogInput({
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
    this.validator,
    this.onChanged,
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
      minLines: minLines,
      maxLines: maxLines,
      style: const TextStyle(
        fontFamily: _fontFamily,
        color: AppTheme.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: AppTheme.textSecondary,
        ),
        errorStyle: const TextStyle(fontFamily: _fontFamily),
        prefixIcon: Icon(icon, color: AppTheme.primary),
        filled: true,
        fillColor: AppTheme.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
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
          borderSide: const BorderSide(color: AppTheme.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Colors.red),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Colors.red, width: 1.4),
        ),
      ),
    );
  }
}

String _asString(dynamic value, {String fallback = ''}) {
  final text = _coerceSimpleString(value);
  return text ?? fallback;
}

String? _asNullableString(dynamic value) {
  return _coerceSimpleString(value);
}

double _asDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.replaceAll(',', '').trim()) ?? 0;
  }
  return 0;
}

double? _asNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.replaceAll(',', '').trim());
  }
  return null;
}

int _asInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    return int.tryParse(value.replaceAll(',', '').trim()) ?? 0;
  }
  return 0;
}

bool _asBool(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final text = value.trim().toLowerCase();
    return text == 'true' || text == '1' || text == 'yes';
  }
  return false;
}

List<String> _asStringList(dynamic value) {
  if (value is! List) return const [];

  final result = <String>[];
  for (final item in value) {
    final text = _coerceSimpleString(item);
    if (text != null && text.isNotEmpty) {
      result.add(text);
    }
  }
  return result;
}

String? _coerceSimpleString(dynamic value) {
  if (value == null) return null;
  if (value is String) {
    final text = value.trim();
    return text.isEmpty ? null : text;
  }
  if (value is num || value is bool || value is DateTime) {
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }
  return null;
}

String _asResolvedSku(Map<String, dynamic> map) {
  return _firstNonEmptyString([
        map['sku'],
        map['product_code'],
        map['productCode'],
        map['code'],
      ]) ??
      '';
}

String? _asResolvedProductCode(Map<String, dynamic> map) {
  return _firstNonEmptyString([
    map['product_code'],
    map['productCode'],
    map['sku'],
    map['code'],
  ]);
}

double? _asResolvedExplicitPurchasePrice(Map<String, dynamic> map) {
  return _firstNonNullDouble([
    map['purchase_price'],
    map['purchasePrice'],
    map['cost_price'],
    map['costPrice'],
  ]);
}

List<Map<String, dynamic>> _asResolvedMediaItems(Map<String, dynamic> map) {
  final dynamic raw = map['media_items'] ?? map['mediaItems'] ?? map['media'];
  if (raw is! List) return const [];

  final items = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is Map) {
      items.add(Map<String, dynamic>.from(item));
    }
  }
  return items;
}

double? _asResolvedPurchasePrice(Map<String, dynamic> map) {
  return _firstNonNullDouble([
    map['wholesale_price'],
    map['purchase_price'],
    map['purchasePrice'],
    map['cost_price'],
    map['costPrice'],
  ]);
}

List<String> _asResolvedImageUrls(Map<String, dynamic> map) {
  final mediaUrls = _extractMediaUrls(
    map['media_items'] ?? map['mediaItems'] ?? map['media'],
  );
  if (mediaUrls.isNotEmpty) return mediaUrls;

  final imageUrls = _asStringList(
    map['image_urls'] ?? map['imageUrls'] ?? map['images'],
  );
  if (imageUrls.isNotEmpty) return imageUrls;

  final singleUrl = _firstNonEmptyString([
    map['image_url'],
    map['imageUrl'],
    map['cover_image_url'],
    map['coverImageUrl'],
    map['thumbnail_url'],
    map['thumbnailUrl'],
    map['preview_url'],
    map['previewUrl'],
    map['poster_url'],
    map['posterUrl'],
  ]);

  return singleUrl == null ? const [] : [singleUrl];
}

List<String> _extractMediaUrls(dynamic value) {
  if (value is! List) return const [];

  final urls = <String>[];
  for (final item in value) {
    final url = _extractMediaUrl(item);
    if (url != null && url.trim().isNotEmpty) {
      urls.add(url.trim());
    }
  }
  return urls;
}

String? _extractMediaUrl(dynamic item) {
  if (item == null) return null;

  if (item is String) {
    final text = item.trim();
    return text.isEmpty ? null : text;
  }

  if (item is! Map) return null;

  final rawMap = Map<Object?, Object?>.from(item as Map);
  final map = <String, dynamic>{};
  rawMap.forEach((key, value) {
    final normalizedKey = key?.toString();
    if (normalizedKey != null && normalizedKey.isNotEmpty) {
      map[normalizedKey] = value;
    }
  });

  final type = _asNullableString(
        map['type'] ?? map['media_type'] ?? map['mediaType'],
      )?.toLowerCase() ??
      '';

  final thumbnail = _firstNonEmptyString([
    map['thumbnail_url'],
    map['thumbnailUrl'],
    map['preview_url'],
    map['previewUrl'],
    map['image_url'],
    map['imageUrl'],
    map['poster_url'],
    map['posterUrl'],
  ]);

  final directUrl = _firstNonEmptyString([
    map['url'],
    map['media_url'],
    map['mediaUrl'],
    map['file_url'],
    map['fileUrl'],
    map['path'],
    map['src'],
  ]);

  if (type.contains('video')) {
    return thumbnail;
  }

  if (directUrl != null && _isVideoExtension(_extractExtension(directUrl))) {
    return thumbnail;
  }

  return thumbnail ?? directUrl;
}

String? _firstNonEmptyString(List<dynamic> values) {
  for (final value in values) {
    final text = _asNullableString(value);
    if (text != null && text.isNotEmpty) {
      return text;
    }
  }
  return null;
}

double? _firstNonNullDouble(List<dynamic> values) {
  for (final value in values) {
    final number = _asNullableDouble(value);
    if (number != null) {
      return number;
    }
  }
  return null;
}

List<ProductVariantOption> _variantOptionsFromJson(
  dynamic value, {
  required bool isColor,
}) {
  if (value is! List) return const [];

  return value.map<ProductVariantOption>((item) {
    final map = Map<String, dynamic>.from(item as Map);
    final colorHex = _asNullableString(map['color_hex']);
    return ProductVariantOption(
      id: _asString(
        map['id'],
        fallback: _asString(
          map['value'],
          fallback: _asString(
            map['label'],
            fallback: _asString(
              map['name'],
              fallback: '${isColor ? 'color' : 'size'}_${DateTime.now().microsecondsSinceEpoch}',
            ),
          ),
        ),
      ),
      label: _asString(
        map['label'],
        fallback: _asString(
          map['name'],
          fallback: _asString(
            map['value'],
            fallback: isColor ? 'لون' : 'مقاس',
          ),
        ),
      ),
      value: _asNullableString(map['value']),
      color: colorHex != null && colorHex.trim().isNotEmpty
          ? _parseHexColor(colorHex)
          : null,
      isAvailable: _asBool(map['is_available']),
      stockQty: _asInt(map['stock_qty']),
      reservedQty: _asInt(map['reserved_qty']),
      code: _asNullableString(map['code']),
    );
  }).toList();
}

Color? _parseHexColor(String? hex) {
  if (hex == null || hex.trim().isEmpty) return null;
  final cleaned = hex.replaceAll('#', '').trim();
  if (cleaned.length != 6 && cleaned.length != 8) return null;

  final normalized = cleaned.length == 6 ? 'FF$cleaned' : cleaned;
  final value = int.tryParse(normalized, radix: 16);
  if (value == null) return null;

  return Color(value);
}

_OrderStatus _statusFromString(String value) {
  switch (value.trim().toLowerCase()) {
    case 'preparing':
    case 'processing':
    case 'in_preparation':
      return _OrderStatus.preparing;
    case 'ready_for_courier':
    case 'ready_for_delivery':
    case 'ready_to_ship':
      return _OrderStatus.readyForCourier;
    case 'delivering':
    case 'in_delivery':
      return _OrderStatus.delivering;
    case 'delivered':
    case 'completed':
      return _OrderStatus.delivered;
    case 'returned':
    case 'deferred':
    case 'return':
      return _OrderStatus.returned;
    case 'partial_returned':
    case 'returned_partial':
    case 'partial_return':
    case 'partial_returned_order':
    case 'rejected':
      return _OrderStatus.partialReturned;
    default:
      return _OrderStatus.reviewing;
  }
}

const List<String> _iraqGovernorates = [
  'بغداد',
  'البصرة',
  'نينوى',
  'أربيل',
  'النجف',
  'كربلاء',
  'الأنبار',
  'ذي قار',
  'السليمانية',
  'بابل',
  'ديالى',
  'كركوك',
  'صلاح الدين',
  'واسط',
  'ميسان',
  'الديوانية',
  'دهوك',
  'المثنى',
];


String _formatMoney(double value) {
  final whole = value.round().toString();
  final buffer = StringBuffer();
  for (int i = 0; i < whole.length; i++) {
    final reverseIndex = whole.length - i;
    buffer.write(whole[i]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}

String _extractExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot == -1 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

bool _isVideoExtension(String extension) {
  final ext = extension.trim().toLowerCase();
  return ext == 'mp4' ||
      ext == 'mov' ||
      ext == 'avi' ||
      ext == 'mkv' ||
      ext == 'webm' ||
      ext == 'm4v' ||
      ext == '3gp';
}

Color _hexToColorSafe(String hex) {
  final cleaned = hex.replaceAll('#', '').trim();
  if (cleaned.length == 6) {
    return Color(int.parse('FF$cleaned', radix: 16));
  }
  if (cleaned.length == 8) {
    return Color(int.parse(cleaned, radix: 16));
  }
  return const Color(0xFF6D5DF6);
}

IconData _iconFromCategoryKey(String key) {
  switch (key) {
    case 'checkroom_rounded':
      return Icons.checkroom_rounded;
    case 'spa_rounded':
      return Icons.spa_rounded;
    case 'devices_other_rounded':
      return Icons.devices_other_rounded;
    case 'chair_rounded':
      return Icons.chair_rounded;
    case 'favorite_rounded':
      return Icons.favorite_rounded;
    case 'watch_rounded':
      return Icons.watch_rounded;
    case 'fitness_center_rounded':
      return Icons.fitness_center_rounded;
    case 'card_giftcard_rounded':
      return Icons.card_giftcard_rounded;
    case 'shopping_bag_rounded':
      return Icons.shopping_bag_rounded;
    case 'diamond_rounded':
      return Icons.diamond_rounded;
    case 'toys_rounded':
      return Icons.toys_rounded;
    case 'phone_iphone_rounded':
      return Icons.phone_iphone_rounded;
    case 'menu_book_rounded':
      return Icons.menu_book_rounded;
    case 'face_retouching_natural_rounded':
      return Icons.face_retouching_natural_rounded;
    case 'kitchen_rounded':
      return Icons.kitchen_rounded;
    case 'category_rounded':
    default:
      return Icons.category_rounded;
  }
}

IconData _iconForCategory(String category) {
  final text = category.trim().toLowerCase();
  if (text.contains('ملابس') || text.contains('fashion') || text.contains('dress')) {
    return Icons.checkroom_outlined;
  }
  if (text.contains('عطر') || text.contains('perfume')) {
    return Icons.local_florist_outlined;
  }
  if (text.contains('إلكترون') || text.contains('phone') || text.contains('tech')) {
    return Icons.devices_other_outlined;
  }
  if (text.contains('منزل') || text.contains('kitchen') || text.contains('home')) {
    return Icons.chair_outlined;
  }
  if (text.contains('أطفال') || text.contains('baby') || text.contains('kids')) {
    return Icons.toys_outlined;
  }
  if (text.contains('جمال') || text.contains('beauty') || text.contains('makeup')) {
    return Icons.face_retouching_natural_outlined;
  }
  return Icons.inventory_2_outlined;
}

List<Color> _categoryGradient(String category) {
  final text = category.trim().toLowerCase();
  if (text.contains('ملابس') || text.contains('fashion')) {
    return const [Color(0xFF6D28D9), Color(0xFF9333EA)];
  }
  if (text.contains('عطر') || text.contains('perfume')) {
    return const [Color(0xFFEA580C), Color(0xFFF59E0B)];
  }
  if (text.contains('إلكترون') || text.contains('tech')) {
    return const [Color(0xFF0F766E), Color(0xFF14B8A6)];
  }
  if (text.contains('منزل') || text.contains('home')) {
    return const [Color(0xFF2563EB), Color(0xFF60A5FA)];
  }
  return const [Color(0xFF111827), Color(0xFF374151)];
}