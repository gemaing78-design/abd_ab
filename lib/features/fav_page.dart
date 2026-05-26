import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_client.dart';
import '../core/theme/app_theme.dart';
import 'products/models/product_details_model.dart';
import 'products/pages/product_details_page.dart';

typedef FavoriteAddToCartCallback = void Function(
  ProductDetailsModel product,
  int quantity,
  String? selectedColorId,
  String? selectedSizeId,
);

const String _kFavoritesTable = 'customer_favorites';
const String _kProductsTable = 'products';
const String _kProductsSearchView = 'products_search_view';
const String _kAppFontFamily = 'Tajawal';
const int _kFavoritesSupabasePageSize = 1000;

class FavPage extends StatefulWidget {
  final FavoriteAddToCartCallback? onAddToCart;

  const FavPage({
    super.key,
    this.onAddToCart,
  });

  @override
  State<FavPage> createState() => _FavPageState();
}

enum _FavoriteFilter {
  all,
  available,
  unavailable,
}

class _FavPageState extends State<FavPage> {
  final TextEditingController _searchController = TextEditingController();

  List<_FavoriteViewModel> _items = <_FavoriteViewModel>[];
  bool _isLoading = true;
  String? _error;
  _FavoriteFilter _selectedFilter = _FavoriteFilter.all;

