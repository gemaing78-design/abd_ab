import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_theme.dart';

class ProductCardSelectedMedia {
  final String mediaKey;
  final String? mediaCode;
  final String? productCode;
  final String mediaUrl;
  final int availableQty;
  final int mediaIndex;
  final Map<String, dynamic> raw;

  const ProductCardSelectedMedia({
    required this.mediaKey,
    required this.mediaCode,
    required this.productCode,
    required this.mediaUrl,
    required this.availableQty,
    required this.mediaIndex,
    required this.raw,
  });
}

typedef ProductCardSelectedAddCallback = void Function(
  double customerPrice,
  ProductCardSelectedMedia selectedMedia,
);

class _RizqProductImageCache {
  static final Map<String, Future<File?>> _pendingFiles =
      <String, Future<File?>>{};
  static final Map<String, File> _memoryFiles = <String, File>{};

  static const int _targetWidth = 360;
  static const int _targetHeight = 360;
  static const int _targetQuality = 62;
  static const int _maxDiskBytes = 360 * 1024 * 1024;
  static const int _trimAfterDownloads = 18;
  static const Duration _networkTimeout = Duration(seconds: 10);
  static const int _maxSingleImageBytes = 14 * 1024 * 1024;

  static int _downloadedFilesSinceTrim = 0;

  const _RizqProductImageCache._();

  static Future<File?> getImageFile(String rawUrl) {
    final originalUrl = rawUrl.trim();
    if (originalUrl.isEmpty || _isVideoUrl(originalUrl)) {
      return Future<File?>.value(null);
    }

    final optimizedUrl = optimizedImageUrl(originalUrl);
    final cacheKey = _stableCacheKey(optimizedUrl);
    final cachedFile = _memoryFiles[cacheKey];

    if (cachedFile != null &&
        cachedFile.existsSync() &&
        cachedFile.lengthSync() > 512) {
      return Future<File?>.value(cachedFile);
    }

    final pending = _pendingFiles[cacheKey];
    if (pending != null) return pending;

    final future = _getOrDownload(
      cacheKey: cacheKey,
      optimizedUrl: optimizedUrl,
      fallbackUrl: originalUrl,
    );

    _pendingFiles[cacheKey] = future;
    future.whenComplete(() => _pendingFiles.remove(cacheKey));
    return future;
  }

  static Future<File?> _getOrDownload({
    required String cacheKey,
    required String optimizedUrl,
    required String fallbackUrl,
  }) async {
    try {
      final directory = await _cacheDirectory();
      final file = File('${directory.path}/$cacheKey.img');

      if (await file.exists()) {
        final length = await file.length();
        if (length > 512) {
          try {
            await file.setLastModified(DateTime.now());
          } catch (_) {}
          _memoryFiles[cacheKey] = file;
          return file;
        }
      }

      final downloaded = await _downloadToFile(
        file: file,
        url: optimizedUrl,
      );

      if (downloaded != null) {
        _memoryFiles[cacheKey] = downloaded;
        _trimMemoryIndex();
        unawaited(_trimDiskCacheIfNeeded());
        return downloaded;
      }

      if (fallbackUrl != optimizedUrl) {
        final fallbackDownloaded = await _downloadToFile(
          file: file,
          url: fallbackUrl,
        );

        if (fallbackDownloaded != null) {
          _memoryFiles[cacheKey] = fallbackDownloaded;
          _trimMemoryIndex();
          unawaited(_trimDiskCacheIfNeeded());
          return fallbackDownloaded;
        }
      }
    } catch (_) {}

    return null;
  }

  static Future<Directory> _cacheDirectory() async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/rizq_product_images_cache');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  static Future<File?> _downloadToFile({
    required File file,
    required String url,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;

    final client = HttpClient();
    client.connectionTimeout = _networkTimeout;
    client.idleTimeout = const Duration(seconds: 12);

    try {
      final request = await client.getUrl(uri).timeout(_networkTimeout);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'image/avif,image/webp,image/*,*/*;q=0.8',
      );
      request.headers.set(HttpHeaders.cacheControlHeader, 'max-age=31536000');

      final response = await request.close().timeout(_networkTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        return null;
      }

      final bytes = await consolidateHttpClientResponseBytes(response)
          .timeout(_networkTimeout);

      if (bytes.length <= 512 || bytes.length > _maxSingleImageBytes) {
        return null;
      }

