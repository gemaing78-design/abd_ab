import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../../fav_page.dart';
import '../models/product_details_model.dart';

typedef ProductDetailsAddToCartCallback = void Function(
  ProductDetailsModel product,
  int quantity,
  String? selectedColorId,
  String? selectedSizeId,
);

enum _MediaFilter {
  all,
  images,
  videos,
}

Uint8List? _rizqEncodeJpgOnWorker(Map<String, Object?> args) {
  final rawBytes = args['bytes'];
  if (rawBytes is! Uint8List || rawBytes.isEmpty) return null;

  final rawQuality = args['quality'];
  final quality = rawQuality is int ? rawQuality.clamp(1, 100).toInt() : 88;

  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;

  final encoded = img.encodeJpg(decoded, quality: quality);
  if (encoded.isEmpty) return null;

  return Uint8List.fromList(encoded);
}

class ProductDetailsPage extends StatefulWidget {
  final ProductDetailsModel product;
  final ProductDetailsAddToCartCallback? onAddToCart;

  const ProductDetailsPage({
    super.key,
    required this.product,
    this.onAddToCart,
  });

  @override
  State<ProductDetailsPage> createState() => _ProductDetailsPageState();
}

class _ProductDetailsPageState extends State<ProductDetailsPage> {
  static const Color _pageBg = Color(0xFFE6D8D4);
  static const Color _heroBg = Color(0xFFF0B8B0);
  static const Color _detailsCard = Color(0xFFF2E4E0);
  static const Color _tileBg = Color(0xFFEDE3E0);
  static const Color _thumbBg = Color(0xFFF3D2CC);
  static const Color _thumbBorder = Color(0xFFE8C2BC);
  static const Color _textPrimary = Color(0xFF2F2B2C);
  static const Color _textSecondary = Color(0xFF9B8E8B);
  static const Color _actionBg = Color(0xFFF1B6AF);
  static const Color _actionText = Color(0xFF241F20);
  static const Color _activeThumb = Color(0xFF294F86);
  static const Color _danger = Color(0xFFD56B72);
  static const String _fontFamily = 'Tajawal';
  static const int _maxFastImageCacheEntries = 42;
  static const int _maxFastImageCacheBytes = 24 * 1024 * 1024;
  static const int _maxFastDiskCacheBytes = 420 * 1024 * 1024;
  static const String _fastDiskCacheFolderName = 'rizq_product_details_media_cache';
  static const String _sharedCardDiskCacheFolderName = 'rizq_product_images_cache';
  // مهم: صفحة التفاصيل تعرض preview_url / thumbnail_url / poster_url الفعلية من Storage أولاً.
  // لا نستخدم Supabase render/image نهائياً لأن التحويل كسر عرض الصور سابقاً.
  // الصور المصغرة المعتمدة هي ملفات حقيقية داخل __generated_thumbs بروابط object/public.
  static const bool _useSupabaseImageTransformations = false;
  static const int _sharedCardPreviewWidth = 420;
  static const int _sharedCardPreviewHeight = 420;
  static const int _sharedCardPreviewQuality = 68;
  static String? _sharedCardDiskCachePath;
  static Future<Directory?>? _sharedCardDiskCacheDirectoryFuture;
  static String? _fastDiskCachePath;
  static Future<Directory?>? _fastDiskCacheDirectoryFuture;
  static final Map<String, File> _sharedCardPreviewFileCache = <String, File>{};
  static final Map<String, Uint8List> _fastMediaBytesCache =
      <String, Uint8List>{};
  static final Map<String, Future<Uint8List>> _fastMediaLoadFutures =
      <String, Future<Uint8List>>{};
  static final Map<String, String> _fastMediaFilePathCache = <String, String>{};
  static final Map<String, Future<File?>> _fastMediaFileLoadFutures =
      <String, Future<File?>>{};
  static const MethodChannel _nativeMediaSaver =
      MethodChannel('rizq/native_media_saver');
  static const int _mainMediaCacheWidth = 960;
  static const int _posterMediaCacheWidth = 760;
  static const int _thumbMediaCacheSize = 180;

  late final PageController _pageController;
  final GlobalKey _mainMediaCaptureKey = GlobalKey();

  int _currentMediaIndex = 0;
  int _quantity = 1;
  final List<_LocalDetailsStockReservation> _localStockReservations = [];
  bool _isFavorite = false;
  bool _isFavoriteBusy = false;
  bool _isDownloading = false;
  double? _downloadProgress;
  _MediaFilter _mediaFilter = _MediaFilter.all;

  ProductDetailsModel? _cachedMediaItemsProduct;
  String? _cachedMediaItemsSelectedSizeId;
  List<_ResolvedMediaItem>? _cachedMediaItems;
  List<_ResolvedMediaItem>? _cachedVisibleMediaItems;
  List<_ResolvedMediaItem>? _cachedVisibleMediaSource;
  _MediaFilter? _cachedVisibleMediaFilter;

  String? _selectedColorId;
  String? _selectedSizeId;

  VideoPlayerController? _videoController;
  int? _activeVideoIndex;
  String? _activeVideoUrl;
  int _videoPrepareToken = 0;
  bool _isVideoInitializing = false;
  bool _videoPlaybackRequested = false;

  bool _isInitialMainMediaReady = false;
  int _initialMainMediaReadinessToken = 0;
  String? _initialMainMediaReadinessKey;
  final Map<String, Size> _mainMediaNaturalSizes = <String, Size>{};

  ProductDetailsModel get product => widget.product;

  List<ProductVariantOption> get _colorOptions =>
      product.colors.toList(growable: false);

  List<ProductVariantOption> get _sizeOptions =>
      product.sizes.toList(growable: false);

  void _invalidateMediaCaches() {
    _cachedMediaItemsProduct = null;
    _cachedMediaItemsSelectedSizeId = null;
    _cachedMediaItems = null;
    _cachedVisibleMediaItems = null;
    _cachedVisibleMediaSource = null;
    _cachedVisibleMediaFilter = null;
  }

  List<_ResolvedMediaItem> _buildResolvedMediaItems() {
    final fallback = product.imageUrls
        .where((e) => e.trim().isNotEmpty)
        .map(
          (url) => _ResolvedMediaItem(
            id: url,
            mediaUrl: url.trim(),
            previewUrl: null,
            thumbnailUrl: null,
            posterUrl: null,
            isVideo: _isVideoUrl(url),
            mediaCode: _productCode,
            productCode: _productCode,
            description: _productFallbackDescription,
            measurements: _productFallbackMeasurements,
            stockQty: product.stockQty,
            reservedQty: _productReservedQty,
            explicitAvailableQty: _rawProductAvailableQty,
          ),
        )
        .toList(growable: false);

    try {
      final dynamic raw = (product as dynamic).mediaItems;
      if (raw is! List || raw.isEmpty) return fallback;

      final items = raw
          .map<_ResolvedMediaItem?>(_resolvedMediaItemFromDynamic)
          .whereType<_ResolvedMediaItem>()
          .toList(growable: false);

      if (items.isNotEmpty) return items;
    } catch (_) {}

    return fallback;
  }

  List<_ResolvedMediaItem> get _mediaItems {
    final cached = _cachedMediaItems;
    if (cached != null &&
        identical(_cachedMediaItemsProduct, product) &&
        _cachedMediaItemsSelectedSizeId == _selectedSizeId) {
      return cached;
    }

    final resolved = _buildResolvedMediaItems();
    _cachedMediaItemsProduct = product;
    _cachedMediaItemsSelectedSizeId = _selectedSizeId;
    _cachedMediaItems = resolved;
    _cachedVisibleMediaItems = null;
    _cachedVisibleMediaSource = null;
    _cachedVisibleMediaFilter = null;
    return resolved;
  }

  List<_ResolvedMediaItem> get _visibleMediaItems {
    final source = _mediaItems;
    final cached = _cachedVisibleMediaItems;
    if (cached != null &&
        identical(_cachedVisibleMediaSource, source) &&
        _cachedVisibleMediaFilter == _mediaFilter) {
      return cached;
    }

    late final List<_ResolvedMediaItem> visible;
    switch (_mediaFilter) {
      case _MediaFilter.images:
        visible = source.where((item) => !item.isVideo).toList(growable: false);
      case _MediaFilter.videos:
        visible = source.where((item) => item.isVideo).toList(growable: false);
      case _MediaFilter.all:
        // صفحة التفاصيل فقط: في تبويب الكل نعرض الصور أولاً ثم الفيديوهات.
        // لا نغير أصل _mediaItems ولا نلمس صفحة الرئيسية أو الكاردات.
        visible = <_ResolvedMediaItem>[
          ...source.where((item) => !item.isVideo),
          ...source.where((item) => item.isVideo),
        ];
    }

    _cachedVisibleMediaSource = source;
    _cachedVisibleMediaFilter = _mediaFilter;
    _cachedVisibleMediaItems = visible;
    return visible;
  }

  bool get _hasImages => _mediaItems.any((item) => !item.isVideo);
  bool get _hasVideos => _mediaItems.any((item) => item.isVideo);

  _ResolvedMediaItem? get _currentMediaItem {
    final visible = _visibleMediaItems;
    if (visible.isEmpty) return null;
    return visible[_safeMediaIndex(visible.length)];
  }

  String _normalizeMediaIdentity(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  String _normalizedCodeForMedia(_ResolvedMediaItem? item) {
    if (item == null) return '';
    return _normalizeMediaIdentity(_mediaCodeForItem(item));
  }

  _ResolvedMediaItem _resolveInventoryMediaForItem(_ResolvedMediaItem item) {
    if (!item.isVideo) return item;

    final videoCode = _normalizedCodeForMedia(item);
    if (videoCode.isEmpty) return item;

    for (final candidate in _mediaItems) {
      if (candidate.isVideo) continue;
      if (_normalizedCodeForMedia(candidate) == videoCode) {
        return candidate;
      }
    }

    return item;
  }

  _ResolvedMediaItem? _posterImageForVideoItem(_ResolvedMediaItem item) {
    if (!item.isVideo) return item;

    final directPoster = item.posterUrl?.trim() ?? '';
    if (directPoster.isNotEmpty && !_isVideoUrl(directPoster)) {
      return _ResolvedMediaItem(
        id: '${item.id}_real_video_poster',
        mediaUrl: directPoster,
        previewUrl: directPoster,
        thumbnailUrl: directPoster,
        posterUrl: directPoster,
        isVideo: false,
        mediaCode: item.mediaCode,
        productCode: item.productCode,
        colorLabel: item.colorLabel,
        colorHex: item.colorHex,
        description: item.description,
        measurements: item.measurements,
        stockQty: item.stockQty,
        reservedQty: item.reservedQty,
        explicitAvailableQty: item.explicitAvailableQty,
      );
    }

    final videoCode = _normalizedCodeForMedia(item);
    if (videoCode.isNotEmpty) {
      for (final candidate in _mediaItems) {
        if (candidate.isVideo) continue;
        if (_normalizedCodeForMedia(candidate) == videoCode &&
            candidate.mediaUrl.trim().isNotEmpty) {
          return candidate;
        }
      }
    }

    return null;
  }

  _ResolvedMediaItem? get _currentInventoryMediaItem {
    final current = _currentMediaItem;
    if (current == null) return null;
    return _resolveInventoryMediaForItem(current);
  }

  ProductVariantOption? get _selectedColorOption {
    if (_selectedColorId == null) return null;
    for (final item in _colorOptions) {
      if (item.id == _selectedColorId) return item;
    }
    return null;
  }

  ProductVariantOption? get _selectedSizeOption {
    if (_selectedSizeId == null) return null;
    for (final item in _sizeOptions) {
      if (item.id == _selectedSizeId) return item;
    }
    return null;
  }

  String get _productCode {
    try {
      final dynamic code = (product as dynamic).productCode;
      if (code is String && code.trim().isNotEmpty) return code.trim();
    } catch (_) {}

    final sku = product.sku.trim();
    return sku.isEmpty ? 'بدون كود' : sku;
  }

  String get _productFallbackDescription {
    final text = product.description.trim();
    if (text.isNotEmpty) return text;

    try {
      final dynamic raw = (product as dynamic).shortDescription;
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    } catch (_) {}

    return 'لا يوجد وصف متوفر حالياً.';
  }

  String get _productFallbackMeasurements {
    try {
      final dynamic rawMeasurements = (product as dynamic).measurements;
      if (rawMeasurements is String && rawMeasurements.trim().isNotEmpty) {
        return rawMeasurements.trim();
      }
    } catch (_) {}

    try {
      final dynamic rawDimensions = (product as dynamic).dimensions;
      if (rawDimensions is String && rawDimensions.trim().isNotEmpty) {
        return rawDimensions.trim();
      }
    } catch (_) {}

    final selectedSize = _selectedSizeOption?.label.trim();
    if (selectedSize != null && selectedSize.isNotEmpty) {
      return selectedSize;
    }

    return 'غير محدد';
  }

  String get _currentDescription {
    final value = _currentInventoryMediaItem?.description?.trim();
    if (value != null && value.isNotEmpty) return value;
    return _productFallbackDescription;
  }

  String get _currentMeasurements {
    final value = _currentInventoryMediaItem?.measurements?.trim();
    if (value != null && value.isNotEmpty) return value;
    return _productFallbackMeasurements;
  }

  String get _currentCode {
    final current = _currentInventoryMediaItem;
    if (current == null) return _productCode;
    return _mediaCodeForItem(current);
  }

  int get _currentAvailableQty {
    final current = _currentInventoryMediaItem;
    if (current != null) return _availableQtyForMedia(current);
    return _effectiveStockQty;
  }

  double? get _wholesalePrice {
    final value = product.wholesalePrice;
    if (value != null && value > 0) return value;
    if (product.salePrice > 0) return product.salePrice;
    return null;
  }

  double get _displayedPrice {
    if (product.salePrice > 0) return product.salePrice;
    return _wholesalePrice ?? 0;
  }

  bool get _canBuy => _effectiveStockQty > 0;

  int get _productReservedQty {
    try {
      return _safeIntValue((product as dynamic).reservedQty);
    } catch (_) {
      return 0;
    }
  }

  int get _rawProductAvailableQty {
    final fallback = math.max(0, product.stockQty - _productReservedQty);
    try {
      return _safeIntValue((product as dynamic).availableQty, fallback: fallback);
    } catch (_) {
      return fallback;
    }
  }

  int get _productAvailableQty {
    final value = _rawProductAvailableQty - _localReservedForProduct;
    return value < 0 ? 0 : value;
  }

  int? get _selectedColorStockQty {
    final option = _selectedColorOption;
    if (option == null) return null;
    return _stockQtyForOption(option);
  }

  int? get _selectedSizeStockQty {
    final option = _selectedSizeOption;
    if (option == null) return null;
    return _availableQtyForSizeOption(option);
  }

  int get _effectiveStockQty {
    final limits = <int>[_productAvailableQty];

    final byColor = _selectedColorStockQty;
    if (byColor != null) {
      limits.add(byColor);
    }

    final bySize = _selectedSizeStockQty;
    if (bySize != null) {
      limits.add(bySize);
    }

    final current = _currentInventoryMediaItem;
    final currentMediaQty = current == null ? null : _availableQtyForMedia(current);
    if (currentMediaQty != null) {
      limits.add(currentMediaQty);
    }

    var result = limits.first;
    for (final value in limits.skip(1)) {
      result = math.min(result, value);
    }

    return result < 0 ? 0 : result;
  }

  String get _filterEmptyMessage {
    switch (_mediaFilter) {
      case _MediaFilter.images:
        return 'لا توجد صور لهذا المنتج';
      case _MediaFilter.videos:
        return 'لا توجد فيديوهات لهذا المنتج';
      case _MediaFilter.all:
        return 'لا توجد وسائط لهذا المنتج';
    }
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _primeSharedCardDiskCacheDirectory();
    _primeFastMediaCacheDirectory();
    _warmFirstPaintMediaNow();

    _isInitialMainMediaReady = _initialMainMediaStartsReady();
    _initialMainMediaReadinessKey = _currentInitialMainMediaReadinessKey();

    if (_colorOptions.isNotEmpty) {
      _selectedColorId = _firstAvailableOptionId(_colorOptions);
    }
    if (_sizeOptions.isNotEmpty) {
      _selectedSizeId = _firstAvailableOptionId(_sizeOptions);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _syncMediaToSelectedColor(jump: true);
      await _prepareInitialMainMediaReadiness();
      _cacheProductMediaInBackground();
      await _warmUpMediaAround();
      await _prepareActiveVideoIfNeeded();
      await _refreshFavoriteState();
    });
  }