  User? get _currentUser => supabase.auth.currentUser;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final currentUser = _currentUser;
    if (currentUser == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = <_FavoriteViewModel>[];
        _error = 'يرجى تسجيل الدخول أولاً حتى تظهر المنتجات المفضلة.';
      });
      return;
    }

    final effectiveAccountUserId = FavoriteProductsService.effectiveAccountUserId;
    if (effectiveAccountUserId == null || effectiveAccountUserId.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = <_FavoriteViewModel>[];
        _error = 'تعذر تحديد الحساب المرتبط بالمفضلة.';
      });
      return;
    }

    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final favoriteRows = <Map<String, dynamic>>[];
      int from = 0;

      while (true) {
        final favoritesResponse = await supabase
            .from(_kFavoritesTable)
            .select()
            .eq('account_user_id', effectiveAccountUserId)
            .order('created_at', ascending: false)
            .range(from, from + _kFavoritesSupabasePageSize - 1);

        if (favoritesResponse is! List || favoritesResponse.isEmpty) break;

        favoriteRows.addAll(
          favoritesResponse
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false),
        );

        if (favoritesResponse.length < _kFavoritesSupabasePageSize) break;
        from += _kFavoritesSupabasePageSize;
      }

      if (favoriteRows.isEmpty) {
        if (!mounted) return;
        setState(() {
          _items = <_FavoriteViewModel>[];
        });
        return;
      }

      final favorites = favoriteRows
          .map(_FavoriteRow.fromMap)
          .toList(growable: false);

      final productIds = favorites
          .map((e) => e.productId.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList(growable: false);

      final liveProductsMap = await _fetchProductsMap(productIds);

      final items = favorites.map((favorite) {
        final liveProduct = liveProductsMap[favorite.productId];
        return _FavoriteViewModel(
          favorite: favorite,
          liveProduct: liveProduct,
          details: _buildDetailsModel(
            favorite: favorite,
            liveProduct: liveProduct,
          ),
        );
      }).toList(growable: true);

      if (!mounted) return;
      setState(() {
        _items = items;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل المفضلة: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<Map<String, _LiveProductRow>> _fetchProductsMap(List<String> ids) async {
    if (ids.isEmpty) return <String, _LiveProductRow>{};

    final rows = <Map<String, dynamic>>[];

    for (final chunk in _chunk(ids, 150)) {
      try {
        final response = await supabase
            .from(_kProductsSearchView)
            .select()
            .inFilter('id', chunk);

        rows.addAll(
          (response as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(growable: false),
        );
      } catch (_) {
        final response = await supabase
            .from(_kProductsTable)
            .select()
            .inFilter('id', chunk);

        rows.addAll(
          (response as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(growable: false),
        );
      }
    }

    final map = <String, _LiveProductRow>{};
    for (final row in rows) {
      final product = _LiveProductRow.fromMap(row);
      map[product.id] = product;
    }
    return map;
  }

  ProductDetailsModel _buildDetailsModel({
    required _FavoriteRow favorite,
    required _LiveProductRow? liveProduct,
  }) {
    final matchedMedia = _findMatchedMedia(
      mediaItems: liveProduct?.mediaItems ?? const <Map<String, dynamic>>[],
      mediaKey: favorite.mediaKey,
    );

    final primaryImage = _firstNonEmptyString(<String?>[
      _mediaDisplayUrl(matchedMedia),
      favorite.mediaUrl,
      liveProduct?.firstImageUrl,
      favorite.imageUrlCache,
    ]);

    final prioritizedMediaItems = _prioritizeMediaItems(
      liveProduct?.mediaItems ?? const <Map<String, dynamic>>[],
      favorite.mediaKey,
    );

    final imageUrls = _uniqueNonEmptyStrings(<String>[
      if (primaryImage != null) primaryImage,
      ...prioritizedMediaItems
          .map((item) => _mediaDisplayUrl(item) ?? '')
          .where((e) => e.trim().isNotEmpty),
      ...(liveProduct?.imageUrls ?? const <String>[]),
    ]);

    final mediaAvailableQty = _mediaAvailableQty(matchedMedia);
    final mediaStockQty = _mediaStockQty(matchedMedia);
    final mediaReservedQty = _mediaReservedQty(matchedMedia);

    final stockQty = liveProduct == null
        ? favorite.stockQtyCache
        : matchedMedia == null
            ? liveProduct.stockQty
            : mediaAvailableQty ?? mediaStockQty ?? liveProduct.stockQty;

    final reservedQty = liveProduct == null
        ? 0
        : matchedMedia == null
            ? liveProduct.reservedQty
            : mediaAvailableQty != null
                ? 0
                : mediaReservedQty;

    final availableQty = stockQty - reservedQty;
    final mediaAvailability = matchedMedia == null
        ? null
        : _mediaIsAvailable(matchedMedia);

    final liveAvailable = liveProduct == null
        ? (_asBool(favorite.isAvailableCache) && availableQty > 0)
        : ((mediaAvailability ?? _asBool(liveProduct.isAvailable)) &&
            availableQty > 0);

    final resolvedProductCode = _firstNonEmptyString(<String?>[
      _mediaCode(matchedMedia),
      favorite.productCode,
      liveProduct?.productCode,
      liveProduct?.sku,
    ]);

    return ProductDetailsModel(
      id: liveProduct?.id ?? favorite.productId,
      title: _firstNonEmptyString(<String?>[
            liveProduct?.title,
            favorite.titleCache,
          ]) ??
          'منتج محفوظ',
      sku: _firstNonEmptyString(<String?>[
            liveProduct?.sku,
            favorite.productCode,
          ]) ??
          '',
      category: _firstNonEmptyString(<String?>[
            liveProduct?.category,
            favorite.categoryCache,
          ]) ??
          'عام',
      brand: _firstNonEmptyString(<String?>[
        liveProduct?.brand,
        favorite.brandCache,
      ]),
      description: _firstNonEmptyString(<String?>[
            liveProduct?.description,
            favorite.titleCache,
          ]) ??
          '',
      imageUrls: imageUrls,
      mediaItems: prioritizedMediaItems,
      salePrice: _asDouble(liveProduct?.salePrice ?? favorite.salePriceCache),
      wholesalePrice: _asNullableDouble(liveProduct?.wholesalePrice),
      purchasePrice: _asNullableDouble(
        liveProduct?.purchasePrice ?? favorite.purchasePriceCache,
      ),
      minPrice: _asNullableDouble(liveProduct?.minPrice),
      oldPrice: _asNullableDouble(liveProduct?.oldPrice),
      stockQty: stockQty,
      reservedQty: reservedQty,
      isAvailable: liveAvailable,
      isFeatured: _asBool(liveProduct?.isFeatured),
      isNew: _asBool(liveProduct?.isNew),
      hasDiscount: _asBool(liveProduct?.hasDiscount),
      colors: liveProduct?.colors ?? const <ProductVariantOption>[],
      sizes: liveProduct?.sizes ?? const <ProductVariantOption>[],
      productCode: resolvedProductCode,
      material: liveProduct?.material,
      source: liveProduct?.source,
      addedDate: _firstNonEmptyString(<String?>[
        liveProduct?.addedDate,
        favorite.addedDateCache,
      ]),
    );
  }

  List<_FavoriteViewModel> get _filteredItems {
    final query = _searchController.text.trim().toLowerCase();

    return _items.where((item) {
      final details = item.details;
      final matchesFilter = switch (_selectedFilter) {
        _FavoriteFilter.all => true,
        _FavoriteFilter.available => item.isAvailable,
        _FavoriteFilter.unavailable => !item.isAvailable,
      };

      if (!matchesFilter) return false;
      if (query.isEmpty) return true;

      final haystack = <String>[
        details.title,
        details.category,
        details.brand ?? '',
        details.description,
        details.productCode ?? '',
        details.sku,
      ].join(' ').toLowerCase();

      return haystack.contains(query);
    }).toList(growable: false);
  }

  int get _availableCount => _items.where((e) => e.isAvailable).length;

  int get _unavailableCount => _items.where((e) => !e.isAvailable).length;

  Future<void> _removeFavorite(_FavoriteViewModel item) async {
    try {
      final removed = await FavoriteProductsService.removeFavorite(
        productId: item.favorite.productId,
        mediaKey: item.favorite.mediaKey,
      );

      if (!removed) {
        return;
      }

      if (!mounted) return;
      setState(() {
        _items = List<_FavoriteViewModel>.from(_items)
          ..removeWhere((e) =>
              e.favorite.productId == item.favorite.productId &&
              _normalizedMediaKey(e.favorite.mediaKey) ==
                  _normalizedMediaKey(item.favorite.mediaKey));
      });
    } catch (_) {
      return;
    }
  }

  void _openDetails(_FavoriteViewModel item) {
    if (item.liveProduct == null) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
          product: item.details,
          onAddToCart: widget.onAddToCart ?? _fallbackAddToCart,
        ),
      ),
    );
  }

  void _fallbackAddToCart(
    ProductDetailsModel product,
    int quantity,
    String? selectedColorId,
    String? selectedSizeId,
  ) {
    return;
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        textTheme: Theme.of(context).textTheme.apply(
              fontFamily: _kAppFontFamily,
              bodyColor: AppTheme.textPrimary,
              displayColor: AppTheme.textPrimary,
            ),
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            backgroundColor: AppTheme.background,
            elevation: 0,
            centerTitle: true,
            title: const Text(
              'المنتجات المفضلة',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: _loadFavorites,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              children: [
                _SummaryCard(
                  totalCount: _items.length,
                  availableCount: _availableCount,
                  unavailableCount: _unavailableCount,
                ),
                const SizedBox(height: 14),
                _SearchBox(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterChip(
                        title: 'الكل',
                        count: _items.length,
                        isSelected: _selectedFilter == _FavoriteFilter.all,
                        onTap: () {
                          setState(() => _selectedFilter = _FavoriteFilter.all);
                        },
                      ),
                      _FilterChip(
                        title: 'المتوفرة',
                        count: _availableCount,
                        isSelected: _selectedFilter == _FavoriteFilter.available,
                        onTap: () {
                          setState(() => _selectedFilter = _FavoriteFilter.available);
                        },
                      ),
                      _FilterChip(
                        title: 'غير المتوفرة',
                        count: _unavailableCount,
                        isSelected:
                            _selectedFilter == _FavoriteFilter.unavailable,
                        onTap: () {
                          setState(
                            () => _selectedFilter = _FavoriteFilter.unavailable,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_isLoading)
                  const _LoadingGrid()
                else if (_error != null)
                  _StateCard(
                    icon: Icons.error_outline_rounded,
                    title: 'تعذر تحميل المفضلة',
                    subtitle: _error!,
                    buttonText: 'إعادة المحاولة',
                    onPressed: _loadFavorites,
                  )
                else if (_filteredItems.isEmpty)
                  _StateCard(
                    icon: Icons.favorite_border_rounded,
                    title: _items.isEmpty
                        ? 'لا توجد منتجات مفضلة حتى الآن'
                        : 'لا توجد نتائج مطابقة',
                    subtitle: _items.isEmpty
                        ? 'عند الضغط على أيقونة القلب في المنتجات ستظهر هنا بشكل مرتب وهادئ.'
                        : 'جرّب تغيير البحث أو الفلتر حتى تظهر العناصر المطلوبة.',
                    buttonText: _items.isEmpty ? 'تحديث' : 'مسح البحث',
                    onPressed: () async {
                      if (_items.isEmpty) {
                        await _loadFavorites();
                        return;
                      }
                      _searchController.clear();
                      setState(() => _selectedFilter = _FavoriteFilter.all);
                    },
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _filteredItems.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.66,
                    ),
                    itemBuilder: (context, index) {
                      final item = _filteredItems[index];
                      return _FavoriteCard(
                        item: item,
                        onTap: () => _openDetails(item),
                        onRemove: () => _removeFavorite(item),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FavoriteHeartButton extends StatefulWidget {
  final ProductDetailsModel product;
  final Map<String, dynamic>? mediaItem;
  final double size;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onChanged;

  const FavoriteHeartButton({
    super.key,
    required this.product,
    this.mediaItem,
    this.size = 20,
    this.padding = const EdgeInsets.all(10),
    this.onChanged,
  });

  @override
  State<FavoriteHeartButton> createState() => _FavoriteHeartButtonState();
}

class _FavoriteHeartButtonState extends State<FavoriteHeartButton> {
  bool _isLoading = true;
  bool _isFavorite = false;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    try {
      final state = await FavoriteProductsService.isFavorite(
        productId: widget.product.id,
        mediaKey: FavoriteProductsService.mediaKeyFromMap(widget.mediaItem),
      );

      if (!mounted) return;
      setState(() {
        _isFavorite = state;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isFavorite = false;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggle() async {
    if (_isLoading) return;

    setState(() => _isLoading = true);
    try {
      final next = await FavoriteProductsService.toggleFavorite(
        product: widget.product,
        mediaItem: widget.mediaItem,
      );

      if (!mounted) return;
      setState(() {
        _isFavorite = next;
        _isLoading = false;
      });
      widget.onChanged?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _toggle,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: widget.padding,
          decoration: BoxDecoration(
            color: _isFavorite
                ? Colors.red.withOpacity(0.10)
                : AppTheme.surface.withOpacity(0.94),
            shape: BoxShape.circle,
            border: Border.all(
              color: _isFavorite ? Colors.red.withOpacity(0.25) : AppTheme.border,
            ),
            boxShadow: AppTheme.softShadow,
          ),
          child: _isLoading
              ? SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: const CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  _isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: widget.size,
                  color: _isFavorite ? Colors.red : AppTheme.textPrimary,
                ),
        ),
      ),
    );
  }
}

class FavoriteProductsService {
  static User? get _currentUser => supabase.auth.currentUser;

  static String? get effectiveAccountUserId {
    final user = _currentUser;
    final userId = user?.id.trim();
    if (userId == null || userId.isEmpty) return null;

    // المفضلة لازم تكون خاصة بالمستخدم المسجل نفسه فقط.
    // لا نعتمد على owner_user_id أو account_user_id من metadata حتى لا تصبح المفضلة عامة بين أكثر من مستخدم.
    return userId;
  }

  static String? mediaKeyFromMap(Map<String, dynamic>? mediaItem) {
    if (mediaItem == null) return null;
    return _firstNonEmptyString(<String?>[
      mediaItem['id']?.toString(),
      mediaItem['media_code']?.toString(),
      mediaItem['product_code']?.toString(),
      mediaItem['file_name']?.toString(),
      mediaItem['media_url']?.toString(),
      mediaItem['url']?.toString(),
      mediaItem['image_url']?.toString(),
    ]);
  }

  static Future<bool> isFavorite({
    required String productId,
    String? mediaKey,
  }) async {
    final accountUserId = effectiveAccountUserId;
    if (accountUserId == null || accountUserId.trim().isEmpty) return false;

    final normalizedMediaKey = _normalizedMediaKey(mediaKey);

    final response = await supabase
        .from(_kFavoritesTable)
        .select('id, media_key')
        .eq('account_user_id', accountUserId)
        .eq('product_id', productId);

    final rows = (response as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);

    return rows.any((row) {
      return _normalizedMediaKey(row['media_key']?.toString()) == normalizedMediaKey;
    });
  }

  static Future<bool> removeFavorite({
    required String productId,
    String? mediaKey,
  }) async {
    final accountUserId = effectiveAccountUserId;
    if (accountUserId == null || accountUserId.trim().isEmpty) return false;

    final normalizedMedia = _normalizedMediaKey(mediaKey);

    final existingResponse = await supabase
        .from(_kFavoritesTable)
        .select('id, media_key')
        .eq('account_user_id', accountUserId)
        .eq('product_id', productId);

    final existingRows = (existingResponse as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);

    final target = existingRows.cast<Map<String, dynamic>?>().firstWhere(
          (row) => _normalizedMediaKey(row?['media_key']?.toString()) == normalizedMedia,
          orElse: () => null,
        );

    if (target == null) return false;

    await supabase.from(_kFavoritesTable).delete().eq('id', target['id']);
    return true;
  }

  static Future<bool> toggleFavorite({
    required ProductDetailsModel product,
    Map<String, dynamic>? mediaItem,
  }) async {
    final currentUser = _currentUser;
    final accountUserId = effectiveAccountUserId;
    if (currentUser == null || accountUserId == null || accountUserId.trim().isEmpty) {
      throw Exception('لا يوجد مستخدم مسجل حالياً');
    }

    final mediaKey = mediaKeyFromMap(mediaItem);
    final mediaUrl = _firstNonEmptyString(<String?>[
      mediaItem?['thumbnail_url']?.toString(),
      mediaItem?['preview_url']?.toString(),
      mediaItem?['image_url']?.toString(),
      mediaItem?['media_url']?.toString(),
      mediaItem?['url']?.toString(),
      if (product.imageUrls.isNotEmpty) product.imageUrls.first,
    ]);

    final productCode = _firstNonEmptyString(<String?>[
      mediaItem?['media_code']?.toString(),
      mediaItem?['product_code']?.toString(),
      product.productCode,
      product.sku,
    ]);

    final favoriteStockQtyCache = _favoriteStockQtyCache(
      product: product,
      mediaItem: mediaItem,
    );
    final favoriteIsAvailableCache = _favoriteIsAvailableCache(
      product: product,
      mediaItem: mediaItem,
      stockQtyCache: favoriteStockQtyCache,
    );

    try {
      final rpc = await supabase.rpc(
        'toggle_customer_favorite',
        params: <String, dynamic>{
          'p_product_id': product.id,
          'p_media_key': mediaKey,
          'p_media_url': mediaUrl,
          'p_product_code': productCode,
          'p_title_cache': product.title,
          'p_category_cache': product.category,
          'p_brand_cache': product.brand,
          'p_image_url_cache': mediaUrl,
          'p_sale_price_cache': product.salePrice,
          'p_purchase_price_cache': product.purchasePrice,
          'p_stock_qty_cache': favoriteStockQtyCache,
          'p_is_available_cache': favoriteIsAvailableCache,
          'p_added_date_cache': product.addedDate,
        },
      );

      if (rpc is Map && rpc['is_favorite'] is bool) {
        return rpc['is_favorite'] as bool;
      }
    } catch (_) {
      // fallback below if rpc not created yet
    }

    final alreadyFavorite = await isFavorite(
      productId: product.id,
      mediaKey: mediaKey,
    );

    if (alreadyFavorite) {
      await removeFavorite(productId: product.id, mediaKey: mediaKey);
      return false;
    }

    await supabase.from(_kFavoritesTable).insert(<String, dynamic>{
      'account_user_id': accountUserId,
      'created_by_user_id': currentUser.id,
      'product_id': product.id,
      'media_key': mediaKey,
      'media_url': mediaUrl,
      'product_code': productCode,
      'title_cache': product.title,
      'category_cache': product.category,
      'brand_cache': product.brand,
      'image_url_cache': mediaUrl,
      'sale_price_cache': product.salePrice,
      'purchase_price_cache': product.purchasePrice,
      'stock_qty_cache': favoriteStockQtyCache,
      'is_available_cache': favoriteIsAvailableCache,
      'added_date_cache': product.addedDate,
    });

    return true;
  }
}

class _FavoriteRow {
  final String id;
  final String productId;
  final String? mediaKey;
  final String? mediaUrl;
  final String? productCode;
  final String? titleCache;
  final String? categoryCache;
  final String? brandCache;
  final String? imageUrlCache;
  final double salePriceCache;
  final double? purchasePriceCache;
  final int stockQtyCache;
  final bool isAvailableCache;
  final String? addedDateCache;
  final DateTime createdAt;

  const _FavoriteRow({
    required this.id,
    required this.productId,
    required this.mediaKey,
    required this.mediaUrl,
    required this.productCode,
    required this.titleCache,
    required this.categoryCache,
    required this.brandCache,
    required this.imageUrlCache,
    required this.salePriceCache,
    required this.purchasePriceCache,
    required this.stockQtyCache,
    required this.isAvailableCache,
    required this.addedDateCache,
    required this.createdAt,
  });

  factory _FavoriteRow.fromMap(Map<String, dynamic> map) {
    return _FavoriteRow(
      id: _asString(map['id']),
      productId: _asString(map['product_id']),
      mediaKey: _asNullableString(map['media_key']),
      mediaUrl: _asNullableString(map['media_url']),
      productCode: _asNullableString(map['product_code']),
      titleCache: _asNullableString(map['title_cache']),
      categoryCache: _asNullableString(map['category_cache']),
      brandCache: _asNullableString(map['brand_cache']),
      imageUrlCache: _asNullableString(map['image_url_cache']),
      salePriceCache: _asDouble(map['sale_price_cache']),
      purchasePriceCache: _asNullableDouble(map['purchase_price_cache']),
      stockQtyCache: _asInt(map['stock_qty_cache']),
      isAvailableCache: _asBool(map['is_available_cache']),
      addedDateCache: _asNullableString(map['added_date_cache']),
      createdAt: DateTime.tryParse(_asString(map['created_at'])) ?? DateTime.now(),
    );
  }
}

class _LiveProductRow {
  final String id;
  final String title;
  final String sku;
  final String category;
  final String? brand;
  final String description;
  final List<String> imageUrls;
  final List<Map<String, dynamic>> mediaItems;
  final double salePrice;
  final double? wholesalePrice;
  final double? purchasePrice;
  final double? minPrice;
  final double? oldPrice;
  final int stockQty;
  final int reservedQty;
  final bool isAvailable;
  final bool isFeatured;
  final bool isNew;
  final bool hasDiscount;
  final List<ProductVariantOption> colors;
  final List<ProductVariantOption> sizes;
  final String? productCode;
  final String? material;
  final String? source;
  final String? addedDate;

  const _LiveProductRow({
    required this.id,
    required this.title,
    required this.sku,
    required this.category,
    required this.brand,
    required this.description,
    required this.imageUrls,
    required this.mediaItems,
    required this.salePrice,
    required this.wholesalePrice,
    required this.purchasePrice,
    required this.minPrice,
    required this.oldPrice,
    required this.stockQty,
    required this.reservedQty,
    required this.isAvailable,
    required this.isFeatured,
    required this.isNew,
    required this.hasDiscount,
    required this.colors,
    required this.sizes,
    required this.productCode,
    required this.material,
    required this.source,
    required this.addedDate,
  });

  String? get firstImageUrl {
    if (imageUrls.isNotEmpty && imageUrls.first.trim().isNotEmpty) {
      return imageUrls.first.trim();
    }
    return null;
  }

  factory _LiveProductRow.fromMap(Map<String, dynamic> map) {
    return _LiveProductRow(
      id: _asString(map['id']),
      title: _asString(map['title']),
      sku: _firstNonEmptyString(<String?>[
            _asNullableString(map['sku']),
            _asNullableString(map['product_code']),
          ]) ??
          '',
      category: _asString(map['category'], fallback: 'عام'),
      brand: _asNullableString(map['brand']),
      description: _asString(map['description']),
      imageUrls: _resolvedImageUrls(map),
      mediaItems: _resolvedMediaItems(map),
      salePrice: _asDouble(map['sale_price']),
      wholesalePrice: _asNullableDouble(map['wholesale_price']),
      purchasePrice: _asNullableDouble(map['purchase_price']),
      minPrice: _asNullableDouble(map['min_price']),
      oldPrice: _asNullableDouble(map['old_price']),
      stockQty: _asInt(map['stock_qty']),
      reservedQty: _asInt(map['reserved_qty']),
      isAvailable: _asBool(map['is_available']),
      isFeatured: _asBool(map['is_featured']),
      isNew: _asBool(map['is_new']),
      hasDiscount: _asBool(map['has_discount']),
      colors: _variantOptionsFromJson(map['colors'], isColor: true),
      sizes: _variantOptionsFromJson(map['sizes'], isColor: false),
      productCode: _firstNonEmptyString(<String?>[
        _asNullableString(map['product_code']),
        _asNullableString(map['sku']),
      ]),
      material: _asNullableString(map['material']),
      source: _asNullableString(map['source']),
      addedDate: _asNullableString(map['added_date']),
    );
  }
}

class _FavoriteViewModel {
  final _FavoriteRow favorite;
  final _LiveProductRow? liveProduct;
  final ProductDetailsModel details;

  const _FavoriteViewModel({
    required this.favorite,
    required this.liveProduct,
    required this.details,
  });

  bool get isAvailable {
    final availableQty = details.stockQty - details.reservedQty;
    return details.isAvailable && availableQty > 0;
  }

  String get imageUrl {
    if (details.imageUrls.isNotEmpty) return details.imageUrls.first;
    return '';
  }
}

class _SummaryCard extends StatelessWidget {
  final int totalCount;
  final int availableCount;
  final int unavailableCount;

  const _SummaryCard({
    required this.totalCount,
    required this.availableCount,
    required this.unavailableCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'مفضلتك مرتبة وجاهزة',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'هنا تظهر المنتجات التي حفظتها بالقلب، مع تحديث حالتها من النظام مباشرة.',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MiniStatCard(
                  title: 'الإجمالي',
                  value: totalCount.toString(),
                  icon: Icons.favorite_border_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStatCard(
                  title: 'المتوفرة',
                  value: availableCount.toString(),
                  icon: Icons.check_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStatCard(
                  title: 'غير المتوفرة',
                  value: unavailableCount.toString(),
                  icon: Icons.inventory_2_outlined,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _MiniStatCard({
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
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Icon(icon, color: AppTheme.primary, size: 22),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _SearchBox({
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: AppTheme.textPrimary,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: 'ابحث باسم المنتج أو الكود',
          hintStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppTheme.textSecondary,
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
                  ),
                ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String title;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.title,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected ? AppTheme.primary : AppTheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isSelected ? AppTheme.primary : AppTheme.border,
              ),
              boxShadow: isSelected ? AppTheme.softShadow : null,
            ),
            child: Row(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.2,
                    fontWeight: FontWeight.w800,
                    color: isSelected ? Colors.white : AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.white.withOpacity(0.18)
                        : AppTheme.surfaceSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: isSelected ? Colors.white : AppTheme.textPrimary,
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
}

class _FavoriteCard extends StatelessWidget {
  final _FavoriteViewModel item;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _FavoriteCard({
    required this.item,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final details = item.details;
    final code = _firstNonEmptyString(<String?>[
      details.productCode,
      details.sku,
    ]);
    final availableQty = details.stockQty - details.reservedQty;
    final isMissingFromCatalog = item.liveProduct == null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(24),
                        ),
                        child: item.imageUrl.trim().isEmpty
                            ? Container(
                                color: AppTheme.surfaceSoft,
                                child: const Icon(
                                  Icons.image_not_supported_outlined,
                                  size: 34,
                                  color: AppTheme.textSecondary,
                                ),
                              )
                            : Image.network(
                                item.imageUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) {
                                  return Container(
                                    color: AppTheme.surfaceSoft,
                                    child: const Icon(
                                      Icons.broken_image_outlined,
                                      size: 34,
                                      color: AppTheme.textSecondary,
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: InkWell(
                        onTap: onRemove,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.92),
                            shape: BoxShape.circle,
                            boxShadow: AppTheme.softShadow,
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: Colors.red,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isMissingFromCatalog
                              ? Colors.black.withOpacity(0.72)
                              : (item.isAvailable
                                  ? Colors.green.withOpacity(0.90)
                                  : Colors.red.withOpacity(0.90)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isMissingFromCatalog
                              ? 'غير موجود'
                              : (item.isAvailable ? 'متوفر' : 'غير متوفر'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      details.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.2,
                        fontWeight: FontWeight.w900,
                        color: AppTheme.textPrimary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (code != null && code.trim().isNotEmpty)
                      Text(
                        code,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _formatIqd(details.salePrice),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.primaryDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'الكمية: ${availableQty < 0 ? 0 : availableQty}',
                          style: const TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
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

class _StateCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonText;
  final Future<void> Function() onPressed;

  const _StateCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: AppTheme.surfaceSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppTheme.primary, size: 38),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: () => onPressed(),
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(170, 50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(
              buttonText,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingGrid extends StatelessWidget {
  const _LoadingGrid();

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 6,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.66,
      ),
      itemBuilder: (_, __) {
        return Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSoft,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 12,
                      width: 90,
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceSoft,
                        borderRadius: BorderRadius.circular(999),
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

List<List<T>> _chunk<T>(List<T> items, int size) {
  if (items.isEmpty) return <List<T>>[];
  final chunks = <List<T>>[];
  for (int i = 0; i < items.length; i += size) {
    final end = (i + size < items.length) ? i + size : items.length;
    chunks.add(items.sublist(i, end));
  }
  return chunks;
}

List<Map<String, dynamic>> _resolvedMediaItems(Map<String, dynamic> map) {
  final raw = map['media_items'];
  if (raw is List) {
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }
  return const <Map<String, dynamic>>[];
}

List<String> _resolvedImageUrls(Map<String, dynamic> map) {
  final urls = <String>[];

  final raw = map['image_urls'];
  if (raw is List) {
    for (final item in raw) {
      final text = item?.toString().trim() ?? '';
      if (text.isNotEmpty) urls.add(text);
    }
  }

  for (final media in _resolvedMediaItems(map)) {
    final url = _mediaDisplayUrl(media) ?? '';
    if (url.trim().isNotEmpty) {
      urls.add(url.trim());
    }
  }

  return _uniqueNonEmptyStrings(urls);
}

List<ProductVariantOption> _variantOptionsFromJson(
  dynamic raw,
  {required bool isColor}
) {
  if (raw is! List) return const <ProductVariantOption>[];

  return raw.whereType<Map>().map((entry) {
    final map = Map<String, dynamic>.from(entry);
    final label = _firstNonEmptyString(<String?>[
          map['label']?.toString(),
          map['name']?.toString(),
          map['value']?.toString(),
        ]) ??
        'خيار';

    return ProductVariantOption(
      id: _firstNonEmptyString(<String?>[
            map['id']?.toString(),
            map['value']?.toString(),
            label,
          ]) ??
          label,
      label: label,
      value: _asNullableString(map['value']),
      color: isColor
          ? _parseHexColor(
              _firstNonEmptyString(<String?>[
                map['color_hex']?.toString(),
                map['hex_color']?.toString(),
                map['hex']?.toString(),
              ]),
            )
          : null,
      isAvailable: _asBool(map['is_available'] ?? true),
      stockQty: _asInt(map['stock_qty']),
      code: _asNullableString(map['code']),
    );
  }).toList(growable: false);
}

Map<String, dynamic>? _findMatchedMedia({
  required List<Map<String, dynamic>> mediaItems,
  required String? mediaKey,
}) {
  final normalized = _normalizedMediaKey(mediaKey);
  if (normalized.isEmpty) return null;

  for (final item in mediaItems) {
    final candidates = <String?>[
      item['id']?.toString(),
      item['media_code']?.toString(),
      item['product_code']?.toString(),
      item['file_name']?.toString(),
      item['media_url']?.toString(),
      item['url']?.toString(),
      item['image_url']?.toString(),
    ];

    for (final candidate in candidates) {
      if (_normalizedMediaKey(candidate) == normalized) {
        return item;
      }
    }
  }

  return null;
}

List<Map<String, dynamic>> _prioritizeMediaItems(
  List<Map<String, dynamic>> mediaItems,
  String? mediaKey,
) {
  final matched = _findMatchedMedia(mediaItems: mediaItems, mediaKey: mediaKey);
  if (matched == null) return mediaItems;

  return <Map<String, dynamic>>[
    Map<String, dynamic>.from(matched),
    ...mediaItems
        .where((item) => !identical(item, matched))
        .map((item) => Map<String, dynamic>.from(item)),
  ];
}

String? _mediaDisplayUrl(Map<String, dynamic>? media) {
  if (media == null) return null;
  return _firstNonEmptyString(<String?>[
    media['thumbnail_url']?.toString(),
    media['preview_url']?.toString(),
    media['image_url']?.toString(),
    media['poster_url']?.toString(),
    media['media_url']?.toString(),
    media['url']?.toString(),
  ]);
}

String? _mediaCode(Map<String, dynamic>? media) {
  if (media == null) return null;
  return _firstNonEmptyString(<String?>[
    media['media_code']?.toString(),
    media['product_code']?.toString(),
    media['code']?.toString(),
  ]);
}


bool _mediaHasAnyKey(Map<String, dynamic>? media, Iterable<String> keys) {
  if (media == null) return false;
  for (final key in keys) {
    if (media.containsKey(key) && media[key] != null) return true;
  }
  return false;
}

int? _mediaFirstInt(Map<String, dynamic>? media, Iterable<String> keys) {
  if (media == null) return null;
  for (final key in keys) {
    if (!media.containsKey(key) || media[key] == null) continue;
    final value = media[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    final parsed = int.tryParse(value.toString().replaceAll(',', '').trim());
    if (parsed != null) return parsed;
  }
  return null;
}

int? _mediaAvailableQty(Map<String, dynamic>? media) {
  final value = _mediaFirstInt(media, const <String>[
    'available_qty',
    'availableQty',
    'available_quantity',
    'availableQuantity',
    'remaining_qty',
    'remainingQty',
  ]);
  if (value == null) return null;
  return value < 0 ? 0 : value;
}

int? _mediaStockQty(Map<String, dynamic>? media) {
  final value = _mediaFirstInt(media, const <String>[
    'stock_qty',
    'stockQty',
    'quantity',
    'qty',
    'stock',
    'count',
  ]);
  if (value == null) return null;
  return value < 0 ? 0 : value;
}

int _mediaReservedQty(Map<String, dynamic>? media) {
  final value = _mediaFirstInt(media, const <String>[
    'reserved_qty',
    'reservedQty',
    'reserved',
  ]);
  if (value == null || value < 0) return 0;
  return value;
}

bool? _mediaIsAvailable(Map<String, dynamic>? media) {
  if (media == null) return null;
  if (!_mediaHasAnyKey(media, const <String>['is_available', 'isAvailable'])) {
    return null;
  }
  return _asBool(media['is_available'] ?? media['isAvailable']);
}

int _favoriteStockQtyCache({
  required ProductDetailsModel product,
  required Map<String, dynamic>? mediaItem,
}) {
  final mediaAvailableQty = _mediaAvailableQty(mediaItem);
  if (mediaAvailableQty != null) return mediaAvailableQty;

  final mediaStockQty = _mediaStockQty(mediaItem);
  if (mediaStockQty != null) {
    final available = mediaStockQty - _mediaReservedQty(mediaItem);
    return available < 0 ? 0 : available;
  }

  final productAvailable = product.stockQty - product.reservedQty;
  return productAvailable < 0 ? 0 : productAvailable;
}

bool _favoriteIsAvailableCache({
  required ProductDetailsModel product,
  required Map<String, dynamic>? mediaItem,
  required int stockQtyCache,
}) {
  final mediaAvailability = _mediaIsAvailable(mediaItem);
  return (mediaAvailability ?? product.isAvailable) && stockQtyCache > 0;
}

String _formatIqd(double value) {
  final rounded = value.isFinite ? value.round() : 0;
  final raw = rounded.toString();
  final buffer = StringBuffer();
  for (int i = 0; i < raw.length; i++) {
    final reverseIndex = raw.length - i;
    buffer.write(raw[i]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return '$buffer د.ع';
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

String _normalizedMediaKey(String? value) {
  return (value ?? '').trim().toLowerCase();
}

String _asString(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

String? _asNullableString(dynamic value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double _asDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim()) ?? 0;
}

double? _asNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim());
}

int _asInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim()) ?? 0;
}

bool _asBool(dynamic value) {
  if (value is bool) return value;
  final text = value?.toString().trim().toLowerCase() ?? '';
  return text == 'true' || text == '1' || text == 'yes';
}

String? _firstNonEmptyString(Iterable<String?> values) {
  for (final value in values) {
    final text = value?.trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return null;
}

Color? _parseHexColor(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  var value = raw.trim().replaceFirst('#', '');
  if (value.length == 6) value = 'FF$value';
  if (value.length != 8) return null;
  final intValue = int.tryParse(value, radix: 16);
  if (intValue == null) return null;
  return Color(intValue);
}