      final tempFile = File('${file.path}.tmp');
      await tempFile.writeAsBytes(bytes, flush: false);

      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }

      final savedFile = await tempFile.rename(file.path);

      try {
        await savedFile.setLastModified(DateTime.now());
      } catch (_) {}

      _downloadedFilesSinceTrim++;
      return savedFile;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String optimizedImageUrl(String rawUrl) {
    final text = rawUrl.trim();
    if (text.isEmpty || _isVideoUrl(text)) return text;

    return text;
  }

  static String _stableCacheKey(String value) {
    final bytes = utf8.encode(value);
    var hash = 0xcbf29ce484222325;

    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }

    return hash.toRadixString(16).padLeft(16, '0');
  }

  static bool _isVideoUrl(String url) {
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

  static void _trimMemoryIndex() {
    const maxItems = 180;
    if (_memoryFiles.length <= maxItems) return;

    final keysToRemove =
        _memoryFiles.keys.take(_memoryFiles.length - maxItems).toList();

    for (final key in keysToRemove) {
      _memoryFiles.remove(key);
    }
  }

  static Future<void> _trimDiskCacheIfNeeded() async {
    if (_downloadedFilesSinceTrim < _trimAfterDownloads) return;
    _downloadedFilesSinceTrim = 0;
    await _trimDiskCache();
  }

  static Future<void> _trimDiskCache() async {
    try {
      final directory = await _cacheDirectory();
      if (!await directory.exists()) return;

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

        if (totalBytes <= _maxDiskBytes) continue;

        try {
          await file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}

class RizqProductImagePreloader {
  const RizqProductImagePreloader._();

  static Future<File?> warmImage(String rawUrl) {
    return _RizqProductImageCache.getImageFile(rawUrl);
  }

  static void warmImages(
    Iterable<String> rawUrls, {
    int limit = 32,
  }) {
    var warmed = 0;
    final seen = <String>{};

    for (final rawUrl in rawUrls) {
      if (warmed >= limit) break;

      final url = rawUrl.trim();
      if (url.isEmpty || seen.contains(url)) continue;

      seen.add(url);
      warmed++;

      unawaited(_RizqProductImageCache.getImageFile(url));
    }
  }

  static String optimizedImageUrl(String rawUrl) {
    return _RizqProductImageCache.optimizedImageUrl(rawUrl);
  }
}

class ProductCard extends StatefulWidget {
  final String title;
  final String price;
  final IconData icon;
  final ValueChanged<double> onAdd;
  final ProductCardSelectedAddCallback? onAddSelectedMedia;
  final VoidCallback? onTap;
  final int? stockQty;
  final List<String> imageUrls;
  final String? skuCode;
  final String? productCode;
  final List<Map<String, dynamic>> mediaItems;
  final bool isPrivate;

  const ProductCard({
    super.key,
    required this.title,
    required this.price,
    required this.icon,
    required this.onAdd,
    this.onAddSelectedMedia,
    this.onTap,
    this.stockQty,
    this.imageUrls = const [],
    this.skuCode,
    this.productCode,
    this.mediaItems = const [],
    this.isPrivate = false,
  });

  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard>
    with SingleTickerProviderStateMixin {
  static const String _fontFamily = 'Tajawal';

  static const Color _kThemePink = Color(0xFFE6938C);
  static const Color _kThemePinkSoft = Color(0xFFFCE8E5);
  static const Color _kThemePinkBorder = Color(0xFFF2C2BC);

  static const Color _kArrowPinkStrong = Color(0xFFE6938C);

  bool _isPressed = false;
  bool _arrowsHighlighted = false;
  int _selectedMediaIndex = 0;
  Timer? _arrowVisibilityTimer;

  late final AnimationController _addController;
  late final Animation<double> _addScale;

  File? _localPrimaryImageFile;
  String _localPrimaryImageUrl = '';
  bool _isPrimaryImageLoading = false;
  int _primaryImageLoadTicket = 0;

  String _mediaCacheFingerprint = '';
  List<_CardMediaItem> _cachedResolvedMediaItems = const <_CardMediaItem>[];
  _CardMediaItem? _cachedPrimaryMedia;
  String _preferredVisibleMediaKey = '';
  List<String> _lockedMediaDisplayOrderKeys = const <String>[];
  DateTime? _preserveCurrentMediaUntil;

  List<_CardMediaItem> get _resolvedMediaItems {
    _ensureMediaCache();
    return _cachedResolvedMediaItems;
  }

  _CardMediaItem? get _primaryMedia {
    _ensureMediaCache();
    return _cachedPrimaryMedia;
  }

  void _ensureMediaCache() {
    final nextFingerprint = _fingerprint(
      widget.imageUrls,
      widget.mediaItems,
      widget.stockQty,
    );

    if (_mediaCacheFingerprint == nextFingerprint) {
      if (_cachedResolvedMediaItems.isNotEmpty &&
          (_selectedMediaIndex < 0 ||
              _selectedMediaIndex >= _cachedResolvedMediaItems.length)) {
        _selectedMediaIndex = _pickDisplayMediaIndex(_cachedResolvedMediaItems);
        _cachedPrimaryMedia = _cachedResolvedMediaItems[_selectedMediaIndex];
        _preferredVisibleMediaKey = _cachedPrimaryMedia?.displayKey ?? '';
      }
      return;
    }

    final preferredKey = _firstNonEmptyMediaKey([
      _cachedPrimaryMedia?.displayKey,
      _preferredVisibleMediaKey,
    ]);

    final resolvedItems = _applyLockedMediaDisplayOrder(_resolveMediaItems());
    var nextIndex = 0;

    if (resolvedItems.isNotEmpty) {
      nextIndex =
          _preservedMediaIndex(preferredKey, resolvedItems) ??
          _pickDisplayMediaIndex(resolvedItems);
    }

    _mediaCacheFingerprint = nextFingerprint;
    _cachedResolvedMediaItems = resolvedItems;
    _selectedMediaIndex = nextIndex;
    _cachedPrimaryMedia =
        resolvedItems.isEmpty ? null : resolvedItems[_selectedMediaIndex];
    _preferredVisibleMediaKey = _cachedPrimaryMedia?.displayKey ?? '';
  }

  int? _preservedMediaIndex(
    String preferredKey,
    List<_CardMediaItem> items,
  ) {
    final normalized = _normalizeMediaKey(preferredKey);
    if (normalized.isEmpty || items.isEmpty) return null;

    final index = items.indexWhere(
      (item) => _normalizeMediaKey(item.displayKey) == normalized,
    );

    if (index < 0) return null;

    // UI-only stability: once a media/image is visible in this card, keep it
    // selected across stock/cart rebuilds. Quantity still updates live, and the
    // add button disables when it reaches zero. A full refresh recreates the
    // card key from FigerPage and allows a fresh quantity-based pick again.
    return index;
  }

  String _firstNonEmptyMediaKey(List<String?> values) {
    for (final value in values) {
      final text = (value ?? '').trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  String _normalizeMediaKey(String? value) {
    return (value ?? '').trim().toLowerCase();
  }

  String _stableMediaDisplayKey(_CardMediaItem item) {
    return _normalizeMediaKey(item.displayKey);
  }

  List<_CardMediaItem> _applyLockedMediaDisplayOrder(
    List<_CardMediaItem> items,
  ) {
    if (items.isEmpty) return items;

    if (_lockedMediaDisplayOrderKeys.isEmpty) {
      _lockedMediaDisplayOrderKeys = items
          .map(_stableMediaDisplayKey)
          .where((key) => key.isNotEmpty)
          .toList(growable: false);
      return items;
    }

    final itemByKey = <String, _CardMediaItem>{};
    final duplicateItems = <_CardMediaItem>[];

    for (final item in items) {
      final key = _stableMediaDisplayKey(item);
      if (key.isEmpty || itemByKey.containsKey(key)) {
        duplicateItems.add(item);
      } else {
        itemByKey[key] = item;
      }
    }

    final orderedItems = <_CardMediaItem>[];
    final usedKeys = <String>{};

    for (final key in _lockedMediaDisplayOrderKeys) {
      final item = itemByKey[key];
      if (item == null) continue;
      orderedItems.add(item);
      usedKeys.add(key);
    }

    final newItems = items.where((item) {
      final key = _stableMediaDisplayKey(item);
      return key.isEmpty || !usedKeys.contains(key);
    }).toList(growable: false);

    if (orderedItems.isEmpty) return items;

    return <_CardMediaItem>[
      ...orderedItems,
      ...newItems.where((item) => !duplicateItems.contains(item)),
      ...duplicateItems,
    ];
  }

  List<_CardMediaItem> _keepOnlyDisplayableItems(List<_CardMediaItem> items) {
    if (items.isEmpty) return items;

    // بعد أول بناء للكارد، لا نحذف أي ميديا من ترتيب العرض بسبب نزول الكمية للصفر.
    // الكمية نفسها تبقى live، وزر + يتعطل لنفس الصورة فقط.
    if (_lockedMediaDisplayOrderKeys.isNotEmpty) return items;

    final preferredKey = _normalizeMediaKey(_preferredVisibleMediaKey);
    final availableOrPreferredItems = items.where((item) {
      if (item.resolvedAvailableQty > 0) return true;
      return preferredKey.isNotEmpty &&
          _normalizeMediaKey(item.displayKey) == preferredKey;
    }).toList(growable: false);

    if (availableOrPreferredItems.isNotEmpty) {
      return availableOrPreferredItems;
    }

    return items;
  }

  List<_CardMediaItem> _resolveMediaItems() {
    if (widget.mediaItems.isNotEmpty) {
      final hasOnlyVideoRelatedMedia = widget.mediaItems.every(
        _CardMediaItem.isVideoRelatedMap,
      );

      final items = widget.mediaItems
          .map(_CardMediaItem.fromMap)
          .whereType<_CardMediaItem>()
          .where(
            (e) =>
                e.mediaUrl.trim().isNotEmpty &&
                !e.isVideo &&
                !e.isVideoPoster,
          )
          .toList(growable: false);

      if (items.isNotEmpty) {
        return _keepOnlyDisplayableItems(items);
      }

      // الكارد يعرض صور حقيقية فقط. إذا كانت كل عناصر mediaItems تخص فيديو
      // أو بوستر/معاينة فيديو، لا نرجع إلى imageUrls لأنها غالباً تكون نفس
      // بوستر الفيديو القادم من FigerPage.
      if (hasOnlyVideoRelatedMedia) {
        return const <_CardMediaItem>[];
      }
    }

    final fallbackItems = widget.imageUrls
        .where((e) => e.trim().isNotEmpty && !_isVideoUrl(e))
        .map(
          (url) => _CardMediaItem(
            id: url,
            mediaUrl: url.trim(),
            isVideo: false,
            mediaCode: widget.productCode ?? widget.skuCode,
            productCode: widget.productCode ?? widget.skuCode,
            inventoryMediaKey:
                widget.productCode ?? widget.skuCode ?? url.trim(),
            stockQty: widget.stockQty ?? 0,
            reservedQty: 0,
            availableQty: widget.stockQty ?? 0,
            rawMap: <String, dynamic>{
              'id': url,
              'media_url': url.trim(),
              'image_url': url.trim(),
              'media_code': widget.productCode ?? widget.skuCode,
              'product_code': widget.productCode ?? widget.skuCode,
              'stock_qty': widget.stockQty ?? 0,
              'reserved_qty': 0,
              'available_qty': widget.stockQty ?? 0,
              'is_video': false,
            },
          ),
        )
        .toList(growable: false);

    return _keepOnlyDisplayableItems(fallbackItems);
  }

  int _pickDisplayMediaIndex(List<_CardMediaItem> items) {
    if (items.isEmpty) return 0;

    var bestIndex = 0;
    var bestQty = -1;
    var foundImage = false;

    for (var i = 0; i < items.length; i++) {
      final item = items[i];

      if (item.isVideo || item.isVideoPoster) continue;

      final itemQty = item.resolvedAvailableQty;

      if (!foundImage || itemQty > bestQty) {
        foundImage = true;
        bestIndex = i;
        bestQty = itemQty;
      }
    }

    if (foundImage) return bestIndex;

    for (var i = 0; i < items.length; i++) {
      final itemQty = items[i].resolvedAvailableQty;
      if (itemQty > bestQty) {
        bestIndex = i;
        bestQty = itemQty;
      }
    }

    return bestIndex;
  }

  bool get _isStockPreviewPending {
    final primary = _primaryMedia;
    return primary != null && primary.isStockPreview;
  }

  int get _displayStockQty {
    final primary = _primaryMedia;
    if (primary != null) {
      if (primary.isStockPreview) return 0;
      return primary.resolvedAvailableQty;
    }

    return widget.stockQty ?? 0;
  }

  bool get _canAddCurrentMedia => !_isStockPreviewPending && _displayStockQty > 0;

  bool get _isAvailable => _isStockPreviewPending || _displayStockQty > 0;

  bool get _isLowStock =>
      !_isStockPreviewPending &&
      _isAvailable &&
      _displayStockQty > 0 &&
      _displayStockQty <= 5;

  @override
  void initState() {
    super.initState();

    _addController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      lowerBound: 0.88,
      upperBound: 1.0,
      value: 1.0,
    );

    _addScale = CurvedAnimation(
      parent: _addController,
      curve: Curves.easeOutBack,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncPrimaryMediaCache();
      _warmNearbyProductImages();
    });
  }

  @override
  void didUpdateWidget(covariant ProductCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    final oldFingerprint = _fingerprint(
      oldWidget.imageUrls,
      oldWidget.mediaItems,
      oldWidget.stockQty,
    );

    final newFingerprint = _fingerprint(
      widget.imageUrls,
      widget.mediaItems,
      widget.stockQty,
    );

    if (oldFingerprint != newFingerprint) {
      final currentMediaKey = _firstNonEmptyMediaKey([
        _cachedPrimaryMedia?.displayKey,
        _preferredVisibleMediaKey,
      ]);

      if (currentMediaKey.isNotEmpty) {
        _preferredVisibleMediaKey = currentMediaKey;
      }

      _mediaCacheFingerprint = '';
      _cachedResolvedMediaItems = const <_CardMediaItem>[];
      _cachedPrimaryMedia = null;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncPrimaryMediaCache();
        _warmNearbyProductImages();
      });
    }
  }

  @override
  void dispose() {
    _primaryImageLoadTicket++;
    _arrowVisibilityTimer?.cancel();
    _addController.dispose();
    super.dispose();
  }

  String _fingerprint(
    List<String> imageUrls,
    List<Map<String, dynamic>> mediaItems,
    int? stockQty,
  ) {
    final buffer = StringBuffer();

    buffer.write(stockQty?.toString() ?? '');
    buffer.write('|');

    for (final item in imageUrls) {
      buffer.write(item.trim());
      buffer.write('|');
    }

    for (final item in mediaItems) {
      buffer.write(
        item['media_url']?.toString() ??
            item['url']?.toString() ??
            item['image_url']?.toString() ??
            item['thumbnail_url']?.toString() ??
            item['poster_url']?.toString() ??
            item['preview_url']?.toString() ??
            '',
      );
      buffer.write('|');
      buffer.write(item['id']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['media_code']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['inventory_media_key']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['product_code']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['stock_qty']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['reserved_qty']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['available_qty']?.toString() ?? '');
      buffer.write('|');
      buffer.write(item['is_video']?.toString() ?? '');
      buffer.write('|');
    }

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

  void _syncPrimaryMediaCache() {
    final primary = _primaryMedia;

    if (primary == null || primary.isVideo || primary.isVideoPoster) {
      _primaryImageLoadTicket++;
      _localPrimaryImageFile = null;
      _localPrimaryImageUrl = '';
      _isPrimaryImageLoading = false;
      return;
    }

    final imageUrl = primary.mediaUrl.trim();
    if (imageUrl.isEmpty) return;

    if (_localPrimaryImageUrl == imageUrl &&
        (_localPrimaryImageFile != null || _isPrimaryImageLoading)) {
      return;
    }

    _localPrimaryImageUrl = imageUrl;
    _localPrimaryImageFile = null;
    _isPrimaryImageLoading = true;

    final ticket = ++_primaryImageLoadTicket;

    unawaited(
      _RizqProductImageCache.getImageFile(imageUrl).then((file) {
        if (!mounted || ticket != _primaryImageLoadTicket) return;

        setState(() {
          _localPrimaryImageFile = file;
          _isPrimaryImageLoading = false;
        });
      }).catchError((_) {
        if (!mounted || ticket != _primaryImageLoadTicket) return;

        setState(() {
          _localPrimaryImageFile = null;
          _isPrimaryImageLoading = false;
        });
      }),
    );
  }

  void _warmNearbyProductImages() {
    final items = _resolvedMediaItems;
    if (items.isEmpty) return;

    final ordered = <_CardMediaItem>[];

    void addItem(int index) {
      if (index < 0 || index >= items.length) return;

      final item = items[index];

      if (item.isVideo || item.isVideoPoster) return;

      if (ordered.any(
        (e) =>
            _normalizeMediaKey(e.displayKey) ==
            _normalizeMediaKey(item.displayKey),
      )) {
        return;
      }

      ordered.add(item);
    }

    addItem(_selectedMediaIndex);
    addItem(_selectedMediaIndex + 1);
    addItem(_selectedMediaIndex - 1);

    for (var i = 0; i < items.length && ordered.length < 4; i++) {
      addItem(i);
    }

    var warmed = 0;

    for (final item in ordered) {
      if (item.isVideo || item.isVideoPoster || item.mediaUrl.trim().isEmpty) {
        continue;
      }

      warmed++;
      unawaited(_RizqProductImageCache.getImageFile(item.mediaUrl));

      if (warmed >= 4) break;
    }
  }

  void _warmDetailsMediaForTap() {
    _warmNearbyProductImages();
  }

  Widget _buildLocalCachedImage({
    required _CardMediaItem item,
    required double iconSize,
  }) {
    _syncPrimaryMediaCache();

    final file =
        _localPrimaryImageUrl == item.mediaUrl ? _localPrimaryImageFile : null;

    final hasLocalFile =
        file != null && file.existsSync() && file.lengthSync() > 512;

    if (hasLocalFile) {
      return Image.file(
        file,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: 420,
        cacheHeight: 420,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (_, __, ___) {
          return _buildMediaPlaceholder(
            iconSize: iconSize,
            label: 'تعذر العرض',
            backgroundColor: const Color(0xFFF4F7FB),
          );
        },
      );
    }

    final optimizedUrl = _RizqProductImageCache.optimizedImageUrl(item.mediaUrl);

    return Stack(
      fit: StackFit.expand,
      children: [
        _buildMediaPlaceholder(
          iconSize: iconSize,
          backgroundColor: const Color(0xFFF4F7FB),
        ),
        Image.network(
          optimizedUrl,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: 420,
          cacheHeight: 420,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame != null || wasSynchronouslyLoaded) return child;
            return const SizedBox.shrink();
          },
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const SizedBox.shrink();
          },
          errorBuilder: (_, __, ___) {
            if (optimizedUrl != item.mediaUrl) {
              return Image.network(
                item.mediaUrl,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                cacheWidth: 420,
                cacheHeight: 420,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                errorBuilder: (_, __, ___) {
                  return _buildMediaPlaceholder(
                    iconSize: iconSize,
                    label: 'تعذر العرض',
                    backgroundColor: const Color(0xFFF4F7FB),
                  );
                },
              );
            }

            return _buildMediaPlaceholder(
              iconSize: iconSize,
              label: 'تعذر العرض',
              backgroundColor: const Color(0xFFF4F7FB),
            );
          },
        ),
        if (_isPrimaryImageLoading)
          const Positioned(
            left: 8,
            bottom: 8,
            child: SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: AppTheme.primary,
              ),
            ),
          ),
      ],
    );
  }

  double _parsePrice(String value) {
    final cleaned = value
        .replaceAll('IQD', '')
        .replaceAll('د.ع', '')
        .replaceAll(',', '')
        .replaceAll(RegExp(r'[^\d.]'), '')
        .trim();

    return double.tryParse(cleaned) ?? 0;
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

  String _formatIraqiPriceText(String rawPrice) {
    final parsedPrice = _parsePrice(rawPrice);

    if (parsedPrice > 0) {
      return '${_formatPrice(parsedPrice)} د.ع';
    }

    return rawPrice
        .replaceAll('\$', '')
        .replaceAll('IQD', 'د.ع')
        .replaceAll('دينار عراقي', 'د.ع')
        .trim();
  }

  Future<void> _handleAdd() async {
    await _addController.reverse();
    await _addController.forward();

    if (!mounted || !_canAddCurrentMedia) return;

    final currentKey = _primaryMedia?.displayKey ?? '';
    if (currentKey.trim().isNotEmpty) {
      _preferredVisibleMediaKey = currentKey;
      _preserveCurrentMediaUntil = DateTime.now().add(
        const Duration(seconds: 4),
      );
    }

    final customerPrice = _parsePrice(widget.price);
    final selectedCallback = widget.onAddSelectedMedia;
    final selectedMedia = _selectedMediaPayload();

    if (selectedCallback != null && selectedMedia != null) {
      selectedCallback(customerPrice, selectedMedia);
      return;
    }

    widget.onAdd(customerPrice);
  }

  ProductCardSelectedMedia? _selectedMediaPayload() {
    final item = _primaryMedia;
    if (item == null || item.isStockPreview) return null;

    return ProductCardSelectedMedia(
      mediaKey: item.mediaKey,
      mediaCode: item.mediaCode,
      productCode: item.productCode,
      mediaUrl: item.mediaUrl,
      availableQty: item.resolvedAvailableQty,
      mediaIndex: _selectedMediaIndex,
      raw: Map<String, dynamic>.from(item.rawMap),
    );
  }

  void _handleCardTap() {
    _warmDetailsMediaForTap();
    widget.onTap?.call();
  }

  Widget _buildMediaPlaceholder({
    required double iconSize,
    String? label,
    Color? backgroundColor,
  }) {
    return Container(
      color: backgroundColor ?? const Color(0xFFF4F7FB),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            widget.icon,
            size: iconSize,
            color: AppTheme.textSecondary.withOpacity(0.72),
          ),
          if (label != null) ...[
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: _fontFamily,
                fontSize: 11,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPrimaryMedia({
    required _CardMediaItem item,
    required double iconSize,
  }) {
    if (item.isVideo || item.isVideoPoster || _isVideoUrl(item.mediaUrl)) {
      return _buildMediaPlaceholder(
        iconSize: iconSize,
        label: 'لا توجد صورة',
        backgroundColor: const Color(0xFFF4F7FB),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        _buildMediaPlaceholder(
          iconSize: iconSize,
          backgroundColor: const Color(0xFFF4F7FB),
        ),
        _buildLocalCachedImage(
          item: item,
          iconSize: iconSize,
        ),
      ],
    );
  }

  Widget _buildStockBadge({required bool compact}) {
    if (_isStockPreviewPending) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 4 : 5,
        ),
        decoration: BoxDecoration(
          color: _kThemePinkSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _kThemePinkBorder),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.rtl,
            children: [
              SizedBox(
                width: compact ? 10 : 11,
                height: compact ? 10 : 11,
                child: const CircularProgressIndicator(
                  strokeWidth: 1.4,
                  color: _kThemePink,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'تحديث الكمية',
                style: TextStyle(
                  fontFamily: _fontFamily,
                  color: _kThemePink,
                  fontSize: compact ? 9.8 : 10.8,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!_isAvailable) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 4 : 5,
        ),
        decoration: BoxDecoration(
          color: AppTheme.danger.withOpacity(0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          'غير متوفر',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: _fontFamily,
            color: AppTheme.danger,
            fontSize: compact ? 9.2 : 10.2,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        color: _kThemePinkSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _kThemePinkBorder),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.rtl,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: compact ? 12 : 13,
              color: _kThemePink,
            ),
            const SizedBox(width: 4),
            Text(
              'الكمية : $_displayStockQty',
              style: TextStyle(
                fontFamily: _fontFamily,
                color: _kThemePink,
                fontSize: compact ? 9.8 : 10.8,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddButton({required double size}) {
    return ScaleTransition(
      scale: _addScale,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _canAddCurrentMedia ? _handleAdd : null,
          borderRadius: BorderRadius.circular(999),
          child: Ink(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: _canAddCurrentMedia ? _kThemePink : const Color(0xFFB9C2CA),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                _canAddCurrentMedia
                    ? Icons.add_rounded
                    : Icons.hourglass_empty_rounded,
                color: Colors.white,
                size: size * 0.56,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showArrowsBriefly() {
    _arrowVisibilityTimer?.cancel();

    if (mounted && !_arrowsHighlighted) {
      setState(() => _arrowsHighlighted = true);
    } else {
      _arrowsHighlighted = true;
    }

    _arrowVisibilityTimer = Timer(const Duration(milliseconds: 1250), () {
      if (!mounted) return;
      setState(() => _arrowsHighlighted = false);
    });
  }

  void _switchMedia(int delta) {
    final items = _resolvedMediaItems;
    if (items.length <= 1) return;

    final nextIndex = (_selectedMediaIndex + delta) % items.length;
    final resolvedIndex = nextIndex < 0 ? items.length - 1 : nextIndex;

    if (resolvedIndex == _selectedMediaIndex) return;

    setState(() {
      _selectedMediaIndex = resolvedIndex;
      _cachedPrimaryMedia = items[_selectedMediaIndex];
      _preferredVisibleMediaKey = _cachedPrimaryMedia?.displayKey ?? '';
      _preserveCurrentMediaUntil = DateTime.now().add(
        const Duration(seconds: 12),
      );
      _isPressed = false;
      _arrowsHighlighted = true;
    });

    _syncPrimaryMediaCache();
    _warmNearbyProductImages();
    _showArrowsBriefly();
  }

  Widget _buildMediaArrowButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final active = _isPressed || _arrowsHighlighted;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onTap,
      onTapDown: (_) {
        if (!mounted) return;

        setState(() {
          _isPressed = false;
          _arrowsHighlighted = true;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: active ? 42 : 38,
        height: active ? 42 : 38,
        alignment: Alignment.center,
        child: Icon(
          icon,
          color: _kArrowPinkStrong,
          size: active ? 38 : 34,
        ),
      ),
    );
  }

  Widget _buildMediaCounter() {
    final items = _resolvedMediaItems;
    if (items.length <= 1) return const SizedBox.shrink();

    final active = _isPressed || _arrowsHighlighted;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: active ? 0.72 : 0.0,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.22),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '${_selectedMediaIndex + 1}/${items.length}',
            style: const TextStyle(
              fontFamily: _fontFamily,
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMediaSection({
    required double mediaRadius,
    required double iconSize,
  }) {
    final primary = _primaryMedia;

    return ClipRRect(
      borderRadius: BorderRadius.circular(mediaRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (primary != null)
            _buildPrimaryMedia(
              item: primary,
              iconSize: iconSize,
            )
          else
            _buildMediaPlaceholder(
              iconSize: iconSize,
              label: 'لا توجد صورة',
              backgroundColor: const Color(0xFFF4F7FB),
            ),
          if (_resolvedMediaItems.length > 1) ...[
            PositionedDirectional(
              start: 1,
              top: 0,
              bottom: 0,
              child: Center(
                child: _buildMediaArrowButton(
                  icon: Icons.chevron_left_rounded,
                  onTap: () => _switchMedia(-1),
                ),
              ),
            ),
            PositionedDirectional(
              end: 1,
              top: 0,
              bottom: 0,
              child: Center(
                child: _buildMediaArrowButton(
                  icon: Icons.chevron_right_rounded,
                  onTap: () => _switchMedia(1),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 7,
              child: Center(child: _buildMediaCounter()),
            ),
          ],
          if (widget.isPrivate)
            PositionedDirectional(
              top: 8,
              start: 8,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C3AED).withOpacity(0.92),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withOpacity(0.40),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.10),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Text(
                    'خاص',
                    style: TextStyle(
                      fontFamily: _fontFamily,
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 8,
            right: 8,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: _isLowStock ? 1 : 0,
              child: IgnorePointer(
                ignoring: !_isLowStock,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50.withOpacity(0.96),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'باقي $_displayStockQty',
                    style: TextStyle(
                      fontFamily: _fontFamily,
                      color: Colors.orange.shade800,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!_isAvailable)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: true,
                child: Container(
                  color: Colors.white.withOpacity(0.30),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.96),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'نفد المخزون',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        color: AppTheme.danger,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formattedPrice = _formatIraqiPriceText(widget.price);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : (width * 1.58);

        final compact = width < 176;

        final cardRadius = compact ? 20.0 : 22.0;
        final mediaRadius = compact ? 16.0 : 18.0;
        final iconSize = compact ? 28.0 : 32.0;
        final titleFont = compact ? 12.0 : 12.8;
        final priceFont = compact ? 13.8 : 14.8;
        final addButtonSize = compact ? 32.0 : 36.0;
        final horizontalPadding = compact ? 8.0 : 10.0;
        final verticalPadding = compact ? 7.0 : 8.0;

        final bottomSectionMin = compact ? 90.0 : 98.0;
        final maxSquareMedia = width;

        final mediaHeight = (height - bottomSectionMin)
            .clamp(0.0, maxSquareMedia)
            .toDouble();

        final safeMediaHeight = mediaHeight < (width * 0.72)
            ? (width * 0.72).clamp(0.0, maxSquareMedia).toDouble()
            : mediaHeight;

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _handleCardTap,
            borderRadius: BorderRadius.circular(cardRadius),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            onTapDown: (_) {
              if (!mounted) return;

              setState(() {
                _isPressed = true;
                _arrowsHighlighted = true;
              });

              _showArrowsBriefly();
            },
            onTapUp: (_) {
              if (!mounted) return;
              setState(() => _isPressed = false);
            },
            onTapCancel: () {
              if (!mounted) return;
              setState(() => _isPressed = false);
            },
            child: AnimatedScale(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              scale: _isPressed ? 0.988 : 1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(cardRadius),
                  border: Border.all(
                    color: const Color(0xFFE8EEF4),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color:
                          Colors.black.withOpacity(_isPressed ? 0.055 : 0.04),
                      blurRadius: _isPressed ? 14 : 12,
                      offset: Offset(0, _isPressed ? 6 : 5),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: safeMediaHeight,
                      width: double.infinity,
                      child: RepaintBoundary(
                        child: _buildMediaSection(
                          mediaRadius: mediaRadius,
                          iconSize: iconSize,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          verticalPadding,
                          horizontalPadding,
                          verticalPadding,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontFamily: _fontFamily,
                                color: const Color(0xFF212B36),
                                fontSize: titleFont,
                                fontWeight: FontWeight.w800,
                                height: 1.18,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                formattedPrice,
                                maxLines: 1,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontFamily: _fontFamily,
                                  color: const Color(0xFF1A1F24),
                                  fontSize: priceFont,
                                  fontWeight: FontWeight.w900,
                                  height: 1,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              textDirection: TextDirection.rtl,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _buildAddButton(size: addButtonSize),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: _buildStockBadge(compact: compact),
                                  ),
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
      },
    );
  }
}

class _CardMediaItem {
  final String id;
  final String mediaUrl;
  final bool isVideo;
  final bool isVideoPoster;
  final String? mediaCode;
  final String? productCode;
  final String? inventoryMediaKey;
  final int stockQty;
  final int reservedQty;
  final int? availableQty;
  final String? colorHex;
  final bool isStockPreview;
  final Map<String, dynamic> rawMap;

  const _CardMediaItem({
    required this.id,
    required this.mediaUrl,
    required this.isVideo,
    this.isVideoPoster = false,
    required this.stockQty,
    required this.reservedQty,
    required this.availableQty,
    this.mediaCode,
    this.productCode,
    this.inventoryMediaKey,
    this.colorHex,
    this.isStockPreview = false,
    this.rawMap = const <String, dynamic>{},
  });

  String get mediaKey {
    final direct = _firstString(<dynamic>[
      inventoryMediaKey,
      mediaCode,
      productCode,
      id,
      mediaUrl,
    ]);

    return direct ?? mediaUrl;
  }

  String get displayKey {
    final direct = _firstString(<dynamic>[
      id,
      mediaUrl,
      inventoryMediaKey,
      mediaCode,
      productCode,
    ]);

    return direct ?? mediaUrl;
  }

  int get resolvedAvailableQty {
    if (availableQty != null) {
      return availableQty! < 0 ? 0 : availableQty!;
    }

    final value = stockQty - reservedQty;
    return value < 0 ? 0 : value;
  }

  static _CardMediaItem? fromMap(Map<String, dynamic> map) {
    // مهم جداً: كارد الصفحة الرئيسية يعرض صور فقط.
    // لا نسمح لأي فيديو، بوستر فيديو، preview فيديو، أو عنصر مبني من فيديو
    // بالدخول إلى التقليب حتى لو كان رابط العرض الحالي jpg/png.
    if (isVideoRelatedMap(map)) return null;

    final rawUrl = _firstString(<dynamic>[
      map['media_url'],
      map['mediaUrl'],
      map['url'],
      map['image_url'],
      map['imageUrl'],
    ]);

    final rawIsVideo = (_readBool(map['is_video']) ??
            _readBool(map['isVideo']) ??
            _readBool(map['video']) ??
            _guessVideo(rawUrl ?? '')) ==
        true;

    if (rawIsVideo) return null;

    final posterUrl = _firstString(<dynamic>[
      map['thumbnail_url'],
      map['thumbnailUrl'],
      map['thumb_url'],
      map['thumbUrl'],
      map['poster_url'],
      map['posterUrl'],
      map['preview_url'],
      map['previewUrl'],
      map['cover_url'],
      map['coverUrl'],
    ]);

    final mediaUrl = posterUrl ?? rawUrl;

    if (mediaUrl == null || mediaUrl.trim().isEmpty) return null;
    if (_guessVideo(mediaUrl)) return null;

    final stockQty = _readInt(map['stock_qty']) ??
        _readInt(map['stockQty']) ??
        _readInt(map['qty']) ??
        _readInt(map['quantity']) ??
        0;

    final reservedQty = _readInt(map['reserved_qty']) ??
        _readInt(map['reservedQty']) ??
        0;

    final availableQty = _readInt(map['available_qty']) ??
        _readInt(map['availableQty']);

    final isStockPreview = (_readBool(map['is_fast_cover']) ??
            _readBool(map['isFastCover']) ??
            _readBool(map['is_local_fast_cover']) ??
            _readBool(map['isLocalFastCover']) ??
            _readBool(map['is_stock_preview']) ??
            _readBool(map['isStockPreview']) ??
            false) ==
        true;

    return _CardMediaItem(
      id: (map['id'] ?? mediaUrl).toString(),
      mediaUrl: mediaUrl.trim(),
      isVideo: rawIsVideo,
      isVideoPoster: rawIsVideo,
      mediaCode: _readString(map['media_code']) ?? _readString(map['code']),
      productCode:
          _readString(map['product_code']) ?? _readString(map['sku_code']),
      inventoryMediaKey: _readString(map['inventory_media_key']) ??
          _readString(map['inventoryMediaKey']) ??
          _readString(map['orderable_media_key']) ??
          _readString(map['orderableMediaKey']),
      stockQty: stockQty,
      reservedQty: reservedQty,
      availableQty: availableQty,
      colorHex: _readString(map['color_hex']) ?? _readString(map['hex_color']),
      isStockPreview: isStockPreview,
      rawMap: Map<String, dynamic>.from(map),
    );
  }

  static String? _firstString(List<dynamic> values) {
    for (final value in values) {
      final text = _readString(value);
      if (text != null && text.isNotEmpty) return text;
    }

    return null;
  }

  static bool isVideoRelatedMap(Map<String, dynamic> map) {
    final explicitVideo = (_readBool(map['is_video']) ??
            _readBool(map['isVideo']) ??
            _readBool(map['video']) ??
            _readBool(map['is_video_poster']) ??
            _readBool(map['isVideoPoster']) ??
            _readBool(map['is_original_video']) ??
            _readBool(map['isOriginalVideo']) ??
            _readBool(map['use_light_preview']) ??
            _readBool(map['useLightPreview']) ??
            _readBool(map['disable_card_video_autoplay']) ??
            _readBool(map['disableCardVideoAutoplay']) ??
            false) ==
        true;

    if (explicitVideo) return true;

    final typeText = _firstString(<dynamic>[
      map['type'],
      map['media_type'],
      map['mediaType'],
      map['mime_type'],
      map['mimeType'],
      map['content_type'],
      map['contentType'],
      map['extension'],
      map['file_extension'],
      map['fileExtension'],
    ])
        ?.toLowerCase()
        .trim();

    if (typeText != null && typeText.isNotEmpty) {
      if (typeText.contains('video')) return true;
      final normalizedExt = typeText.startsWith('.') ? typeText : '.$typeText';
      if (_isVideoExtension(normalizedExt)) return true;
    }

    final urlValues = <dynamic>[
      map['video_url'],
      map['videoUrl'],
      map['original_media_url'],
      map['originalMediaUrl'],
      map['raw_media_url'],
      map['rawMediaUrl'],
      map['file_url'],
      map['fileUrl'],
      map['source_url'],
      map['sourceUrl'],
      map['storage_path'],
      map['storagePath'],
      map['media_url'],
      map['mediaUrl'],
      map['url'],
      map['image_url'],
      map['imageUrl'],
    ];

    for (final value in urlValues) {
      final text = _readString(value);
      if (text != null && _guessVideo(text)) return true;
    }

    return false;
  }

  static bool _isVideoExtension(String value) {
    final text = value.toLowerCase().trim();
    return text == '.mp4' ||
        text == '.mov' ||
        text == '.avi' ||
        text == '.mkv' ||
        text == '.webm' ||
        text == '.m4v' ||
        text == '.3gp';
  }

  static String? _readString(dynamic value) {
    if (value == null) return null;

    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static int? _readInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();

    return int.tryParse(value.toString().replaceAll(',', '').trim());
  }

  static bool? _readBool(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value;
    if (value is num) return value != 0;

    final text = value.toString().trim().toLowerCase();

    if (text == 'true' || text == '1' || text == 'yes') return true;
    if (text == 'false' || text == '0' || text == 'no') return false;

    return null;
  }

  static bool _guessVideo(String url) {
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
}