  @override
  void didUpdateWidget(covariant ProductDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.product.id != widget.product.id ||
        _mediaFingerprint(oldWidget.product) != _mediaFingerprint(widget.product)) {
      _invalidateMediaCaches();
      _currentMediaIndex = 0;
      _isInitialMainMediaReady = _initialMainMediaStartsReady();
      _initialMainMediaReadinessKey = _currentInitialMainMediaReadinessKey();
      _initialMainMediaReadinessToken++;
      _primeSharedCardDiskCacheDirectory();
      _primeFastMediaCacheDirectory();
      _warmFirstPaintMediaNow();
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        _syncMediaToSelectedColor(jump: true);
        await _prepareInitialMainMediaReadiness();
        _cacheProductMediaInBackground();
        await _warmUpMediaAround(0);
        await _prepareActiveVideoIfNeeded();
        await _refreshFavoriteState();
      });
    }
  }

  @override
  void dispose() {
    _disposeVideoController();
    _pageController.dispose();
    super.dispose();
  }

  int _safeMediaIndex(int length) {
    if (length <= 0) return 0;
    if (_currentMediaIndex < 0) return 0;
    if (_currentMediaIndex >= length) return length - 1;
    return _currentMediaIndex;
  }

  String _mediaFingerprint(ProductDetailsModel model) {
    final buffer = StringBuffer();

    for (final item in model.imageUrls) {
      buffer.write(item.trim());
      buffer.write('|');
    }

    try {
      final dynamic raw = (model as dynamic).mediaItems;
      if (raw is List) {
        for (final entry in raw) {
          if (entry is Map) {
            buffer.write(entry['media_url']?.toString() ?? entry['url']?.toString() ?? entry['image_url']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['preview_url']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['thumbnail_url']?.toString() ?? entry['thumb_url']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['poster_url']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['media_code']?.toString() ?? entry['code']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['stock_qty']?.toString() ?? entry['qty']?.toString() ?? entry['quantity']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['reserved_qty']?.toString() ?? entry['reservedQty']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['available_qty']?.toString() ?? entry['availableQty']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['description']?.toString() ?? entry['desc']?.toString() ?? '');
            buffer.write('|');
            buffer.write(entry['measurements']?.toString() ?? entry['size_label']?.toString() ?? entry['dimensions']?.toString() ?? '');
            buffer.write('|');
          }
        }
      }
    } catch (_) {}

    return buffer.toString();
  }

  bool _isVideoUrl(String url) {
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

  int _safeIntValue(dynamic value, {int fallback = 0}) {
    if (value is int) return value < 0 ? 0 : value;
    if (value is num) {
      final parsed = value.toInt();
      return parsed < 0 ? 0 : parsed;
    }
    if (value is String && value.trim().isNotEmpty) {
      final parsed = int.tryParse(value.replaceAll(',', '').trim());
      if (parsed != null) return parsed < 0 ? 0 : parsed;
    }
    return fallback < 0 ? 0 : fallback;
  }

  String _reservationNormalize(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  bool _reservationValueMatches(String? left, String? right) {
    final normalizedLeft = _reservationNormalize(left);
    final normalizedRight = _reservationNormalize(right);
    return normalizedLeft.isNotEmpty && normalizedLeft == normalizedRight;
  }

  int get _localReservedForProduct {
    return _localStockReservations.fold<int>(
      0,
      (sum, reservation) => sum + reservation.quantity,
    );
  }

  int _localReservedForMedia(_ResolvedMediaItem item) {
    return _localStockReservations
        .where(
          (reservation) =>
              _reservationValueMatches(reservation.mediaId, item.id) ||
              _reservationValueMatches(reservation.mediaUrl, item.mediaUrl) ||
              _reservationValueMatches(reservation.mediaCode, item.mediaCode),
        )
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _localReservedForColor(String? colorId) {
    final normalizedColorId = _reservationNormalize(colorId);
    if (normalizedColorId.isEmpty) return 0;

    return _localStockReservations
        .where(
          (reservation) =>
              _reservationNormalize(reservation.selectedColorId) ==
              normalizedColorId,
        )
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _localReservedForSize(String? sizeId) {
    final normalizedSizeId = _reservationNormalize(sizeId);
    if (normalizedSizeId.isEmpty) return 0;

    return _localStockReservations
        .where(
          (reservation) =>
              _reservationNormalize(reservation.selectedSizeId) ==
              normalizedSizeId,
        )
        .fold<int>(0, (sum, reservation) => sum + reservation.quantity);
  }

  int _availableQtyForMedia(_ResolvedMediaItem item) {
    final value = item.availableQty - _localReservedForMedia(item);
    return value < 0 ? 0 : value;
  }

  int _availableQtyForSizeOption(ProductVariantOption option) {
    final value = _variantAvailableQty(option) - _localReservedForSize(option.id);
    return value < 0 ? 0 : value;
  }

  void _reserveCurrentSelectionLocally(int quantity) {
    if (quantity <= 0) return;

    final current = _currentInventoryMediaItem;
    final reservation = _LocalDetailsStockReservation(
      mediaId: current?.id,
      mediaUrl: current?.mediaUrl,
      mediaCode: current == null ? _productCode : _mediaCodeForItem(current),
      selectedColorId: _selectedColorId,
      selectedSizeId: _selectedSizeId,
      quantity: quantity,
    );

    final existingIndex = _localStockReservations.indexWhere(
      (item) => item.hasSameIdentity(reservation),
    );

    if (existingIndex == -1) {
      _localStockReservations.add(reservation);
      return;
    }

    final existing = _localStockReservations[existingIndex];
    _localStockReservations[existingIndex] = existing.copyWith(
      quantity: existing.quantity + quantity,
    );
  }

  int _variantReservedQty(ProductVariantOption option) {
    try {
      return _safeIntValue((option as dynamic).reservedQty);
    } catch (_) {
      return 0;
    }
  }

  int _variantAvailableQty(ProductVariantOption option) {
    final fallback = math.max(0, option.stockQty - _variantReservedQty(option));
    try {
      return _safeIntValue((option as dynamic).availableQty, fallback: fallback);
    } catch (_) {
      return fallback;
    }
  }

  String? _firstAvailableOptionId(List<ProductVariantOption> options) {
    for (final option in options) {
      if (option.isAvailable && _variantAvailableQty(option) > 0) {
        return option.id;
      }
    }
    return options.isNotEmpty ? options.first.id : null;
  }

  String _normalizeLabel(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  String _normalizeHex(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    final parsed = _tryParseHexColor(value);
    if (parsed != null) {
      return _hexFromColor(parsed).toLowerCase();
    }
    return value.trim().toLowerCase();
  }

  bool _matchesOptionToMedia(
    ProductVariantOption option,
    _ResolvedMediaItem media,
  ) {
    final optionLabel = _normalizeLabel(option.label);
    final optionHex = _normalizeHex(_hexFromColor(option.color));
    final mediaLabel = _normalizeLabel(media.colorLabel);
    final mediaHex = _normalizeHex(media.colorHex);

    final matchesLabel = optionLabel.isNotEmpty && optionLabel == mediaLabel;
    final matchesHex = optionHex.isNotEmpty && optionHex == mediaHex;

    return matchesLabel || matchesHex;
  }

  int _stockQtyForOption(ProductVariantOption option) {
    int total = 0;
    bool hasMatch = false;

    for (final media in _mediaItems) {
      if (_matchesOptionToMedia(option, media)) {
        total += _availableQtyForMedia(media);
        hasMatch = true;
      }
    }

    if (hasMatch) return total < 0 ? 0 : total;
    return _variantAvailableQty(option);
  }

  int _mediaIndexForOption(ProductVariantOption option) {
    final visible = _visibleMediaItems;
    for (int i = 0; i < visible.length; i++) {
      if (_matchesOptionToMedia(option, visible[i])) {
        return i;
      }
    }
    return -1;
  }

  String? _matchingColorIdForMedia(_ResolvedMediaItem? media) {
    if (media == null) return null;

    for (final option in _colorOptions) {
      if (_matchesOptionToMedia(option, media)) {
        return option.id;
      }
    }

    return null;
  }

  String _mediaCodeForItem(_ResolvedMediaItem item) {
    final code = item.mediaCode?.trim();
    if (code != null && code.isNotEmpty) return code;

    final productCode = item.productCode?.trim();
    if (productCode != null && productCode.isNotEmpty) return productCode;

    return _productCode;
  }

  Map<String, dynamic>? get _currentMediaMapForFavorite {
    final current = _currentInventoryMediaItem ?? _currentMediaItem;
    if (current == null) return null;

    return <String, dynamic>{
      'id': current.id,
      'media_url': current.mediaUrl,
      'image_url': current.mediaUrl,
      'url': current.mediaUrl,
      'preview_url': current.previewUrl,
      'thumbnail_url': current.thumbnailUrl,
      'thumb_url': current.thumbnailUrl,
      'poster_url': current.posterUrl,
      'is_video': current.isVideo,
      'media_code': current.mediaCode,
      'product_code': current.productCode,
      'color_label': current.colorLabel,
      'color_hex': current.colorHex,
      'description': current.description,
      'measurements': current.measurements,
      'stock_qty': current.stockQty,
      'reserved_qty': current.reservedQty,
      'available_qty': current.availableQty,
    };
  }

  Future<void> _refreshFavoriteState() async {
    final current = _currentMediaItem;
    if (current == null) {
      if (!mounted) return;
      setState(() => _isFavorite = false);
      return;
    }

    try {
      final state = await FavoriteProductsService.isFavorite(
        productId: product.id,
        mediaKey: FavoriteProductsService.mediaKeyFromMap(
          _currentMediaMapForFavorite,
        ),
      );

      if (!mounted) return;
      setState(() => _isFavorite = state);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isFavorite = false);
    }
  }

  Future<void> _toggleFavorite() async {
    if (_isFavoriteBusy) return;

    try {
      if (mounted) {
        setState(() => _isFavoriteBusy = true);
      }

      final next = await FavoriteProductsService.toggleFavorite(
        product: _buildCartResolvedProduct(),
        mediaItem: _currentMediaMapForFavorite,
      );

      if (!mounted) return;
      setState(() => _isFavorite = next);

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              next ? 'تمت إضافة المنتج إلى المفضلة' : 'تمت إزالة المنتج من المفضلة',
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('تعذر تحديث المفضلة: $e'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isFavoriteBusy = false);
      }
    }
  }

  Future<void> _setMediaFilter(_MediaFilter filter) async {
    if (_mediaFilter == filter) return;

    final previousCurrentId = _currentMediaItem?.id;
    final previousColorId = _selectedColorId;

    if (mounted) {
      setState(() {
        _mediaFilter = filter;
      });
    }

    final visible = _visibleMediaItems;

    int nextIndex = 0;
    if (visible.isNotEmpty) {
      if (previousCurrentId != null) {
        final sameItemIndex =
            visible.indexWhere((item) => item.id == previousCurrentId);
        if (sameItemIndex != -1) {
          nextIndex = sameItemIndex;
        } else if (previousColorId != null) {
          final sameColorIndex = visible.indexWhere(
            (item) => _matchingColorIdForMedia(item) == previousColorId,
          );
          if (sameColorIndex != -1) {
            nextIndex = sameColorIndex;
          }
        }
      }
    }

    if (mounted) {
      setState(() {
        _videoPlaybackRequested = false;
        _currentMediaIndex = visible.isEmpty ? 0 : nextIndex;
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_pageController.hasClients && visible.isNotEmpty) {
        _pageController.jumpToPage(nextIndex);
      }
      await _warmUpMediaAround(nextIndex);
      await _prepareActiveVideoIfNeeded();
      await _refreshFavoriteState();
    });
  }

  Future<void> _goToMediaIndex(int index, {bool jump = false}) async {
    final visible = _visibleMediaItems;
    if (visible.isEmpty) return;

    final safeIndex = index.clamp(0, visible.length - 1);
    final activeItem = visible[safeIndex];

    if (mounted) {
      setState(() {
        _videoPlaybackRequested = false;
        _currentMediaIndex = safeIndex;
        final matchingId = _matchingColorIdForMedia(
          _resolveInventoryMediaForItem(activeItem),
        );
        if (matchingId != null) {
          _selectedColorId = matchingId;
        }
      });
    }

    if (_pageController.hasClients) {
      if (jump) {
        _pageController.jumpToPage(safeIndex);
      } else {
        await _pageController.animateToPage(
          safeIndex,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    }

    await _warmUpMediaAround(safeIndex);
    await _prepareActiveVideoIfNeeded();
    await _refreshFavoriteState();
  }

  void _syncMediaToSelectedColor({bool jump = false}) {
    final option = _selectedColorOption;
    if (option == null || _visibleMediaItems.isEmpty) return;

    final index = _mediaIndexForOption(option);
    if (index == -1) return;

    _goToMediaIndex(index, jump: jump);
  }

  void _cacheProductMediaInBackground() {
    _primeSharedCardDiskCacheDirectory();
    final visible = _visibleMediaItems;
    if (!mounted || visible.isEmpty) return;

    final limitedItems = visible.take(14).toList(growable: false);
    for (final item in limitedItems) {
      final url = item.mediaUrl.trim();
      if (url.isEmpty) continue;

      if (item.isVideo) {
        final posterUrl = _posterUrlForVideoItem(item);
        if (posterUrl.isNotEmpty) {
          _warmSharedCardPreviewInBackground(posterUrl);
          _cacheMediaFileInBackground(posterUrl, keepBytesInMemory: true);
        }
      } else {
        final previewDisplayUrl = _preferredImageUrl(
          url,
          previewUrl: item.previewUrl,
          thumbnailUrl: item.thumbnailUrl,
          width: _mainMediaCacheWidth,
          fit: BoxFit.contain,
        );
        final thumbDisplayUrl = _preferredImageUrl(
          url,
          previewUrl: item.previewUrl,
          thumbnailUrl: item.thumbnailUrl,
          preferThumbnail: true,
          width: _thumbMediaCacheSize,
          height: _thumbMediaCacheSize,
          fit: BoxFit.cover,
        );
        _warmSharedCardPreviewInBackground(thumbDisplayUrl);
        _cacheMediaFileInBackground(previewDisplayUrl, keepBytesInMemory: true);
        _cacheMediaFileInBackground(thumbDisplayUrl);
      }
    }
  }

  Future<void> _warmUpMediaAround([int? centerIndex]) async {
    final visible = _visibleMediaItems;
    if (!mounted || visible.isEmpty) return;

    final safeCenter = (centerIndex ?? _currentMediaIndex).clamp(
      0,
      visible.length - 1,
    );

    final indices = <int>{safeCenter};
    for (final offset in const <int>[1, -1, 2, -2]) {
      final candidate = safeCenter + offset;
      if (candidate >= 0 && candidate < visible.length) {
        indices.add(candidate);
      }
    }

    for (final index in indices) {
      final item = visible[index];
      final url = item.mediaUrl.trim();
      if (url.isEmpty) continue;

      if (item.isVideo) {
        final posterUrl = _posterUrlForVideoItem(item);
        if (posterUrl.isNotEmpty) {
          _warmSharedCardPreviewInBackground(posterUrl);
          _cacheMediaFileInBackground(posterUrl, keepBytesInMemory: true);
        }
        continue;
      }

      final optimizedUrl = _preferredImageUrl(
        url,
        previewUrl: item.previewUrl,
        thumbnailUrl: item.thumbnailUrl,
        width: _mainMediaCacheWidth,
        fit: BoxFit.contain,
      );

      _warmSharedCardPreviewInBackground(optimizedUrl);
      _cacheMediaFileInBackground(optimizedUrl, keepBytesInMemory: true);

      final cachedFile = _cachedMediaFileSync(optimizedUrl);
      final ImageProvider baseProvider;
      if (cachedFile != null) {
        baseProvider = FileImage(cachedFile);
      } else {
        baseProvider = NetworkImage(optimizedUrl);
      }

      final provider = ResizeImage.resizeIfNeeded(
        _mainMediaCacheWidth,
        null,
        baseProvider,
      );

      unawaited(
        precacheImage(provider, context).catchError((_) {}),
      );
    }
  }

  Future<void> _disposeVideoController() async {
    _videoPrepareToken++;

    final controller = _videoController;
    _videoController = null;
    _activeVideoIndex = null;
    _activeVideoUrl = null;

    if (controller != null) {
      try {
        await controller.pause();
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    }
  }

  Future<void> _prepareActiveVideoIfNeeded({bool userRequested = false}) async {
    final visible = _visibleMediaItems;
    if (!mounted || visible.isEmpty) {
      await _disposeVideoController();
      return;
    }

    _currentMediaIndex = _safeMediaIndex(visible.length);
    final currentItem = visible[_currentMediaIndex];
    final currentUrl = currentItem.mediaUrl.trim();

    if (!currentItem.isVideo || currentUrl.isEmpty || !_isVideoUrl(currentUrl)) {
      _videoPlaybackRequested = false;
      await _disposeVideoController();
      if (mounted) {
        setState(() => _isVideoInitializing = false);
      }
      return;
    }

    if (userRequested) {
      _videoPlaybackRequested = true;
    }

    // حتى تكون صفحة التفاصيل سريعة، لا نهيئ الفيديو تلقائياً عند فتح الصفحة أو تغيير السلايد.
    // نعرض poster فوراً ونبدأ تحميل/تهيئة الفيديو فقط عند ضغط المستخدم على زر التشغيل.
    if (!_videoPlaybackRequested) {
      await _disposeVideoController();
      if (mounted) {
        setState(() => _isVideoInitializing = false);
      }
      return;
    }

    final currentController = _videoController;
    if (_activeVideoUrl == currentUrl && currentController != null) {
      if (mounted) {
        setState(() {
          _activeVideoIndex = _currentMediaIndex;
          _isVideoInitializing = !currentController.value.isInitialized;
        });
      }

      if (currentController.value.isInitialized) {
        try {
          await currentController.setVolume(0);
          await currentController.play();
        } catch (_) {}

        if (mounted) {
          setState(() => _isVideoInitializing = false);
        }
      }
      return;
    }

    final int prepareToken = ++_videoPrepareToken;

    if (mounted) {
      setState(() => _isVideoInitializing = true);
    }

    final oldController = _videoController;
    _videoController = null;
    _activeVideoIndex = null;
    _activeVideoUrl = null;

    if (oldController != null) {
      try {
        await oldController.pause();
      } catch (_) {}
      try {
        await oldController.dispose();
      } catch (_) {}
    }

    try {
      // لا نحمل الفيديو كملف كامل قبل التشغيل.
      // نستخدم streaming عند الطلب حتى لا نسحب ملفات 40-50MB بالخلفية.
      VideoPlayerController? controller;
      final cachedVideoFile = _cachedMediaFileSync(currentUrl);

      if (cachedVideoFile != null) {
        try {
          controller = VideoPlayerController.file(
            cachedVideoFile,
            videoPlayerOptions: VideoPlayerOptions(
              mixWithOthers: true,
            ),
          );
          await controller.initialize();
        } catch (_) {
          try {
            await controller?.dispose();
          } catch (_) {}
          controller = null;
          try {
            await cachedVideoFile.delete();
          } catch (_) {}
          _fastMediaFilePathCache.remove(currentUrl);
        }
      }

      final activeController = controller ??
          VideoPlayerController.networkUrl(
            Uri.parse(currentUrl),
            videoPlayerOptions: VideoPlayerOptions(
              mixWithOthers: true,
            ),
            httpHeaders: const <String, String>{
              HttpHeaders.acceptHeader: 'video/*,*/*',
            },
          );

      if (!activeController.value.isInitialized) {
        await activeController.initialize();
      }

      await activeController.setLooping(true);
      await activeController.setVolume(0);

      if (!mounted || prepareToken != _videoPrepareToken) {
        await activeController.dispose();
        return;
      }

      setState(() {
        _videoController = activeController;
        _activeVideoIndex = _currentMediaIndex;
        _activeVideoUrl = currentUrl;
        _isVideoInitializing = false;
      });

      try {
        await activeController.play();
      } catch (_) {}
    } catch (_) {
      if (!mounted || prepareToken != _videoPrepareToken) return;
      setState(() => _isVideoInitializing = false);
    }
  }


  Future<void> _startCurrentVideoPlayback() async {
    if (_isVideoInitializing) return;
    _videoPlaybackRequested = true;
    await _prepareActiveVideoIfNeeded(userRequested: true);
  }

  void _copyCurrentCode() {
    Clipboard.setData(ClipboardData(text: _currentCode));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('تم نسخ كود المنتج'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _showDownloadSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _setDownloadProgress(double? value) {
    if (!mounted || !_isDownloading) return;

    final normalized = value == null ? null : value.clamp(0.0, 1.0).toDouble();
    setState(() => _downloadProgress = normalized);
  }

  Future<Directory?> _sharedCardDiskCacheDirectory() {
    if (kIsWeb) return Future<Directory?>.value(null);

    final currentFuture = _sharedCardDiskCacheDirectoryFuture;
    if (currentFuture != null) return currentFuture;

    final future = () async {
      try {
        final root = await getApplicationSupportDirectory();
        final directory = Directory(
          '${root.path}${Platform.pathSeparator}$_sharedCardDiskCacheFolderName',
        );
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }
        _sharedCardDiskCachePath = directory.path;
        return directory;
      } catch (_) {
        return null;
      }
    }();

    _sharedCardDiskCacheDirectoryFuture = future;
    return future;
  }

  void _primeSharedCardDiskCacheDirectory() {
    if (kIsWeb || _sharedCardDiskCachePath != null) return;
    unawaited(_sharedCardDiskCacheDirectory().catchError((_) => null));
  }

  String _sharedCardOptimizedImageUrl(String rawUrl) {
    final text = rawUrl.trim();
    if (text.isEmpty || _isVideoUrl(text) || !_useSupabaseImageTransformations) return text;

    final uri = Uri.tryParse(text);
    if (uri == null) return text;

    final path = uri.path;
    String? nextPath;

    if (path.contains('/storage/v1/object/public/')) {
      nextPath = path.replaceFirst(
        '/storage/v1/object/public/',
        '/storage/v1/render/image/public/',
      );
    } else if (path.contains('/storage/v1/object/sign/')) {
      nextPath = path.replaceFirst(
        '/storage/v1/object/sign/',
        '/storage/v1/render/image/sign/',
      );
    }

    if (nextPath == null) return text;

    final params = Map<String, String>.from(uri.queryParameters)
      ..['width'] = _sharedCardPreviewWidth.toString()
      ..['height'] = _sharedCardPreviewHeight.toString()
      ..['resize'] = 'cover'
      ..['quality'] = _sharedCardPreviewQuality.toString();

    return uri.replace(path: nextPath, queryParameters: params).toString();
  }

  String _sharedCardStableCacheKey(String value) {
    final bytes = utf8.encode(value);
    var hash = 0xcbf29ce484222325;

    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }

    return hash.toRadixString(16).padLeft(16, '0');
  }

  File? _cachedSharedCardPreviewFileSync(String url) {
    final originalUrl = url.trim();
    if (originalUrl.isEmpty || kIsWeb || _isVideoUrl(originalUrl)) return null;

    final sharedRoot = _sharedCardDiskCachePath;
    if (sharedRoot == null || sharedRoot.trim().isEmpty) {
      _primeSharedCardDiskCacheDirectory();
      return null;
    }

    try {
      final sharedPreviewUrl = _sharedCardOptimizedImageUrl(originalUrl);
      final key = _sharedCardStableCacheKey(sharedPreviewUrl);
      final cached = _sharedCardPreviewFileCache[key];
      if (cached != null && cached.existsSync() && cached.lengthSync() > 512) {
        return cached;
      }

      final file = File('$sharedRoot${Platform.pathSeparator}$key.img');
      if (file.existsSync() && file.lengthSync() > 512) {
        _sharedCardPreviewFileCache[key] = file;
        return file;
      }
    } catch (_) {}

    return null;
  }

  void _warmSharedCardPreviewInBackground(String url) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty || kIsWeb || _isVideoUrl(cleanUrl)) return;

    _primeSharedCardDiskCacheDirectory();

    final sharedPreviewUrl = _sharedCardOptimizedImageUrl(cleanUrl);
    if (sharedPreviewUrl.isEmpty) return;
    _cacheMediaFileInBackground(sharedPreviewUrl, keepBytesInMemory: true);
  }

  void _warmFirstPaintMediaNow() {
    final visible = _visibleMediaItems;
    if (visible.isEmpty) return;

    final safeIndex = _safeMediaIndex(visible.length);
    final active = visible[safeIndex];
    final firstItems = <_ResolvedMediaItem>{
      active,
      ...visible.take(3),
    };

    for (final item in firstItems) {
      final url = item.mediaUrl.trim();
      if (url.isEmpty) continue;

      if (item.isVideo) {
        final posterUrl = _posterUrlForVideoItem(item);
        if (posterUrl.isNotEmpty) {
          _warmSharedCardPreviewInBackground(posterUrl);
          _cacheMediaFileInBackground(posterUrl, keepBytesInMemory: true);
        }
        continue;
      }

      final previewDisplayUrl = _preferredImageUrl(
        url,
        previewUrl: item.previewUrl,
        thumbnailUrl: item.thumbnailUrl,
        width: _mainMediaCacheWidth,
        fit: BoxFit.contain,
      );
      final thumbDisplayUrl = _preferredImageUrl(
        url,
        previewUrl: item.previewUrl,
        thumbnailUrl: item.thumbnailUrl,
        preferThumbnail: true,
        width: _thumbMediaCacheSize,
        height: _thumbMediaCacheSize,
        fit: BoxFit.cover,
      );

      _warmSharedCardPreviewInBackground(thumbDisplayUrl);
      _cacheMediaFileInBackground(previewDisplayUrl, keepBytesInMemory: true);
      _cacheMediaFileInBackground(thumbDisplayUrl, keepBytesInMemory: true);
    }
  }

  String _mainImageDisplayUrlForItem(_ResolvedMediaItem item) {
    final cleanUrl = item.mediaUrl.trim();
    if (cleanUrl.isEmpty) return '';

    return _preferredImageUrl(
      cleanUrl,
      previewUrl: item.previewUrl,
      thumbnailUrl: item.thumbnailUrl,
      width: _mainMediaCacheWidth,
      fit: BoxFit.contain,
    );
  }

  String? _mainImageReadinessKeyForItem(_ResolvedMediaItem item) {
    if (item.isVideo) return 'video:${item.id}:${item.mediaUrl}';

    final displayUrl = _mainImageDisplayUrlForItem(item).trim();
    return displayUrl.isEmpty ? null : 'image:$displayUrl';
  }

  Future<Size?> _resolveImageProviderNaturalSize(ImageProvider provider) async {
    if (!mounted) return null;

    final completer = Completer<Size?>();
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;

    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        if (!completer.isCompleted) {
          completer.complete(
            Size(
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            ),
          );
        }
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );

    stream.addListener(listener);
    try {
      return await completer.future.timeout(
        const Duration(milliseconds: 1400),
        onTimeout: () => null,
      );
    } finally {
      stream.removeListener(listener);
    }
  }

  Size? _knownMainImageSizeForItem(_ResolvedMediaItem item) {
    final key = _mainImageReadinessKeyForItem(item);
    if (key == null || key.isEmpty) return null;
    final size = _mainMediaNaturalSizes[key];
    if (size == null || size.width <= 0 || size.height <= 0) return null;
    return size;
  }

  Rect _fittedMainImageRect({
    required Size imageSize,
    required Size containerSize,
  }) {
    if (imageSize.width <= 0 ||
        imageSize.height <= 0 ||
        containerSize.width <= 0 ||
        containerSize.height <= 0) {
      return Offset.zero & containerSize;
    }

    final fitted = applyBoxFit(
      BoxFit.contain,
      imageSize,
      containerSize,
    );

    return Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & containerSize,
    );
  }

  String? _currentInitialMainMediaReadinessKey() {
    final visible = _visibleMediaItems;
    if (visible.isEmpty) return null;

    final item = visible[_safeMediaIndex(visible.length)];
    return _mainImageReadinessKeyForItem(item);
  }

  bool _initialMainMediaStartsReady() {
    final visible = _visibleMediaItems;
    if (visible.isEmpty) return true;

    final item = visible[_safeMediaIndex(visible.length)];
    if (item.isVideo) return true;

    final provider = _mainImageProviderForReadiness(item);
    if (provider == null) return true;

    final key = _currentInitialMainMediaReadinessKey();
    if (key == null || key.isEmpty) return true;

    return false;
  }

  ImageProvider? _mainImageProviderForReadiness(_ResolvedMediaItem item) {
    if (item.isVideo) return null;

    final cleanUrl = item.mediaUrl.trim();
    if (cleanUrl.isEmpty) return null;

    final displayUrl = _mainImageDisplayUrlForItem(item);

    if (displayUrl.trim().isEmpty) return null;

    final memoryBytes = _fastMediaBytesCache[displayUrl] ??
        _fastMediaBytesCache[cleanUrl];
    final ImageProvider baseProvider;

    if (memoryBytes != null && memoryBytes.isNotEmpty) {
      baseProvider = MemoryImage(memoryBytes);
    } else {
      final cachedFile = _cachedMediaFileSync(displayUrl) ??
          _cachedMediaFileSync(cleanUrl);
      if (cachedFile != null) {
        baseProvider = FileImage(cachedFile);
      } else {
        _cacheMediaFileInBackground(displayUrl, keepBytesInMemory: true);
        baseProvider = NetworkImage(displayUrl);
      }
    }

    return ResizeImage.resizeIfNeeded(
      _mainMediaCacheWidth,
      null,
      baseProvider,
    );
  }

  Future<void> _prepareInitialMainMediaReadiness() async {
    final visible = _visibleMediaItems;
    if (!mounted || visible.isEmpty) {
      if (mounted && !_isInitialMainMediaReady) {
        setState(() => _isInitialMainMediaReady = true);
      }
      return;
    }

    final item = visible[_safeMediaIndex(visible.length)];
    final readinessKey = _currentInitialMainMediaReadinessKey();

    if (item.isVideo || readinessKey == null || readinessKey.isEmpty) {
      if (!mounted) return;
      if (!_isInitialMainMediaReady ||
          _initialMainMediaReadinessKey != readinessKey) {
        setState(() {
          _initialMainMediaReadinessKey = readinessKey;
          _isInitialMainMediaReady = true;
        });
      }
      return;
    }

    if (_isInitialMainMediaReady &&
        _initialMainMediaReadinessKey == readinessKey) {
      return;
    }

    final provider = _mainImageProviderForReadiness(item);
    if (provider == null) {
      if (!mounted) return;
      setState(() {
        _initialMainMediaReadinessKey = readinessKey;
        _isInitialMainMediaReady = true;
      });
      return;
    }

    final token = ++_initialMainMediaReadinessToken;
    if (mounted) {
      setState(() {
        _initialMainMediaReadinessKey = readinessKey;
        _isInitialMainMediaReady = false;
      });
    }

    Size? resolvedSize;
    var imageReady = false;

    try {
      await precacheImage(provider, context);
      imageReady = true;
      resolvedSize = await _resolveImageProviderNaturalSize(provider);
    } catch (_) {
      // إذا فشل تحميل الصورة، نسمح للواجهة الحالية بعرض errorWidget بدل بقاء اللودنغ.
    }

    if (!mounted || token != _initialMainMediaReadinessToken) return;
    setState(() {
      if (resolvedSize != null &&
          resolvedSize.width > 0 &&
          resolvedSize.height > 0) {
        _mainMediaNaturalSizes[readinessKey] = resolvedSize;
      }
      _isInitialMainMediaReady = true;
    });

    if (!imageReady) {
      _cacheMediaFileInBackground(
        _mainImageDisplayUrlForItem(item),
        keepBytesInMemory: true,
      );
    }
  }

  String _fastMediaCacheKey(String url) {
    var hash = 2166136261;
    for (final unit in url.trim().codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  String _mediaCacheExtension(String url) {
    final cleanUrl = url.split('?').first.split('#').first.toLowerCase().trim();
    final lastSlash = cleanUrl.lastIndexOf('/');
    final fileName = lastSlash == -1 ? cleanUrl : cleanUrl.substring(lastSlash + 1);
    final dot = fileName.lastIndexOf('.');
    final ext = dot == -1 ? '' : fileName.substring(dot + 1).replaceAll(RegExp(r'[^a-z0-9]'), '');

    if (ext.isNotEmpty && ext.length <= 5) {
      return ext;
    }

    if (_isVideoUrl(cleanUrl)) return 'mp4';
    return 'jpg';
  }

  Future<Directory?> _fastMediaCacheDirectory() {
    if (kIsWeb) return Future<Directory?>.value(null);

    final currentFuture = _fastDiskCacheDirectoryFuture;
    if (currentFuture != null) return currentFuture;

    final future = () async {
      try {
        final root = await getApplicationSupportDirectory();
        final directory = Directory(
          '${root.path}${Platform.pathSeparator}$_fastDiskCacheFolderName',
        );
        if (!await directory.exists()) {
          await directory.create(recursive: true);
        }
        _fastDiskCachePath = directory.path;
        return directory;
      } catch (_) {
        return _fastMediaCacheDirectorySync();
      }
    }();

    _fastDiskCacheDirectoryFuture = future;
    return future;
  }

  void _primeFastMediaCacheDirectory() {
    if (kIsWeb || _fastDiskCachePath != null) return;
    unawaited(_fastMediaCacheDirectory().catchError((_) => null));
  }

  Directory? _legacyTempFastMediaCacheDirectorySync() {
    if (kIsWeb) return null;

    try {
      final directory = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$_fastDiskCacheFolderName',
      );
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      return directory;
    } catch (_) {
      return null;
    }
  }

  Directory? _fastMediaCacheDirectorySync() {
    if (kIsWeb) return null;

    final persistentPath = _fastDiskCachePath;
    if (persistentPath != null && persistentPath.trim().isNotEmpty) {
      try {
        final directory = Directory(persistentPath);
        if (!directory.existsSync()) {
          directory.createSync(recursive: true);
        }
        return directory;
      } catch (_) {}
    }

    return _legacyTempFastMediaCacheDirectorySync();
  }

  String _fastMediaCachePathInDirectory(
    String url,
    Directory directory,
  ) {
    final key = _fastMediaCacheKey(url);
    final extension = _mediaCacheExtension(url);
    return '${directory.path}${Platform.pathSeparator}$key.$extension';
  }

  String? _fastMediaCachePathForUrl(String url) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty || kIsWeb) return null;

    final directory = _fastMediaCacheDirectorySync();
    if (directory == null) return null;

    return _fastMediaCachePathInDirectory(cleanUrl, directory);
  }

  File? _cachedMediaFileSync(String url) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty || kIsWeb) return null;

    File? usableFileFromPath(String? path) {
      if (path == null || path.trim().isEmpty) return null;
      try {
        final file = File(path);
        if (file.existsSync() && file.lengthSync() > 0) {
          try {
            file.setLastModifiedSync(DateTime.now());
          } catch (_) {}
          return file;
        }
      } catch (_) {}
      return null;
    }

    try {
      final cachedPath = _fastMediaFilePathCache[cleanUrl];
      final cachedFile = usableFileFromPath(cachedPath);
      if (cachedFile != null) return cachedFile;
      if (cachedPath != null) _fastMediaFilePathCache.remove(cleanUrl);

      final directories = <Directory>[];
      final fastDirectory = _fastMediaCacheDirectorySync();
      if (fastDirectory != null) directories.add(fastDirectory);

      final legacyDirectory = _legacyTempFastMediaCacheDirectorySync();
      if (legacyDirectory != null &&
          !directories.any((item) => item.path == legacyDirectory.path)) {
        directories.add(legacyDirectory);
      }

      for (final directory in directories) {
        final file = usableFileFromPath(
          _fastMediaCachePathInDirectory(cleanUrl, directory),
        );
        if (file != null) {
          _fastMediaFilePathCache[cleanUrl] = file.path;
          return file;
        }
      }
    } catch (_) {}

    return null;
  }

  Future<File?> _streamMediaToCacheFile(String url, File targetFile) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;

    final parent = targetFile.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }

    final tempFile = File('${targetFile.path}.tmp');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 12);

    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.followRedirects = true;
      request.maxRedirects = 5;
      request.headers.set(HttpHeaders.acceptHeader, 'image/*,video/*,*/*');
      request.headers.set(HttpHeaders.cacheControlHeader, 'max-age=31536000');

      final response = await request.close().timeout(const Duration(seconds: 16));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('status ${response.statusCode}');
      }

      final sink = tempFile.openWrite();
      await response.pipe(sink).timeout(const Duration(seconds: 70));

      if (!await tempFile.exists() || await tempFile.length() == 0) {
        throw const FileSystemException('empty cached media');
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

  Future<void> _trimFastDiskMediaCache() async {
    if (kIsWeb) return;

    try {
      final directory = await _fastMediaCacheDirectory();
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
        int length = 0;
        try {
          length = await file.length();
        } catch (_) {}

        totalBytes += length;
        if (totalBytes <= _maxFastDiskCacheBytes) continue;

        try {
          await file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<File?> _ensureMediaFileCached(
    String url, {
    bool keepBytesInMemory = false,
  }) async {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty || kIsWeb) return null;

    final existingFile = _cachedMediaFileSync(cleanUrl);
    if (existingFile != null) return existingFile;

    final existingFuture = _fastMediaFileLoadFutures[cleanUrl];
    if (existingFuture != null) return existingFuture;

    late final Future<File?> future;
    future = () async {
      final directory = await _fastMediaCacheDirectory();
      if (directory == null) return null;

      final targetFile = File(
        _fastMediaCachePathInDirectory(cleanUrl, directory),
      );
      final savedFile = await _streamMediaToCacheFile(cleanUrl, targetFile);
      if (savedFile == null) return null;

      _fastMediaFilePathCache[cleanUrl] = savedFile.path;

      if (keepBytesInMemory) {
        try {
          final length = await savedFile.length();
          if (length > 0 && length <= _maxFastImageCacheBytes) {
            final bytes = await savedFile.readAsBytes();
            _rememberFastMediaBytes(cleanUrl, bytes);
          }
        } catch (_) {}
      }

      unawaited(_trimFastDiskMediaCache());
      return savedFile;
    }().whenComplete(() {
      if (identical(_fastMediaFileLoadFutures[cleanUrl], future)) {
        _fastMediaFileLoadFutures.remove(cleanUrl);
      }
    });

    _fastMediaFileLoadFutures[cleanUrl] = future;
    return future;
  }

  void _cacheMediaFileInBackground(
    String url, {
    bool keepBytesInMemory = false,
    bool allowVideoCache = false,
  }) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty || kIsWeb) return;

    // لا نخزن الفيديوهات الثقيلة بالخلفية.
    // الفيديو يشتغل Streaming فقط عند ضغط المستخدم على زر التشغيل،
    // أما الكاش يبقى للصور والـ poster/thumbnail حتى تبقى الصفحة سريعة.
    if (_isVideoUrl(cleanUrl) && !allowVideoCache) return;

    if (_cachedMediaFileSync(cleanUrl) != null) return;

    unawaited(
      _ensureMediaFileCached(
        cleanUrl,
        keepBytesInMemory: keepBytesInMemory && !_isVideoUrl(cleanUrl),
      ).catchError((_) => null),
    );
  }

  void _rememberFastMediaBytes(String url, Uint8List bytes) {
    final key = url.trim();
    if (key.isEmpty || bytes.isEmpty) return;
    if (bytes.lengthInBytes > _maxFastImageCacheBytes) return;

    _fastMediaBytesCache.remove(key);
    _fastMediaBytesCache[key] = bytes;

    while (_fastMediaBytesCache.length > _maxFastImageCacheEntries) {
      _fastMediaBytesCache.remove(_fastMediaBytesCache.keys.first);
    }
  }

  Future<Uint8List> _fetchMediaBytesFromNetwork(
    String url, {
    bool requireImage = false,
    ValueChanged<double?>? onReceiveProgress,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) {
      throw ArgumentError('invalid media url');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 12);

    try {
      final request = await client.getUrl(uri).timeout(
            const Duration(seconds: 12),
          );
      request.followRedirects = true;
      request.maxRedirects = 5;
      request.headers.set(
        HttpHeaders.acceptHeader,
        requireImage ? 'image/*,*/*' : 'image/*,video/*,*/*',
      );
      request.headers.set(HttpHeaders.cacheControlHeader, 'max-age=31536000');

      final response = await request.close().timeout(
            const Duration(seconds: 18),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('status ${response.statusCode}');
      }

      if (requireImage) {
        final mimeType = response.headers.contentType?.mimeType.toLowerCase();
        if (mimeType != null &&
            mimeType.isNotEmpty &&
            !mimeType.startsWith('image/') &&
            mimeType != 'application/octet-stream' &&
            mimeType != 'binary/octet-stream') {
          throw HttpException('not an image response: $mimeType');
        }
      }

      final totalBytes = response.contentLength;
      final chunks = <List<int>>[];
      var receivedBytes = 0;

      if (onReceiveProgress != null && totalBytes > 0) {
        onReceiveProgress(0);
      }

      await for (final chunk in response.timeout(const Duration(seconds: 35))) {
        if (chunk.isEmpty) continue;
        chunks.add(chunk);
        receivedBytes += chunk.length;

        if (onReceiveProgress != null && totalBytes > 0) {
          onReceiveProgress((receivedBytes / totalBytes).clamp(0.0, 1.0));
        }
      }

      if (receivedBytes <= 0) {
        throw HttpException('empty response');
      }

      final bytes = Uint8List(receivedBytes);
      var offset = 0;
      for (final chunk in chunks) {
        bytes.setRange(offset, offset + chunk.length, chunk);
        offset += chunk.length;
      }

      if (onReceiveProgress != null && totalBytes > 0) {
        onReceiveProgress(1);
      }

      return bytes;
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> _readBytesFromUrl(
    String url, {
    bool requireImage = false,
    ValueChanged<double?>? onReceiveProgress,
  }) async {
    final key = url.trim();
    if (key.isEmpty) {
      throw ArgumentError('empty media url');
    }

    final cached = _fastMediaBytesCache[key];
    if (cached != null && cached.isNotEmpty) {
      onReceiveProgress?.call(1);
      return cached;
    }

    final cachedFile = _cachedMediaFileSync(key);
    if (cachedFile != null) {
      try {
        final bytes = await cachedFile.readAsBytes();
        if (bytes.isNotEmpty) {
          if (!_isVideoUrl(key)) {
            _rememberFastMediaBytes(key, bytes);
          }
          onReceiveProgress?.call(1);
          return bytes;
        }
      } catch (_) {}
    }

    if (onReceiveProgress == null && !requireImage) {
      final existingFuture = _fastMediaLoadFutures[key];
      if (existingFuture != null) return existingFuture;
    }

    late final Future<Uint8List> future;
    future = _fetchMediaBytesFromNetwork(
      key,
      requireImage: requireImage,
      onReceiveProgress: onReceiveProgress,
    ).then((bytes) async {
      // الصور فقط تبقى بذاكرة/كاش سريع.
      // الفيديوهات قد تكون كبيرة جدًا؛ إذا احتاجها المستخدم للحفظ نرجع bytes للعملية فقط
      // بدون تثبيتها بالكاش العام حتى لا تثقل التطبيق.
      final isVideo = _isVideoUrl(key);
      if (!isVideo) {
        _rememberFastMediaBytes(key, bytes);
      }
      if (!kIsWeb && !isVideo) {
        try {
          final directory = await _fastMediaCacheDirectory();
          if (directory != null) {
            final file = File(_fastMediaCachePathInDirectory(key, directory));
            if (!await file.parent.exists()) {
              await file.parent.create(recursive: true);
            }
            await file.writeAsBytes(bytes, flush: false);
            _fastMediaFilePathCache[key] = file.path;
            unawaited(_trimFastDiskMediaCache());
          }
        } catch (_) {}
      }
      return bytes;
    }).whenComplete(() {
      if (identical(_fastMediaLoadFutures[key], future)) {
        _fastMediaLoadFutures.remove(key);
      }
    });

    if (onReceiveProgress == null && !requireImage) {
      _fastMediaLoadFutures[key] = future;
    }
    return future;
  }

  bool _isTransformableImageUrl(String url) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) return false;

    final parsed = Uri.tryParse(cleanUrl);
    final path = (parsed?.path ?? cleanUrl).toLowerCase();
    if (path.endsWith('.svg') || path.endsWith('.gif')) return false;
    if (_isVideoUrl(path)) return false;

    return cleanUrl.contains('/storage/v1/object/public/') ||
        cleanUrl.contains('/storage/v1/object/sign/');
  }

  String _optimizedImageUrl(
    String url, {
    int? width,
    int? height,
    required BoxFit fit,
  }) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty || !_useSupabaseImageTransformations || !_isTransformableImageUrl(cleanUrl)) {
      return cleanUrl;
    }

    var transformed = cleanUrl;
    if (transformed.contains('/storage/v1/object/public/')) {
      transformed = transformed.replaceFirst(
        '/storage/v1/object/public/',
        '/storage/v1/render/image/public/',
      );
    } else if (transformed.contains('/storage/v1/object/sign/')) {
      transformed = transformed.replaceFirst(
        '/storage/v1/object/sign/',
        '/storage/v1/render/image/sign/',
      );
    }

    final params = <String>[
      'quality=68',
      'resize=${fit == BoxFit.cover ? 'cover' : 'contain'}',
      if (width != null && width > 0) 'width=$width',
      if (height != null && height > 0) 'height=$height',
    ];

    final separator = transformed.contains('?') ? '&' : '?';
    return '$transformed$separator${params.join('&')}';
  }


  String _preferredImageUrl(
    String originalUrl, {
    String? previewUrl,
    String? thumbnailUrl,
    bool preferThumbnail = false,
    int? width,
    int? height,
    required BoxFit fit,
  }) {
    final original = originalUrl.trim();
    final preview = previewUrl?.trim() ?? '';
    final thumb = thumbnailUrl?.trim() ?? '';

    final preferred = preferThumbnail
        ? (thumb.isNotEmpty ? thumb : preview)
        : (preview.isNotEmpty ? preview : thumb);

    if (preferred.isNotEmpty && !_isVideoUrl(preferred)) {
      return preferred;
    }

    return _optimizedImageUrl(
      original,
      width: width,
      height: height,
      fit: fit,
    );
  }

  String _posterUrlForVideoItem(_ResolvedMediaItem item) {
    final directPoster = item.posterUrl?.trim() ?? '';
    if (directPoster.isNotEmpty && !_isVideoUrl(directPoster)) {
      return directPoster;
    }

    final posterItem = _posterImageForVideoItem(item);
    if (posterItem == null) return '';

    return _preferredImageUrl(
      posterItem.mediaUrl,
      previewUrl: posterItem.previewUrl,
      thumbnailUrl: posterItem.thumbnailUrl,
      preferThumbnail: true,
      width: _posterMediaCacheWidth,
      fit: BoxFit.contain,
    );
  }

  Widget _buildFastNetworkImage({
    required String url,
    String? previewUrl,
    String? thumbnailUrl,
    bool preferThumbnail = false,
    bool stableFirstFrame = false,
    required BoxFit fit,
    required Widget loadingWidget,
    required Widget errorWidget,
    Alignment alignment = Alignment.center,
    double? width,
    double? height,
    int? cacheWidth,
    int? cacheHeight,
    Widget Function(Widget child)? loadedBuilder,
  }) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) return errorWidget;

    final displayUrl = _preferredImageUrl(
      cleanUrl,
      previewUrl: previewUrl,
      thumbnailUrl: thumbnailUrl,
      preferThumbnail: preferThumbnail,
      width: cacheWidth,
      height: cacheHeight,
      fit: fit,
    );

    final int previewWidth = math.max(
      160,
      math.min(cacheWidth ?? _thumbMediaCacheSize, 360),
    );
    final int? previewHeight = cacheHeight == null
        ? null
        : math.max(120, math.min(cacheHeight, 360));
    final previewDisplayUrl = _preferredImageUrl(
      cleanUrl,
      previewUrl: previewUrl,
      thumbnailUrl: thumbnailUrl,
      preferThumbnail: true,
      width: previewWidth,
      height: previewHeight,
      fit: fit,
    );

    Widget finishLoaded(Widget child) {
      return loadedBuilder == null ? child : loadedBuilder(child);
    }

    Widget buildMemoryImage(Uint8List bytes) {
      return finishLoaded(
        Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => errorWidget,
        ),
      );
    }

    Widget buildFileImage(File file) {
      return finishLoaded(
        Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) {
            try {
              file.deleteSync();
            } catch (_) {}
            _fastMediaFilePathCache
              ..remove(displayUrl)
              ..remove(cleanUrl);
            return errorWidget;
          },
        ),
      );
    }

    Widget buildInstantPreview() {
      final sharedPreviewFile = _cachedSharedCardPreviewFileSync(cleanUrl);
      if (sharedPreviewFile != null) {
        return Image.file(
          sharedPreviewFile,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: previewWidth,
          cacheHeight: previewHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => loadingWidget,
        );
      }

      final previewBytes = _fastMediaBytesCache[previewDisplayUrl] ??
          _fastMediaBytesCache[displayUrl] ??
          _fastMediaBytesCache[cleanUrl];
      if (previewBytes != null && previewBytes.isNotEmpty) {
        return Image.memory(
          previewBytes,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: previewWidth,
          cacheHeight: previewHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => loadingWidget,
        );
      }

      final previewFile = _cachedMediaFileSync(previewDisplayUrl) ??
          _cachedMediaFileSync(displayUrl) ??
          _cachedMediaFileSync(cleanUrl);
      if (previewFile != null) {
        return Image.file(
          previewFile,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: previewWidth,
          cacheHeight: previewHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => loadingWidget,
        );
      }

      if (previewDisplayUrl != displayUrl) {
        _cacheMediaFileInBackground(previewDisplayUrl, keepBytesInMemory: true);
        return Image.network(
          previewDisplayUrl,
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: previewWidth,
          cacheHeight: previewHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame != null || wasSynchronouslyLoaded) return child;
            return loadingWidget;
          },
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return loadingWidget;
          },
          errorBuilder: (_, __, ___) => loadingWidget,
        );
      }

      return loadingWidget;
    }

    final memoryBytes = _fastMediaBytesCache[displayUrl] ??
        _fastMediaBytesCache[cleanUrl];
    if (memoryBytes != null && memoryBytes.isNotEmpty) {
      return RepaintBoundary(child: buildMemoryImage(memoryBytes));
    }

    final cachedFile = _cachedMediaFileSync(displayUrl) ??
        _cachedMediaFileSync(cleanUrl);
    if (cachedFile != null) {
      return RepaintBoundary(child: buildFileImage(cachedFile));
    }

    _cacheMediaFileInBackground(displayUrl, keepBytesInMemory: true);
    if (!stableFirstFrame && previewDisplayUrl != displayUrl) {
      _cacheMediaFileInBackground(previewDisplayUrl, keepBytesInMemory: true);
    }

    Widget buildNetworkImage(String imageUrl, {required bool allowFallback}) {
      final waitingWidget = stableFirstFrame ? loadingWidget : buildInstantPreview();

      final network = Image.network(
        imageUrl,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame != null || wasSynchronouslyLoaded) {
            return finishLoaded(child);
          }
          return waitingWidget;
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) {
            return child;
          }
          return waitingWidget;
        },
        errorBuilder: (_, __, ___) {
          if (allowFallback && imageUrl != cleanUrl) {
            _cacheMediaFileInBackground(cleanUrl, keepBytesInMemory: true);
            return buildNetworkImage(cleanUrl, allowFallback: false);
          }
          return errorWidget;
        },
      );

      if (stableFirstFrame) return network;

      return Stack(
        fit: StackFit.passthrough,
        children: [
          waitingWidget,
          network,
        ],
      );
    }

    return RepaintBoundary(
      child: buildNetworkImage(displayUrl, allowFallback: displayUrl != cleanUrl),
    );
  }

  Future<String?> _pickDownloadDirectory(String title) async {
    try {
      final directory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: title,
      );
      if (directory == null || directory.trim().isEmpty) return null;
      return directory;
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> _resolveDefaultDownloadsDirectory({bool isVideo = false}) async {
    if (kIsWeb) return null;

    final candidates = <String>[];

    try {
      if (Platform.isAndroid) {
        if (isVideo) {
          candidates.addAll(const [
            '/storage/emulated/0/Movies/Rizq',
            '/sdcard/Movies/Rizq',
            '/storage/self/primary/Movies/Rizq',
          ]);
        } else {
          candidates.addAll(const [
            '/storage/emulated/0/Pictures/Rizq',
            '/sdcard/Pictures/Rizq',
            '/storage/self/primary/Pictures/Rizq',
          ]);
        }
        candidates.addAll(const [
          '/storage/emulated/0/Download/Rizq',
          '/sdcard/Download/Rizq',
          '/storage/self/primary/Download/Rizq',
        ]);
      } else if (Platform.isWindows) {
        final userProfile = Platform.environment['USERPROFILE'];
        if (userProfile != null && userProfile.trim().isNotEmpty) {
          candidates.add(
            '$userProfile${Platform.pathSeparator}Downloads',
          );
        }

        final homeDrive = Platform.environment['HOMEDRIVE'];
        final homePath = Platform.environment['HOMEPATH'];
        if (homeDrive != null && homePath != null) {
          candidates.add(
            '$homeDrive$homePath${Platform.pathSeparator}Downloads',
          );
        }
      } else {
        final home = Platform.environment['HOME'];
        if (home != null && home.trim().isNotEmpty) {
          candidates.add('$home${Platform.pathSeparator}Downloads');
        }
      }

      for (final rawPath in candidates) {
        final path = rawPath.trim();
        if (path.isEmpty) continue;

        final dir = Directory(path);
        if (await dir.exists()) return dir;

        try {
          await dir.create(recursive: true);
          if (await dir.exists()) return dir;
        } catch (_) {}
      }
    } catch (_) {}

    return null;
  }

  Future<String> _buildUniqueFilePath(String directoryPath, String fileName) async {
    final safeDirectory = directoryPath.trim();
    final directory = Directory(safeDirectory);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final dotIndex = fileName.lastIndexOf('.');
    final hasExt = dotIndex > 0;
    final nameOnly = hasExt ? fileName.substring(0, dotIndex) : fileName;
    final extension = hasExt ? fileName.substring(dotIndex) : '';

    var counter = 0;
    while (true) {
      final candidateName = counter == 0
          ? fileName
          : '${nameOnly}_$counter$extension';
      final candidatePath =
          '$safeDirectory${Platform.pathSeparator}$candidateName';
      final file = File(candidatePath);
      if (!await file.exists()) {
        return candidatePath;
      }
      counter++;
    }
  }

  Future<void> _requestBestEffortMediaPermission() async {
    if (kIsWeb) return;

    try {
      if (Platform.isAndroid) {
        await Permission.photos.request();
        await Permission.storage.request();
      } else if (Platform.isIOS) {
        await Permission.photos.request();
      }
    } catch (_) {}
  }

  Future<void> _writeBytesToPath(String path, Uint8List bytes) async {
    final file = File(path);
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }

    try {
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      await _requestBestEffortMediaPermission();
      await file.writeAsBytes(bytes, flush: true);
    }

    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  Future<String?> _trySaveWithDialog(
    _ResolvedMediaItem item,
    Uint8List bytes, {
    bool embeddedOverlay = false,
  }) async {
    try {
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: item.isVideo ? 'حفظ الفيديو' : 'حفظ الصورة',
        fileName: _buildDownloadFileName(
          item,
          embeddedOverlay: embeddedOverlay,
        ),
        bytes: bytes,
      );

      if (savePath == null || savePath.trim().isEmpty) {
        return null;
      }

      final normalizedPath = savePath.trim();
      final file = File(normalizedPath);

      try {
        final exists = await file.exists();
        final length = exists ? await file.length() : 0;
        if (!exists || length == 0) {
          await _writeBytesToPath(normalizedPath, bytes);
        }
      } catch (_) {
        await _writeBytesToPath(normalizedPath, bytes);
      }

      try {
        await file.setLastModified(DateTime.now());
      } catch (_) {}

      return normalizedPath;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolveSingleDownloadPath(
    _ResolvedMediaItem item, {
    bool embeddedOverlay = false,
  }) async {
    final defaultDir = await _resolveDefaultDownloadsDirectory(isVideo: item.isVideo);
    if (defaultDir != null) {
      return _buildUniqueFilePath(
        defaultDir.path,
        _buildDownloadFileName(
          item,
          embeddedOverlay: embeddedOverlay,
        ),
      );
    }

    final directory = await _pickDownloadDirectory(
      item.isVideo ? 'اختر مجلد حفظ الفيديو' : 'اختر مجلد حفظ الصورة',
    );
    if (directory == null) return null;

    return _buildUniqueFilePath(
      directory,
      _buildDownloadFileName(
        item,
        embeddedOverlay: embeddedOverlay,
      ),
    );
  }

  String _safeFileName(String input) {
    return input
        .replaceAll(RegExp(r'[\/:*?"<>|]+'), '_')
        .replaceAll(' ', '_');
  }

  String _buildDownloadFileName(
    _ResolvedMediaItem item, {
    int? fallbackIndex,
    bool embeddedOverlay = false,
  }) {
    final uri = Uri.tryParse(item.mediaUrl);
    final pathName = uri?.pathSegments.isNotEmpty == true
        ? uri!.pathSegments.last
        : 'file_${fallbackIndex ?? (_currentMediaIndex + 1)}';

    final dotIndex = pathName.lastIndexOf('.');
    final ext = item.isVideo
        ? (dotIndex == -1 ? 'mp4' : pathName.substring(dotIndex + 1))
        : (embeddedOverlay
              ? 'jpg'
              : (dotIndex == -1 ? 'jpg' : pathName.substring(dotIndex + 1)));
    final baseName = item.mediaCode?.trim().isNotEmpty == true
        ? item.mediaCode!.trim()
        : '${_productCode}_${fallbackIndex ?? (_currentMediaIndex + 1)}';

    return '${_safeFileName(baseName)}.$ext';
  }

  String _guessMimeType(_ResolvedMediaItem item) {
    if (!item.isVideo) return 'image/jpeg';

    final lower = item.mediaUrl.toLowerCase();
    if (lower.contains('.mov')) return 'video/quicktime';
    if (lower.contains('.webm')) return 'video/webm';
    if (lower.contains('.m4v')) return 'video/x-m4v';
    if (lower.contains('.3gp')) return 'video/3gpp';
    if (lower.contains('.avi')) return 'video/x-msvideo';
    if (lower.contains('.mkv')) return 'video/x-matroska';
    return 'video/mp4';
  }

  String _buildFreshGalleryFileName(
    _ResolvedMediaItem item, {
    bool embeddedOverlay = false,
  }) {
    final oldName = _buildDownloadFileName(
      item,
      embeddedOverlay: embeddedOverlay,
    );

    final dotIndex = oldName.lastIndexOf('.');
    final nameOnly = dotIndex > 0 ? oldName.substring(0, dotIndex) : oldName;
    final ext = dotIndex > 0
        ? oldName.substring(dotIndex + 1)
        : (item.isVideo ? 'mp4' : 'jpg');

    final stamp = DateTime.now().millisecondsSinceEpoch;
    return 'RIZQ_${stamp}_${_safeFileName(nameOnly)}.$ext';
  }

  Future<String?> _saveMediaToNativeGallery(
    _ResolvedMediaItem item,
    Uint8List bytes, {
    bool embeddedOverlay = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return null;

    final uri = await _nativeMediaSaver.invokeMethod<String>(
      'saveMediaToGallery',
      <String, dynamic>{
        'bytes': bytes,
        'fileName': _buildFreshGalleryFileName(
          item,
          embeddedOverlay: embeddedOverlay,
        ),
        'mimeType': _guessMimeType(item),
        'isVideo': item.isVideo,
      },
    );

    return uri;
  }

  List<String> _downloadCandidateUrlsForItem(_ResolvedMediaItem item) {
    final original = item.mediaUrl.trim();
    if (original.isEmpty) return const <String>[];

    if (item.isVideo) {
      return _prioritizeUniqueStrings([original]);
    }

    // نحاول الأصل الحقيقي أولاً. إذا كان رابط الأصل تالفًا أو يرجع ملفًا غير قابل للفك كصورة،
    // ننتقل فقط إلى روابط صور Storage الأخرى الخاصة بنفس الميديا بدل فشل التنزيل.
    // لا نستخدم Screenshot من الواجهة ولا أي لقطة مقصوصة من الشاشة.
    return _prioritizeUniqueStrings([
      original,
      item.previewUrl ?? '',
      item.thumbnailUrl ?? '',
      item.posterUrl ?? '',
    ]).where((url) => !_isVideoUrl(url)).toList(growable: false);
  }

  Future<Uint8List?> _readCachedBytesForSingleUrl(String url) async {
    final key = url.trim();
    if (key.isEmpty) return null;

    try {
      final cachedBytes = _fastMediaBytesCache[key];
      if (cachedBytes != null && cachedBytes.isNotEmpty) {
        return cachedBytes;
      }

      final cachedFile = _cachedMediaFileSync(key);
      if (cachedFile != null) {
        final bytes = await cachedFile.readAsBytes();
        if (bytes.isNotEmpty) {
          if (!_isVideoUrl(key)) {
            _rememberFastMediaBytes(key, bytes);
          }
          return bytes;
        }
      }
    } catch (_) {}

    return null;
  }

  void _dropCachedMediaForUrl(String url) {
    final key = url.trim();
    if (key.isEmpty || kIsWeb) return;

    _fastMediaBytesCache.remove(key);
    final cachedPath = _fastMediaFilePathCache.remove(key);

    try {
      if (cachedPath != null && cachedPath.trim().isNotEmpty) {
        final file = File(cachedPath);
        if (file.existsSync()) file.deleteSync();
      }
    } catch (_) {}

    try {
      final computedPath = _fastMediaCachePathForUrl(key);
      if (computedPath != null && computedPath.trim().isNotEmpty) {
        final file = File(computedPath);
        if (file.existsSync()) file.deleteSync();
      }
    } catch (_) {}
  }

  Future<bool> _canDecodeImageBytes(Uint8List bytes) async {
    if (bytes.isEmpty) return false;

    ui.Codec? codec;
    ui.FrameInfo? frame;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      frame = await codec.getNextFrame();
      return frame.image.width > 0 && frame.image.height > 0;
    } catch (_) {
      return false;
    } finally {
      try {
        frame?.image.dispose();
      } catch (_) {}
      try {
        codec?.dispose();
      } catch (_) {}
    }
  }

  Future<Uint8List?> _readImageBytesForDownloadUrl(
    String url, {
    ValueChanged<double?>? onReceiveProgress,
  }) async {
    final key = url.trim();
    if (key.isEmpty || _isVideoUrl(key)) return null;

    final cachedOriginal = await _readCachedBytesForSingleUrl(key);
    if (cachedOriginal != null && cachedOriginal.isNotEmpty) {
      final isValidCachedImage = await _canDecodeImageBytes(cachedOriginal);
      if (isValidCachedImage) {
        onReceiveProgress?.call(1);
        return cachedOriginal;
      }
      _dropCachedMediaForUrl(key);
    }

    try {
      final bytes = await _readBytesFromUrl(
        key,
        requireImage: true,
        onReceiveProgress: onReceiveProgress,
      ).timeout(const Duration(seconds: 18));

      if (bytes.isEmpty) return null;

      final isValidImage = await _canDecodeImageBytes(bytes);
      if (!isValidImage) {
        _dropCachedMediaForUrl(key);
        return null;
      }

      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _readOriginalImageBytesQuickly(
    _ResolvedMediaItem item,
  ) async {
    if (item.isVideo) return null;

    final original = item.mediaUrl.trim();
    if (original.isEmpty || _isVideoUrl(original)) return null;

    return _readImageBytesForDownloadUrl(original);
  }

  Future<Uint8List?> _encodePngToJpgOffUiIsolate(
    Uint8List pngBytes, {
    int quality = 88,
  }) async {
    if (pngBytes.isEmpty) return null;

    try {
      final result = await compute(
        _rizqEncodeJpgOnWorker,
        <String, Object?>{
          'bytes': pngBytes,
          'quality': quality,
        },
        debugLabel: 'rizq_jpg_encode',
      );
      if (result != null && result.isNotEmpty) return result;
    } catch (_) {}

    // احتياط أخير حتى لا تفشل عملية الحفظ إذا تعذر تشغيل isolate لأي سبب.
    try {
      final decoded = img.decodeImage(pngBytes);
      if (decoded == null) return null;

      final encoded = img.encodeJpg(
        decoded,
        quality: quality.clamp(1, 100).toInt(),
      );
      if (encoded.isEmpty) return null;

      return Uint8List.fromList(encoded);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _imageProviderToJpgBytes(
    ImageProvider provider, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    if (!mounted) return null;

    ImageStream? stream;
    ImageStreamListener? listener;
    ui.Image? resolvedImage;

    try {
      final config = createLocalImageConfiguration(context);
      stream = provider.resolve(config);
      final completer = Completer<ui.Image>();

      listener = ImageStreamListener(
        (ImageInfo imageInfo, bool synchronousCall) {
          if (!completer.isCompleted) {
            completer.complete(imageInfo.image);
          }
        },
        onError: (Object error, StackTrace? stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      );

      stream.addListener(listener);
      resolvedImage = await completer.future.timeout(timeout);

      final byteData = await resolvedImage.toByteData(
        format: ui.ImageByteFormat.png,
      ).timeout(timeout);
      if (byteData == null) return null;

      final pngBytes = byteData.buffer.asUint8List();
      final jpgBytes = await _encodePngToJpgOffUiIsolate(
        pngBytes,
        quality: 88,
      );
      if (jpgBytes == null || jpgBytes.isEmpty) return null;

      return jpgBytes;
    } catch (_) {
      return null;
    } finally {
      if (stream != null && listener != null) {
        try {
          stream.removeListener(listener);
        } catch (_) {}
      }
    }
  }

  Future<Uint8List?> _readVisibleImageBytesFromFlutterCache(
    _ResolvedMediaItem item,
    List<String> candidates,
  ) async {
    if (item.isVideo || !mounted) return null;

    for (final rawUrl in candidates) {
      final url = rawUrl.trim();
      if (url.isEmpty || _isVideoUrl(url)) continue;

      try {
        final cachedFile = _cachedMediaFileSync(url);
        final ImageProvider baseProvider;
        if (cachedFile != null) {
          baseProvider = FileImage(cachedFile);
        } else {
          baseProvider = NetworkImage(url);
        }

        final provider = ResizeImage.resizeIfNeeded(
          _mainMediaCacheWidth,
          null,
          baseProvider,
        );

        final bytes = await _imageProviderToJpgBytes(
          provider,
          timeout: const Duration(milliseconds: 850),
        );

        if (bytes != null && bytes.isNotEmpty) {
          _rememberFastMediaBytes(url, bytes);
          return bytes;
        }
      } catch (_) {}
    }

    return null;
  }

  Future<Uint8List?> _captureVisibleMediaFrameAsJpg() async {
    if (!mounted || _currentMediaItem?.isVideo == true) return null;

    try {
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 350),
      );
    } catch (_) {}

    try {
      final context = _mainMediaCaptureKey.currentContext;
      if (context == null) return null;

      final renderObject = context.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) return null;

      if (renderObject.debugNeedsPaint) {
        try {
          await WidgetsBinding.instance.endOfFrame.timeout(
            const Duration(milliseconds: 350),
          );
        } catch (_) {}
      }

      final pixelRatio = math.max(
        2.0,
        math.min(3.0, MediaQuery.of(context).devicePixelRatio),
      );

      final image = await renderObject.toImage(pixelRatio: pixelRatio).timeout(
            const Duration(milliseconds: 900),
          );
      try {
        final byteData = await image.toByteData(
          format: ui.ImageByteFormat.png,
        ).timeout(const Duration(milliseconds: 900));
        if (byteData == null) return null;

        final pngBytes = byteData.buffer.asUint8List();
        final jpgBytes = await _encodePngToJpgOffUiIsolate(
          pngBytes,
          quality: 90,
        );
        if (jpgBytes == null || jpgBytes.isEmpty) return null;

        return jpgBytes;
      } finally {
        try {
          image.dispose();
        } catch (_) {}
      }
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _readCachedBytesFromDownloadCandidates(
    List<String> candidates,
  ) async {
    for (final rawUrl in candidates) {
      final url = rawUrl.trim();
      if (url.isEmpty) continue;

      try {
        final cachedBytes = _fastMediaBytesCache[url];
        if (cachedBytes != null && cachedBytes.isNotEmpty) {
          return cachedBytes;
        }

        final cachedFile = _cachedMediaFileSync(url);
        if (cachedFile != null) {
          final bytes = await cachedFile.readAsBytes();
          if (bytes.isNotEmpty) {
            _rememberFastMediaBytes(url, bytes);
            return bytes;
          }
        }
      } catch (_) {}
    }

    return null;
  }

  Future<Uint8List> _readFirstSuccessfulMediaBytesFromNetwork(
    List<String> urls, {
    required Duration overallTimeout,
    required Duration perUrlTimeout,
  }) async {
    final candidates = _prioritizeUniqueStrings(urls);
    if (candidates.isEmpty) {
      throw ArgumentError('empty media url');
    }

    final completer = Completer<Uint8List>();
    Object? lastError;
    var pending = candidates.length;

    final timer = Timer(overallTimeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('download timeout', overallTimeout),
        );
      }
    });

    for (final url in candidates) {
      unawaited(
        (() async {
          try {
            final bytes = await _readBytesFromUrl(url).timeout(perUrlTimeout);
            if (bytes.isNotEmpty && !completer.isCompleted) {
              completer.complete(bytes);
            }
          } catch (e) {
            lastError = e;
          } finally {
            pending--;
            if (pending <= 0 && !completer.isCompleted) {
              completer.completeError(
                lastError ?? TimeoutException('download timeout', overallTimeout),
              );
            }
          }
        })(),
      );
    }

    try {
      return await completer.future;
    } finally {
      timer.cancel();
    }
  }

  Future<Uint8List> _readBestMediaBytesForDownload(
    _ResolvedMediaItem item, {
    ValueChanged<double?>? onProgress,
  }) async {
    final candidates = _downloadCandidateUrlsForItem(item);
    if (candidates.isEmpty) {
      throw ArgumentError('empty media url');
    }

    if (!item.isVideo) {
      Object? lastError;
      for (final rawUrl in candidates) {
        final url = rawUrl.trim();
        if (url.isEmpty || _isVideoUrl(url)) continue;

        try {
          final bytes = await _readImageBytesForDownloadUrl(
            url,
            onReceiveProgress: onProgress,
          );
          if (bytes != null && bytes.isNotEmpty) {
            return bytes;
          }
        } catch (e) {
          lastError = e;
        }
      }

      throw Exception(lastError ?? 'تعذر قراءة الصورة الأصلية');
    }

    Object? lastError;
    for (final rawUrl in candidates) {
      final url = rawUrl.trim();
      if (url.isEmpty) continue;

      try {
        final bytes = await _readBytesFromUrl(
          url,
          onReceiveProgress: onProgress,
        ).timeout(
          const Duration(seconds: 45),
        );
        if (bytes.isNotEmpty) return bytes;
      } catch (e) {
        lastError = e;
      }
    }

    throw Exception(lastError ?? 'تعذر قراءة الوسائط');
  }

  Future<void> _downloadCurrentMedia() async {
    final current = _currentMediaItem;
    if (current == null) {
      _showDownloadSnackBar('لا توجد وسائط قابلة للتنزيل');
      return;
    }

    if (_isDownloading) return;

    setState(() {
      _isDownloading = true;
      _downloadProgress = null;
    });

    try {
      final sourceBytes = await _readBestMediaBytesForDownload(
        current,
        onProgress: (progress) {
          if (progress == null) {
            _setDownloadProgress(null);
            return;
          }
          _setDownloadProgress(progress * 0.84);
        },
      );

      var outputBytes = sourceBytes;
      var embeddedOverlay = false;

      // الصور لازم تنحفظ من رابط Storage نفسه، ثم نختم الكود داخل نفس ملف الصورة.
      // لا نستخدم لقطة واجهة الشاشة كبديل حتى لا تنزل الصورة مقصوصة أو بمقاس غلط.
      if (!current.isVideo) {
        _setDownloadProgress(0.86);
        Uint8List? stampedBytes;

        try {
          stampedBytes = await _buildStampedImageBytes(
            sourceBytes,
            current,
          ).timeout(const Duration(seconds: 24));
        } catch (_) {
          stampedBytes = null;
        }

        if (stampedBytes == null || stampedBytes.isEmpty) {
          throw Exception('تعذر ختم كود المنتج على الصورة');
        }

        outputBytes = stampedBytes;
        embeddedOverlay = true;
        _setDownloadProgress(0.94);
      } else {
        _setDownloadProgress(0.90);
      }

      String? savedPath;

      try {
        _setDownloadProgress(0.96);
        savedPath = await _saveMediaToNativeGallery(
          current,
          outputBytes,
          embeddedOverlay: embeddedOverlay,
        );
      } catch (_) {
        savedPath = null;
      }

      if (savedPath == null || savedPath.trim().isEmpty) {
        final preferredPath = await _resolveSingleDownloadPath(
          current,
          embeddedOverlay: embeddedOverlay,
        );

        if (preferredPath != null && preferredPath.trim().isNotEmpty) {
          try {
            await _writeBytesToPath(preferredPath, outputBytes);
            savedPath = preferredPath;
          } catch (_) {
            savedPath = await _trySaveWithDialog(
              current,
              outputBytes,
              embeddedOverlay: embeddedOverlay,
            );
          }
        } else {
          savedPath = await _trySaveWithDialog(
            current,
            outputBytes,
            embeddedOverlay: embeddedOverlay,
          );
        }
      }

      if (savedPath == null || savedPath.trim().isEmpty) {
        _showDownloadSnackBar(
          current.isVideo
              ? 'تعذر حفظ الفيديو، حاول مرة ثانية'
              : 'تعذر حفظ الصورة، حاول مرة ثانية',
        );
        return;
      }

      _setDownloadProgress(1);
      _showDownloadSnackBar(
        current.isVideo
            ? 'تم حفظ الفيديو في المعرض'
            : 'تم حفظ الصورة في المعرض',
      );
    } catch (_) {
      _showDownloadSnackBar(
        current.isVideo
            ? 'تعذر حفظ الفيديو، حاول مرة ثانية'
            : 'تعذر حفظ الصورة، حاول مرة ثانية',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadProgress = null;
        });
      }
    }
  }

  List<String> _prioritizeUniqueStrings(Iterable<String> values) {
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

    return [
      ...options.where((option) => option.id == preferredId),
      ...options.where((option) => option.id != preferredId),
    ];
  }

  List<_ResolvedMediaItem> _orderedMediaItemsForCart() {
    if (_mediaItems.isEmpty) return const [];

    final current = _currentInventoryMediaItem ?? _currentMediaItem;
    if (current == null) {
      return _mediaItems.toList(growable: false);
    }

    return [
      current,
      ..._mediaItems.where((item) => item.id != current.id),
    ];
  }

  List<Map<String, dynamic>> _buildCartMediaMaps() {
    return _orderedMediaItemsForCart()
        .map(
          (item) => <String, dynamic>{
            'id': item.id,
            'media_url': item.mediaUrl,
            'preview_url': item.previewUrl,
            'thumbnail_url': item.thumbnailUrl,
            'thumb_url': item.thumbnailUrl,
            'poster_url': item.posterUrl,
            'is_video': item.isVideo,
            'media_code': item.mediaCode,
            'product_code': item.productCode,
            'color_label': item.colorLabel,
            'color_hex': item.colorHex,
            'description': item.description,
            'measurements': item.measurements,
            'stock_qty': item.stockQty,
            'reserved_qty': item.reservedQty + _localReservedForMedia(item),
            'available_qty': _availableQtyForMedia(item),
          },
        )
        .toList(growable: false);
  }

  List<String> _buildCartImageUrls(
    _ResolvedMediaItem? current,
    List<Map<String, dynamic>> mediaMaps,
  ) {
    return _prioritizeUniqueStrings([
      if (current != null) current.mediaUrl,
      ...mediaMaps.map(
        (map) => _readMapString(map, ['media_url', 'url', 'image_url']) ?? '',
      ),
      ...product.imageUrls,
    ]);
  }

  ProductDetailsModel _buildCartResolvedProduct() {
    final current = _currentInventoryMediaItem ?? _currentMediaItem;
    final mediaMaps = _buildCartMediaMaps();
    final preferredColorId = _matchingColorIdForMedia(current) ?? _selectedColorId;
    final currentLocalReserved = current == null ? 0 : _localReservedForMedia(current);
    final currentStockForCart = current == null
        ? product.stockQty
        : (current.hasExplicitAvailableQty
            ? current.availableQty + currentLocalReserved
            : current.stockQty);
    final currentReservedForCart = current == null
        ? _productReservedQty + _localReservedForProduct
        : (current.hasExplicitAvailableQty
            ? currentLocalReserved
            : current.reservedQty + currentLocalReserved);

    return ProductDetailsModel(
      id: product.id,
      title: product.title,
      sku: product.sku,
      category: product.category,
      brand: product.brand,
      description: _currentDescription,
      imageUrls: _buildCartImageUrls(current, mediaMaps),
      salePrice: product.salePrice,
      wholesalePrice: product.wholesalePrice,
      purchasePrice: product.purchasePrice,
      minPrice: product.minPrice,
      oldPrice: product.oldPrice,
      stockQty: currentStockForCart,
      reservedQty: currentReservedForCart,
      isAvailable: product.isAvailable && _currentAvailableQty > 0,
      isFeatured: product.isFeatured,
      isNew: product.isNew,
      hasDiscount: product.hasDiscount,
      colors: _prioritizeVariantOptions(
        _colorOptions,
        preferredId: preferredColorId,
      ),
      sizes: _prioritizeVariantOptions(
        _sizeOptions,
        preferredId: _selectedSizeId,
      ),
      productCode: _currentCode,
      mediaItems: mediaMaps,
      material: product.material,
      source: product.source,
      addedDate: product.addedDate,
    );
  }

  void _showTopAddToCartMessage(String message) {
    if (!mounted) return;

    final overlay = Overlay.maybeOf(context);
    if (overlay == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            content: Text(
              message,
              style: const TextStyle(fontFamily: _fontFamily),
            ),
          ),
        );
      return;
    }

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: IgnorePointer(
              ignoring: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: _textPrimary,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x26000000),
                            blurRadius: 18,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.16),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: _fontFamily,
                                color: Colors.white,
                                fontSize: 12.8,
                                height: 1.35,
                                fontWeight: FontWeight.w800,
                              ),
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
      },
    );

    overlay.insert(entry);
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 1900), () {
        try {
          if (entry.mounted) entry.remove();
        } catch (_) {}
      }),
    );
  }

  void _showAddToCartMessage() {
    if (!_canBuy) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('هذا الخيار غير متوفر حالياً'),
          ),
        );
      return;
    }

    final qtyToAdd = math.min(_quantity, _effectiveStockQty);
    final cartProduct = _buildCartResolvedProduct();

    widget.onAddToCart?.call(
      cartProduct,
      qtyToAdd,
      _selectedColorId,
      _selectedSizeId,
    );

    if (mounted && qtyToAdd > 0) {
      setState(() {
        _reserveCurrentSelectionLocally(qtyToAdd);
        final nextAvailableQty = _effectiveStockQty;
        if (nextAvailableQty > 0 && _quantity > nextAvailableQty) {
          _quantity = nextAvailableQty;
        }
      });
    }

    _showTopAddToCartMessage('تمت إضافة ${cartProduct.title} إلى السلة');
  }

  _ResolvedMediaItem? _resolvedMediaItemFromDynamic(dynamic raw) {
    if (raw is! Map) return null;

    final map = Map<String, dynamic>.from(raw);
    final mediaUrl = _readMapString(map, ['media_url', 'url', 'image_url']);
    if (mediaUrl == null || mediaUrl.trim().isEmpty) return null;

    final isVideo =
        _readMapBool(map, ['is_video', 'video']) ?? _isVideoUrl(mediaUrl);

    return _ResolvedMediaItem(
      id: _readMapString(map, ['id']) ?? mediaUrl,
      mediaUrl: mediaUrl,
      previewUrl: _readMapString(map, ['preview_url', 'previewUrl']),
      thumbnailUrl: _readMapString(map, ['thumbnail_url', 'thumb_url', 'thumbnailUrl', 'thumbUrl']),
      posterUrl: _readMapString(map, ['poster_url', 'posterUrl']),
      isVideo: isVideo,
      mediaCode: _readMapString(map, ['media_code', 'code']) ?? _productCode,
      productCode:
          _readMapString(map, ['product_code', 'sku_code']) ?? _productCode,
      colorLabel: _readMapString(map, ['color_label', 'color_name', 'label']),
      colorHex: _readMapString(map, ['color_hex', 'hex_color']),
      description: _readMapString(
            map,
            ['description', 'desc', 'details', 'product_description'],
          ) ??
          _productFallbackDescription,
      measurements: _readMapString(
            map,
            ['measurements', 'measurement', 'dimensions', 'size_label', 'sizes'],
          ) ??
          _productFallbackMeasurements,
      stockQty: _readMapInt(map, ['stock_qty', 'qty', 'quantity']) ??
          product.stockQty,
      reservedQty: _readMapInt(map, ['reserved_qty', 'reservedQty']) ??
          _productReservedQty,
      explicitAvailableQty: _readMapInt(map, ['available_qty', 'availableQty']),
    );
  }

  String? _readMapString(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;
      final text = value.toString().trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  bool? _readMapBool(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is bool) return value;
      if (value is num) return value != 0;
      if (value is String) {
        final text = value.trim().toLowerCase();
        if (text == 'true' || text == '1') return true;
        if (text == 'false' || text == '0') return false;
      }
    }
    return null;
  }

  int? _readMapInt(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String && value.trim().isNotEmpty) {
        final parsed = int.tryParse(value.replaceAll(',', '').trim());
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  String _formatNumber(num value) {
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

  String _displayPrice(num value) {
    return '${_formatNumber(value)} د.ع';
  }

  String _hexFromColor(Color? color) {
    if (color == null) return '';
    final value = color.value.toRadixString(16).padLeft(8, '0').toUpperCase();
    return '#${value.substring(2)}';
  }

  Color? _tryParseHexColor(String value) {
    final cleaned = value.replaceAll('#', '').trim();
    if (cleaned.length != 6 && cleaned.length != 8) return null;
    final full = cleaned.length == 6 ? 'FF$cleaned' : cleaned;
    final intValue = int.tryParse(full, radix: 16);
    if (intValue == null) return null;
    return Color(intValue);
  }

  static const int _maxStampedDownloadLongSide = 2200;
  static const int _retryStampedDownloadLongSide = 1600;

  int? _readUint16BigEndian(Uint8List bytes, int offset) {
    if (offset < 0 || offset + 1 >= bytes.length) return null;
    return (bytes[offset] << 8) | bytes[offset + 1];
  }

  int? _readUint24LittleEndian(Uint8List bytes, int offset) {
    if (offset < 0 || offset + 2 >= bytes.length) return null;
    return bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16);
  }

  int? _readUint32BigEndian(Uint8List bytes, int offset) {
    if (offset < 0 || offset + 3 >= bytes.length) return null;
    return (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
  }

  Size? _readImageSizeFromHeader(Uint8List bytes) {
    if (bytes.length < 24) return null;

    // PNG: 89 50 4E 47 0D 0A 1A 0A, IHDR starts at byte 12.
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      final width = _readUint32BigEndian(bytes, 16);
      final height = _readUint32BigEndian(bytes, 20);
      if (width != null && height != null && width > 0 && height > 0) {
        return Size(width.toDouble(), height.toDouble());
      }
    }

    // JPEG: read SOF markers without decoding the full bitmap.
    if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      var offset = 2;
      while (offset + 9 < bytes.length) {
        while (offset < bytes.length && bytes[offset] != 0xFF) {
          offset++;
        }
        while (offset < bytes.length && bytes[offset] == 0xFF) {
          offset++;
        }
        if (offset >= bytes.length) break;

        final marker = bytes[offset++];
        if (marker == 0xD9 || marker == 0xDA) break;
        if (offset + 1 >= bytes.length) break;

        final segmentLength = _readUint16BigEndian(bytes, offset);
        if (segmentLength == null || segmentLength < 2) break;

        final isStartOfFrame = marker == 0xC0 ||
            marker == 0xC1 ||
            marker == 0xC2 ||
            marker == 0xC3 ||
            marker == 0xC5 ||
            marker == 0xC6 ||
            marker == 0xC7 ||
            marker == 0xC9 ||
            marker == 0xCA ||
            marker == 0xCB ||
            marker == 0xCD ||
            marker == 0xCE ||
            marker == 0xCF;

        if (isStartOfFrame && offset + 6 < bytes.length) {
          final height = _readUint16BigEndian(bytes, offset + 3);
          final width = _readUint16BigEndian(bytes, offset + 5);
          if (width != null && height != null && width > 0 && height > 0) {
            return Size(width.toDouble(), height.toDouble());
          }
        }

        offset += segmentLength;
      }
    }

    // WebP VP8X / VP8L / VP8 basic dimensions.
    if (bytes.length >= 30 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      final chunk = String.fromCharCodes(bytes.sublist(12, 16));
      if (chunk == 'VP8X' && bytes.length >= 30) {
        final widthMinusOne = _readUint24LittleEndian(bytes, 24);
        final heightMinusOne = _readUint24LittleEndian(bytes, 27);
        if (widthMinusOne != null && heightMinusOne != null) {
          final width = widthMinusOne + 1;
          final height = heightMinusOne + 1;
          if (width > 0 && height > 0) {
            return Size(width.toDouble(), height.toDouble());
          }
        }
      } else if (chunk == 'VP8L' && bytes.length >= 25) {
        final b0 = bytes[21];
        final b1 = bytes[22];
        final b2 = bytes[23];
        final b3 = bytes[24];
        final width = 1 + (((b1 & 0x3F) << 8) | b0);
        final height = 1 + ((b3 << 6) | (b2 >> 2) | ((b1 & 0xC0) << 6));
        if (width > 0 && height > 0) {
          return Size(width.toDouble(), height.toDouble());
        }
      } else if (chunk == 'VP8 ' && bytes.length >= 30) {
        final width = bytes[26] | ((bytes[27] & 0x3F) << 8);
        final height = bytes[28] | ((bytes[29] & 0x3F) << 8);
        if (width > 0 && height > 0) {
          return Size(width.toDouble(), height.toDouble());
        }
      }
    }

    return null;
  }

  Size _stampedDecodeTargetSize({
    required Size? originalSize,
    required int maxLongSide,
  }) {
    if (originalSize == null ||
        originalSize.width <= 0 ||
        originalSize.height <= 0) {
      return Size(maxLongSide.toDouble(), maxLongSide.toDouble());
    }

    final longestSide = math.max(originalSize.width, originalSize.height);
    if (longestSide <= maxLongSide) return originalSize;

    final scale = maxLongSide / longestSide;
    final targetWidth = math.max(1, (originalSize.width * scale).round());
    final targetHeight = math.max(1, (originalSize.height * scale).round());
    return Size(targetWidth.toDouble(), targetHeight.toDouble());
  }

  Future<Uint8List?> _tryBuildStampedImageBytesAtSize(
    Uint8List originalBytes,
    _ResolvedMediaItem item, {
    required int maxLongSide,
  }) async {
    ui.Image? sourceImage;
    ui.Image? stampedImage;
    ui.Picture? picture;

    try {
      final headerSize = _readImageSizeFromHeader(originalBytes);
      final targetSize = headerSize == null
          ? null
          : _stampedDecodeTargetSize(
              originalSize: headerSize,
              maxLongSide: maxLongSide,
            );

      final codec = await ui.instantiateImageCodec(
        originalBytes,
        targetWidth: targetSize == null
            ? maxLongSide
            : targetSize.width.round(),
        targetHeight: targetSize?.height.round(),
        allowUpscaling: false,
      );
      final frame = await codec.getNextFrame();
      sourceImage = frame.image;

      final outputWidth = sourceImage.width;
      final outputHeight = sourceImage.height;
      if (outputWidth <= 0 || outputHeight <= 0) return null;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final size = Size(outputWidth.toDouble(), outputHeight.toDouble());
      final sourceRect = Offset.zero & size;

      canvas.drawRect(
        sourceRect,
        Paint()
          ..color = Colors.white
          ..isAntiAlias = true,
      );

      canvas.drawImageRect(
        sourceImage,
        Rect.fromLTWH(
          0,
          0,
          sourceImage.width.toDouble(),
          sourceImage.height.toDouble(),
        ),
        sourceRect,
        Paint()
          ..isAntiAlias = true
          ..filterQuality = FilterQuality.medium,
      );

      _paintEmbeddedMediaCodeBadge(
        canvas: canvas,
        size: size,
        code: _mediaCodeForItem(item),
      );

      picture = recorder.endRecording();
      stampedImage = await picture.toImage(outputWidth, outputHeight);
      final byteData = await stampedImage.toByteData(
        format: ui.ImageByteFormat.png,
      );

      if (byteData == null) return null;

      final pngBytes = byteData.buffer.asUint8List();
      final jpgBytes = await _encodePngToJpgOffUiIsolate(
        pngBytes,
        quality: 88,
      );
      if (jpgBytes == null || jpgBytes.isEmpty) return null;

      return jpgBytes;
    } catch (_) {
      return null;
    } finally {
      try {
        sourceImage?.dispose();
      } catch (_) {}
      try {
        stampedImage?.dispose();
      } catch (_) {}
      try {
        picture?.dispose();
      } catch (_) {}
    }
  }

  Future<Uint8List?> _buildStampedImageBytes(
    Uint8List originalBytes,
    _ResolvedMediaItem item,
  ) async {
    // لا نختم الصور الكبيرة بالحجم الأصلي الكامل لأن هذا يسبب فشلًا على بعض
    // الموبايلات الحقيقية بسبب الذاكرة/الوقت. نحافظ على جودة جيدة للتحميل،
    // لكن نضع حدًا آمنًا لأكبر ضلع قبل الرسم والتحويل إلى JPG.
    final firstAttempt = await _tryBuildStampedImageBytesAtSize(
      originalBytes,
      item,
      maxLongSide: _maxStampedDownloadLongSide,
    );
    if (firstAttempt != null && firstAttempt.isNotEmpty) return firstAttempt;

    // محاولة ثانية بحجم أخف فقط إذا فشلت الأولى، حتى لا يفشل حفظ صور معينة.
    return _tryBuildStampedImageBytesAtSize(
      originalBytes,
      item,
      maxLongSide: _retryStampedDownloadLongSide,
    );
  }

  void _paintEmbeddedMediaCodeBadge({
    required Canvas canvas,
    required Size size,
    required String code,
  }) {
    final visibleCode = code.trim().isEmpty ? _productCode : code.trim();
    if (visibleCode.trim().isEmpty) return;

    final shortestSide = math.min(size.width, size.height);
    final safeMargin = (shortestSide * 0.018).clamp(6.0, 34.0).toDouble();
    final maxBadgeWidth = math.max(
      48.0,
      size.width - (safeMargin * 2),
    );

    // حجم الختم مضبوط ليطابق الحجم المعتمد بصرياً:
    // واضح مثل A3 في المثال، لكن بدون تكبير زائد أو تغطية للمنتج.
    var fontSize = (shortestSide * 0.072).clamp(28.0, 148.0).toDouble();
    late TextPainter textPainter;

    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(visibleCode);
    while (true) {
      textPainter = TextPainter(
        textDirection: hasArabic ? TextDirection.rtl : TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 1,
        text: TextSpan(
          text: visibleCode,
          style: TextStyle(
            color: const Color(0xFF050505),
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            height: 1.0,
            letterSpacing: 0.02,
          ),
        ),
      )..layout();

      final horizontalPadding =
          (fontSize * 0.18).clamp(7.0, 34.0).toDouble();
      final candidateWidth = textPainter.width + (horizontalPadding * 2);
      if (candidateWidth <= maxBadgeWidth || fontSize <= 14.0) break;
      fontSize -= 2.0;
    }

    final verticalPadding = (fontSize * 0.10).clamp(5.0, 22.0).toDouble();
    final horizontalPadding =
        (fontSize * 0.18).clamp(7.0, 34.0).toDouble();
    final rawBadgeWidth = textPainter.width + (horizontalPadding * 2);
    final badgeWidth = math.min(rawBadgeWidth, maxBadgeWidth).toDouble();
    final badgeHeight = textPainter.height + (verticalPadding * 2);

    // الموقع المعتمد: يبقى أسفل يمين الصورة، لكن مرفوع تقريباً
    // بمقدار 3 أضعاف ارتفاع الشارة الحالية، ومزاح لليسار قليلاً.
    final rightInset = ((shortestSide * 0.026).clamp(8.0, 48.0) +
            (badgeHeight * 0.45))
        .toDouble();
    final bottomInset = ((shortestSide * 0.046).clamp(14.0, 82.0) +
            (badgeHeight * 3.0))
        .toDouble();
    final left = (size.width - rightInset - badgeWidth).clamp(
      safeMargin,
      math.max(safeMargin, size.width - badgeWidth - safeMargin),
    ).toDouble();
    final top = (size.height - bottomInset - badgeHeight).clamp(
      safeMargin,
      math.max(safeMargin, size.height - badgeHeight - safeMargin),
    ).toDouble();

    final badgeRect = Rect.fromLTWH(
      left,
      top,
      badgeWidth,
      badgeHeight,
    );

    final radius =
        Radius.circular((badgeHeight * 0.12).clamp(4.0, 12.0).toDouble());
    final badgeRRect = RRect.fromRectAndRadius(badgeRect, radius);

    final shadowPath = Path()..addRRect(badgeRRect);
    canvas.drawShadow(
      shadowPath,
      const Color(0x55000000),
      math.max(2.0, fontSize * 0.10).toDouble(),
      true,
    );

    canvas.drawRRect(
      badgeRRect,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..isAntiAlias = true,
    );

    final textOffset = Offset(
      badgeRect.left + ((badgeRect.width - textPainter.width) / 2),
      badgeRect.top + ((badgeRect.height - textPainter.height) / 2),
    );

    textPainter.paint(canvas, textOffset);
  }

  Widget _buildMediaCodeBadge(String code) {
    final visibleCode = code.trim().isEmpty ? _productCode : code.trim();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.98),
          borderRadius: BorderRadius.circular(5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(
            visibleCode,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            softWrap: false,
            style: const TextStyle(
              color: Color(0xFF111111),
              fontSize: 27,
              fontWeight: FontWeight.w900,
              height: 1,
              letterSpacing: 0.02,
              fontFamily: _fontFamily,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMediaCodeOverlay(
    _ResolvedMediaItem item, {
    Rect? imageRect,
    Size? containerSize,
  }) {
    if (item.isVideo) return const SizedBox.shrink();

    // الموقع المعتمد للبادج داخل العرض فقط: مزاح لليسار قليلاً ومنخفض للأسفل.
    // لا يخص الصورة المحمّلة، ولا يغير حجم الشارة أو منطق التنزيل.
    const horizontalInset = 22.0;
    const verticalInset = 46.0;
    double right = 22.0;
    double bottom = 46.0;

    if (imageRect != null &&
        containerSize != null &&
        containerSize.width > 0 &&
        containerSize.height > 0 &&
        imageRect.width > 0 &&
        imageRect.height > 0) {
      right = (containerSize.width - imageRect.right + horizontalInset).clamp(
        6.0,
        math.max(6.0, containerSize.width - 6.0),
      ).toDouble();
      bottom = (containerSize.height - imageRect.bottom + verticalInset).clamp(
        6.0,
        math.max(6.0, containerSize.height - 6.0),
      ).toDouble();
    }

    return Positioned(
      right: right,
      bottom: bottom,
      child: IgnorePointer(
        child: _buildMediaCodeBadge(_mediaCodeForItem(item)),
      ),
    );
  }

  Widget _buildMainMediaPage({
    required _ResolvedMediaItem item,
    required int index,
  }) {
    final mediaFrame = BoxDecoration(
      color: const Color(0xFFE7E7E7),
      borderRadius: BorderRadius.circular(30),
    );

    Widget mediaContent;

    if (item.isVideo) {
      if (_activeVideoIndex == index &&
          _activeVideoUrl == item.mediaUrl.trim() &&
          _videoController != null &&
          _videoController!.value.isInitialized &&
          !_isVideoInitializing) {
        final controller = _videoController!;
        mediaContent = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.contain,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          ),
        );
      } else {
        final poster = _posterImageForVideoItem(item);
        final posterUrl = _posterUrlForVideoItem(item);
        mediaContent = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _startCurrentVideoPlayback,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (poster != null || posterUrl.isNotEmpty)
                _buildFastNetworkImage(
                  url: poster?.mediaUrl ?? posterUrl,
                  previewUrl: poster?.previewUrl ?? posterUrl,
                  thumbnailUrl: poster?.thumbnailUrl ?? posterUrl,
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                  cacheWidth: _posterMediaCacheWidth,
                  loadingWidget: const SizedBox.shrink(),
                  errorWidget: const SizedBox.shrink(),
                ),
              Container(
                color: Colors.black.withOpacity(poster == null ? 0.00 : 0.08),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.84),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(.10),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        size: 34,
                        color: Color(0xFF5F5F5F),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_isVideoInitializing)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF6F6F6F),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      }
    } else {
      mediaContent = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final containerSize = Size(
              constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
              constraints.maxHeight.isFinite ? constraints.maxHeight : 0,
            );
            final imageSize = _knownMainImageSizeForItem(item);
            final imageRect = imageSize == null
                ? (Offset.zero & containerSize)
                : _fittedMainImageRect(
                    imageSize: imageSize,
                    containerSize: containerSize,
                  );

            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: _buildFastNetworkImage(
                    url: item.mediaUrl,
                    previewUrl: item.previewUrl,
                    thumbnailUrl: item.thumbnailUrl,
                    stableFirstFrame: true,
                    fit: BoxFit.contain,
                    alignment: Alignment.center,
                    width: double.infinity,
                    height: double.infinity,
                    cacheWidth: _mainMediaCacheWidth,
                    loadingWidget: const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    ),
                    errorWidget: const _ProductHeroPlaceholder(),
                  ),
                ),
                _buildMediaCodeOverlay(
                  item,
                  imageRect: imageRect,
                  containerSize: containerSize,
                ),
              ],
            );
          },
        ),
      );
    }

    return RepaintBoundary(
      child: Container(
        decoration: mediaFrame,
        alignment: Alignment.center,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: mediaContent),
          ],
        ),
      ),
    );
  }

  Widget _buildInitialMainMediaLoadingPlaceholder() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFE7E7E7),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.58),
                shape: BoxShape.circle,
              ),
              child: const Padding(
                padding: EdgeInsets.all(17),
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Color(0xFF8D7D79),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'جاري تجهيز الصورة...',
              style: TextStyle(
                color: _textSecondary.withOpacity(0.88),
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                fontFamily: _fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilteredMediaPlaceholder() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFE7E7E7),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _mediaFilter == _MediaFilter.videos
                  ? Icons.videocam_off_rounded
                  : Icons.image_not_supported_outlined,
              size: 54,
              color: _textSecondary.withOpacity(0.8),
            ),
            const SizedBox(height: 12),
            Text(
              _filterEmptyMessage,
              style: const TextStyle(
                color: _textSecondary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                fontFamily: _fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      children: [
        _TopCircleButton(
          icon: Icons.arrow_forward_ios_rounded,
          onTap: () => Navigator.of(context).maybePop(),
        ),
        const Spacer(),
        _TopCircleButton(
          icon: _isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          iconColor: _isFavorite ? _danger : Colors.white,
          onTap: _toggleFavorite,
          isHighlighted: _isFavorite,
        ),
      ],
    );
  }

  Widget _buildFilterSection() {
    if (_mediaItems.isEmpty) return const SizedBox.shrink();

    return Row(
      children: [
        Expanded(
          child: _MediaFilterChip(
            label: 'الكل',
            icon: Icons.grid_view_rounded,
            selected: _mediaFilter == _MediaFilter.all,
            onTap: () => _setMediaFilter(_MediaFilter.all),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MediaFilterChip(
            label: 'صور',
            icon: Icons.image_rounded,
            selected: _mediaFilter == _MediaFilter.images,
            enabled: _hasImages,
            onTap: () => _setMediaFilter(_MediaFilter.images),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MediaFilterChip(
            label: 'فيديو',
            icon: Icons.videocam_rounded,
            selected: _mediaFilter == _MediaFilter.videos,
            enabled: _hasVideos,
            onTap: () => _setMediaFilter(_MediaFilter.videos),
          ),
        ),
      ],
    );
  }

  Widget _buildThumbnailsSection() {
    final visible = _visibleMediaItems;
    if (visible.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        shrinkWrap: true,
        itemCount: visible.length,
        reverse: false,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final item = visible[index];
          final isActive = index == _currentMediaIndex;
          final poster = item.isVideo ? _posterImageForVideoItem(item) : null;

          return GestureDetector(
            onTap: () => _goToMediaIndex(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 66,
              height: 66,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: _thumbBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isActive ? _activeThumb : _thumbBorder,
                  width: isActive ? 2.4 : 1.2,
                ),
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: _activeThumb.withOpacity(0.18),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ]
                    : null,
              ),
              child: RepaintBoundary(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: item.isVideo
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          if (poster != null)
                            _buildFastNetworkImage(
                              url: poster.mediaUrl,
                              previewUrl: poster.previewUrl,
                              thumbnailUrl: poster.thumbnailUrl,
                              preferThumbnail: true,
                              fit: BoxFit.cover,
                              width: double.infinity,
                              height: double.infinity,
                              cacheWidth: _thumbMediaCacheSize,
                              cacheHeight: _thumbMediaCacheSize,
                              loadingWidget: Container(color: Colors.white24),
                              errorWidget: Container(color: Colors.white24),
                            )
                          else
                            Container(color: Colors.white24),
                          Container(color: Colors.black.withOpacity(.10)),
                          const Center(
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 25,
                            ),
                          ),
                        ],
                      )
                    : _buildFastNetworkImage(
                        url: item.mediaUrl,
                        previewUrl: item.previewUrl,
                        thumbnailUrl: item.thumbnailUrl,
                        preferThumbnail: true,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        cacheWidth: _thumbMediaCacheSize,
                        cacheHeight: _thumbMediaCacheSize,
                        loadingWidget: Container(
                          color: Colors.white24,
                          alignment: Alignment.center,
                          child: const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                        ),
                        errorWidget: Container(
                          color: Colors.white38,
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.image_outlined,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInfoTile({
    required String label,
    required String value,
    bool allowCopy = false,
    bool compact = false,
  }) {
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              style: const TextStyle(
                fontFamily: _fontFamily,
                height: 1.6,
              ),
              children: [
                TextSpan(
                  text: '$label : ',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: compact ? 16 : 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                TextSpan(
                  text: value,
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: compact ? 15 : 14.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            textAlign: TextAlign.start,
          ),
        ),
        if (allowCopy) const SizedBox(width: 8),
        if (allowCopy)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.copy_rounded,
              size: 18,
              color: _textSecondary,
            ),
          ),
      ],
    );

    if (!allowCopy) {
      return content;
    }

    return InkWell(
      onTap: _copyCurrentCode,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: content,
      ),
    );
  }

  Widget _buildDetailsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
      decoration: BoxDecoration(
        color: _detailsCard,
        borderRadius: BorderRadius.circular(38),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.07),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  product.title.trim().isEmpty ? 'منتج' : product.title.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _DetailsActionButton(
                icon: Icons.download_rounded,
                label: _isDownloading
                    ? (_downloadProgress == null
                        ? 'جاري التنزيل'
                        : '${(_downloadProgress! * 100).clamp(0, 100).round()}%')
                    : 'تنزيل',
                onTap: _isDownloading ? null : _downloadCurrentMedia,
                isLoading: _isDownloading,
                progress: _downloadProgress,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildInfoTile(
            label: 'الكمية',
            value: '$_currentAvailableQty قطعة',
            compact: true,
          ),
          const SizedBox(height: 10),
          _buildInfoTile(
            label: 'وصف المنتج',
            value: _currentDescription,
            compact: true,
          ),
          const SizedBox(height: 10),
          _buildInfoTile(
            label: 'القياسات',
            value: _currentMeasurements,
            compact: true,
          ),
          const SizedBox(height: 10),
          _buildInfoTile(
            label: 'كود المنتج',
            value: _currentCode,
            allowCopy: true,
            compact: true,
          ),
          const SizedBox(height: 18),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    _displayPrice(_displayedPrice),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _AddToCartPill(
                  enabled: _canBuy,
                  onTap: _showAddToCartMessage,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainCard() {
    final visible = _visibleMediaItems;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _heroBg,
        borderRadius: BorderRadius.circular(38),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.10),
            blurRadius: 34,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTopBar(),
            const SizedBox(height: 10),
            RepaintBoundary(
              key: _mainMediaCaptureKey,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: Container(
                  height: 300,
                  color: const Color(0xFFE7E7E7),
                  child: visible.isEmpty
                      ? _buildFilteredMediaPlaceholder()
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            PageView.builder(
                              controller: _pageController,
                              itemCount: visible.length,
                              physics: _isInitialMainMediaReady
                                  ? const BouncingScrollPhysics()
                                  : const NeverScrollableScrollPhysics(),
                              onPageChanged: (index) async {
                                if (!mounted) return;
                                setState(() {
                                  _videoPlaybackRequested = false;
                                  _currentMediaIndex = index;
                                  final matchingId = _matchingColorIdForMedia(
                                    _resolveInventoryMediaForItem(visible[index]),
                                  );
                                  if (matchingId != null) {
                                    _selectedColorId = matchingId;
                                  }
                                });
                                await _warmUpMediaAround(index);
                                await _prepareActiveVideoIfNeeded();
                                await _refreshFavoriteState();
                              },
                              itemBuilder: (context, index) {
                                return _buildMainMediaPage(
                                  item: visible[index],
                                  index: index,
                                );
                              },
                            ),
                            if (!_isInitialMainMediaReady)
                              Positioned.fill(
                                child: _buildInitialMainMediaLoadingPlaceholder(),
                              ),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildFilterSection(),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: _buildThumbnailsSection(),
              ),
            ),
            const SizedBox(height: 12),
            _buildDetailsCard(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: _fontFamily),
        primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: _fontFamily),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: _fontFamily),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: _pageBg,
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(10, 18, 10, 24),
                    children: [
                      _buildMainCard(),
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

class _TopCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool isHighlighted;

  const _TopCircleButton({
    required this.icon,
    required this.onTap,
    this.iconColor,
    this.isHighlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Ink(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: const Color(0xFFE7E7E7),
          shape: BoxShape.circle,
          border: Border.all(
            color: isHighlighted
                ? const Color(0xFFF6C5C9)
                : const Color(0xFFE7E7E7),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Icon(
          icon,
          size: 26,
          color: iconColor ?? Colors.white,
        ),
      ),
    );
  }
}

class _DetailsActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool isLoading;
  final double? progress;

  const _DetailsActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isLoading = false,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final active = enabled || isLoading;
    final foregroundColor = active
        ? _ProductDetailsPageState._actionText
        : _ProductDetailsPageState._actionText.withOpacity(0.55);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Ink(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: active
              ? _ProductDetailsPageState._actionBg
              : _ProductDetailsPageState._actionBg.withOpacity(0.45),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(active ? 0.08 : 0.03),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2.4,
                  backgroundColor: foregroundColor.withOpacity(0.14),
                  valueColor: AlwaysStoppedAnimation<Color>(foregroundColor),
                ),
              )
            else
              Icon(
                icon,
                size: 22,
                color: foregroundColor,
              ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: foregroundColor,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                fontFamily: _ProductDetailsPageState._fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaFilterChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _MediaFilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? const Color(0xFF294F86)
        : Colors.white.withOpacity(enabled ? 0.65 : 0.32);
    final fg = selected
        ? Colors.white
        : (enabled
              ? _ProductDetailsPageState._textPrimary
              : _ProductDetailsPageState._textSecondary.withOpacity(0.6));

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected
                ? const Color(0xFF294F86)
                : Colors.white.withOpacity(0.26),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: const Color(0xFF294F86).withOpacity(0.18),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                fontFamily: _ProductDetailsPageState._fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddToCartPill extends StatelessWidget {
  final VoidCallback onTap;
  final bool enabled;

  const _AddToCartPill({
    required this.onTap,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final backgroundColor = enabled
        ? const Color(0xFFF2C6C0)
        : const Color(0xFFD0C8C7);
    final iconBubbleColor = enabled
        ? const Color(0xFFE6B0A9)
        : const Color(0xFFB8B0AF);
    final labelColor = enabled
        ? const Color(0xFF1F1A1B)
        : Colors.white.withOpacity(0.95);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(999),
        child: Ink(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: enabled
                  ? const Color(0xFFF5D7D2)
                  : Colors.white.withOpacity(0.18),
              width: 1,
            ),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.06),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: Text(
                    enabled ? 'أضف إلى السلة' : 'غير متاح',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: labelColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                ),
              ),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: iconBubbleColor,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.shopping_cart_rounded,
                  size: 14,
                  color: labelColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductHeroPlaceholder extends StatelessWidget {
  const _ProductHeroPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFE7E7E7),
          borderRadius: BorderRadius.circular(24),
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.image_outlined,
          size: 48,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _LocalDetailsStockReservation {
  final String? mediaId;
  final String? mediaUrl;
  final String? mediaCode;
  final String? selectedColorId;
  final String? selectedSizeId;
  final int quantity;

  const _LocalDetailsStockReservation({
    required this.mediaId,
    required this.mediaUrl,
    required this.mediaCode,
    required this.selectedColorId,
    required this.selectedSizeId,
    required this.quantity,
  });

  _LocalDetailsStockReservation copyWith({int? quantity}) {
    return _LocalDetailsStockReservation(
      mediaId: mediaId,
      mediaUrl: mediaUrl,
      mediaCode: mediaCode,
      selectedColorId: selectedColorId,
      selectedSizeId: selectedSizeId,
      quantity: quantity ?? this.quantity,
    );
  }

  String _normalize(String? value) => (value ?? '').trim().toLowerCase();

  bool hasSameIdentity(_LocalDetailsStockReservation other) {
    return _normalize(mediaId) == _normalize(other.mediaId) &&
        _normalize(mediaUrl) == _normalize(other.mediaUrl) &&
        _normalize(mediaCode) == _normalize(other.mediaCode) &&
        _normalize(selectedColorId) == _normalize(other.selectedColorId) &&
        _normalize(selectedSizeId) == _normalize(other.selectedSizeId);
  }
}

class _ResolvedMediaItem {
  final String id;
  final String mediaUrl;
  final String? previewUrl;
  final String? thumbnailUrl;
  final String? posterUrl;
  final bool isVideo;
  final String? mediaCode;
  final String? productCode;
  final String? colorLabel;
  final String? colorHex;
  final String? description;
  final String? measurements;
  final int stockQty;
  final int reservedQty;
  final int? explicitAvailableQty;

  const _ResolvedMediaItem({
    required this.id,
    required this.mediaUrl,
    this.previewUrl,
    this.thumbnailUrl,
    this.posterUrl,
    required this.isVideo,
    this.mediaCode,
    this.productCode,
    this.colorLabel,
    this.colorHex,
    this.description,
    this.measurements,
    required this.stockQty,
    this.reservedQty = 0,
    this.explicitAvailableQty,
  });

  bool get hasExplicitAvailableQty => explicitAvailableQty != null;

  int get availableQty {
    final explicit = explicitAvailableQty;
    if (explicit != null) {
      return explicit < 0 ? 0 : explicit;
    }
    final value = stockQty - reservedQty;
    return value < 0 ? 0 : value;
  }
}