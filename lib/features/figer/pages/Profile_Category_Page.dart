import 'package:flutter/material.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../products/models/product_details_model.dart';
import '../../products/pages/product_details_page.dart';
import '../widgets/product_card.dart';

class ProfileCategoryPage extends StatefulWidget {
  final String categoryTitle;
  final String? coverUrl;
  final void Function(
    ProductDetailsModel product,
    int quantity,
    String? selectedColorId,
    String? selectedSizeId,
  )? onAddToCart;

  const ProfileCategoryPage({
    super.key,
    required this.categoryTitle,
    this.coverUrl,
    this.onAddToCart,
  });

  @override
  State<ProfileCategoryPage> createState() => _ProfileCategoryPageState();
}

enum _CategoryViewFilter {
  all,
  available,
  discounted,
  newest,
}

enum _CategorySortOption {
  newest,
  priceLow,
  priceHigh,
  stockHigh,
  name,
}

class _ProfileCategoryPageState extends State<ProfileCategoryPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  bool _isLoading = true;
  String? _error;

  List<_SupabaseProduct> _products = [];

  _CategoryViewFilter _selectedFilter = _CategoryViewFilter.all;
  _CategorySortOption _selectedSort = _CategorySortOption.newest;

  int _localAddedCount = 0;
  double _localAddedTotal = 0;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final response = await supabase
          .from('products')
          .select()
          .order('added_date', ascending: false)
          .order('created_at', ascending: false);

      final rows = (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final items = rows
          .map(_SupabaseProduct.fromMap)
          .where(
            (e) => _normalize(e.category) == _normalize(widget.categoryTitle),
          )
          .toList();

      if (!mounted) return;

      setState(() {
        _products = items;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  List<_SupabaseProduct> get _visibleProducts {
    final query = _normalize(_searchController.text);
    List<_SupabaseProduct> list = List<_SupabaseProduct>.from(_products);

    if (query.isNotEmpty) {
      list = list.where((product) {
        final fields = [
          product.title,
          product.sku,
          product.category,
          product.brand ?? '',
          product.description,
          product.productCode ?? '',
          product.material ?? '',
          product.source ?? '',
        ];

        return fields.any((field) => _normalize(field).contains(query));
      }).toList(growable: false);
    }

    switch (_selectedFilter) {
      case _CategoryViewFilter.all:
        break;
      case _CategoryViewFilter.available:
        list = list
            .where((e) => e.isAvailable && e.stockQty > 0)
            .toList(growable: false);
        break;
      case _CategoryViewFilter.discounted:
        list = list
            .where(
              (e) =>
                  e.hasDiscount ||
                  ((e.oldPrice ?? 0) > 0 &&
                      (e.salePrice > 0) &&
                      ((e.oldPrice ?? 0) > e.salePrice)),
            )
            .toList(growable: false);
        break;
      case _CategoryViewFilter.newest:
        list = list.where((e) => e.isNew).toList(growable: false);
        break;
    }

    switch (_selectedSort) {
      case _CategorySortOption.newest:
        list.sort((a, b) => b.sortDate.compareTo(a.sortDate));
        break;
      case _CategorySortOption.priceLow:
        list.sort(
          (a, b) => _displayProductPrice(a).compareTo(_displayProductPrice(b)),
        );
        break;
      case _CategorySortOption.priceHigh:
        list.sort(
          (a, b) => _displayProductPrice(b).compareTo(_displayProductPrice(a)),
        );
        break;
      case _CategorySortOption.stockHigh:
        list.sort((a, b) => b.stockQty.compareTo(a.stockQty));
        break;
      case _CategorySortOption.name:
        list.sort((a, b) => a.title.compareTo(b.title));
        break;
    }

    return list;
  }

  int get _availableCount {
    return _products.where((e) => e.isAvailable && e.stockQty > 0).length;
  }

  int get _discountedCount {
    return _products
        .where(
          (e) =>
              e.hasDiscount ||
              ((e.oldPrice ?? 0) > 0 &&
                  (e.salePrice > 0) &&
                  ((e.oldPrice ?? 0) > e.salePrice)),
        )
        .length;
  }

  double _displayProductPrice(_SupabaseProduct product) {
    if (product.salePrice > 0) return product.salePrice;
    if ((product.wholesalePrice ?? 0) > 0) return product.wholesalePrice!;
    if ((product.oldPrice ?? 0) > 0) return product.oldPrice!;
    return 0;
  }

  ProductDetailsModel _mapToDetails(_SupabaseProduct product) {
    return ProductDetailsModel(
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
      isAvailable: product.isAvailable && product.stockQty > 0,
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
      minPrice: product.minPrice,
      oldPrice: product.oldPrice,
      stockQty: product.stockQty,
      isAvailable: product.isAvailable,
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
  }

  void _openProductDetails(_SupabaseProduct product) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
          product: _mapToDetails(product),
          onAddToCart: _handleDetailsAddToCart,
        ),
      ),
    );
  }

  void _handleCardAdd(_SupabaseProduct product, double customerPrice) {
    final mapped = _mapToDetails(product);
    final details = _copyDetailsWithSalePrice(mapped, customerPrice);

    final defaultColorId =
        details.colors.isNotEmpty ? details.colors.first.id : null;
    final defaultSizeId =
        details.sizes.isNotEmpty ? details.sizes.first.id : null;

    if (widget.onAddToCart != null) {
      widget.onAddToCart!(
        details,
        1,
        defaultColorId,
        defaultSizeId,
      );
    } else {
      setState(() {
        _localAddedCount += 1;
        _localAddedTotal += customerPrice;
      });
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          'تمت إضافة ${product.title} بسعر ${customerPrice.toStringAsFixed(0)} د.ع',
        ),
      ),
    );
  }

  void _handleDetailsAddToCart(
    ProductDetailsModel product,
    int quantity,
    String? selectedColorId,
    String? selectedSizeId,
  ) {
    if (widget.onAddToCart != null) {
      widget.onAddToCart!(
        product,
        quantity,
        selectedColorId,
        selectedSizeId,
      );
    } else {
      setState(() {
        _localAddedCount += quantity;
        _localAddedTotal += product.salePrice * quantity;
      });
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('تمت إضافة ${product.title} × $quantity'),
      ),
    );
  }

  void _clearFilters() {
    setState(() {
      _selectedFilter = _CategoryViewFilter.all;
      _selectedSort = _CategorySortOption.newest;
      _searchController.clear();
    });
    _searchFocusNode.unfocus();
  }

  IconData _iconForCategory(String category) {
    final text = _normalize(category);

    if (text.contains('عطر')) return Icons.spa_rounded;
    if (text.contains('ساع')) return Icons.watch_rounded;
    if (text.contains('ملابس') || text.contains('دشداشة')) {
      return Icons.checkroom_rounded;
    }
    if (text.contains('حذاء')) return Icons.hiking_rounded;
    if (text.contains('شنط')) return Icons.shopping_bag_rounded;
    if (text.contains('مكياج')) return Icons.face_retouching_natural_rounded;
    if (text.contains('اكسسوار')) return Icons.auto_awesome_rounded;
    return Icons.grid_view_rounded;
  }

  double _gridAspectRatio(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 340) return 0.52;
    if (width < 360) return 0.56;
    if (width < 390) return 0.60;
    if (width < 430) return 0.64;
    if (width < 600) return 0.76;
    if (width < 900) return 0.90;
    return 0.98;
  }

  int _gridCount(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1200) return 5;
    if (width >= 900) return 4;
    if (width >= 600) return 3;
    return 2;
  }

  String _sortLabel(_CategorySortOption sort) {
    switch (sort) {
      case _CategorySortOption.newest:
        return 'الأحدث';
      case _CategorySortOption.priceLow:
        return 'السعر: الأقل';
      case _CategorySortOption.priceHigh:
        return 'السعر: الأعلى';
      case _CategorySortOption.stockHigh:
        return 'الأكثر توفراً';
      case _CategorySortOption.name:
        return 'الاسم';
    }
  }


  String _filterLabel(_CategoryViewFilter filter) {
    switch (filter) {
      case _CategoryViewFilter.all:
        return 'كل المنتجات';
      case _CategoryViewFilter.available:
        return 'المتوفر فقط';
      case _CategoryViewFilter.discounted:
        return 'العروض';
      case _CategoryViewFilter.newest:
        return 'الجديد';
    }
  }

  String _categoryHeroSubtitle() {
    final text = _normalize(widget.categoryTitle);
    if (text.contains('عطر')) {
      return 'روائح مختارة وعروض مرتبة داخل هذا القسم.';
    }
    if (text.contains('ملابس') || text.contains('دشداشة')) {
      return 'موديلات مرتبة وخيارات جاهزة للتصفح السريع.';
    }
    if (text.contains('ساع')) {
      return 'اختيارات أنيقة وتفاصيل واضحة قبل الطلب.';
    }
    if (text.contains('شنط')) {
      return 'خيارات عملية ولمسات أنيقة داخل نفس القسم.';
    }
    return 'اكتشف الجديد والمتوفر الآن داخل هذا القسم بسهولة.';
  }

  Future<void> _openSortSheet() async {
    final selected = await showModalBottomSheet<_CategorySortOption>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ترتيب المنتجات',
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                ..._CategorySortOption.values.map(
                  (option) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _selectedSort == option
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: _selectedSort == option
                          ? AppTheme.primary
                          : AppTheme.textSecondary,
                    ),
                    title: Text(
                      _sortLabel(option),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, option),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;
    setState(() => _selectedSort = selected);
  }

  Future<void> _openFilterSheet() async {
    final selected = await showModalBottomSheet<_CategoryViewFilter>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'فلترة القسم',
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                ..._CategoryViewFilter.values.map(
                  (option) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _selectedFilter == option
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: _selectedFilter == option
                          ? AppTheme.primary
                          : AppTheme.textSecondary,
                    ),
                    title: Text(
                      _filterLabel(option),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, option),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _clearFilters();
                    },
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: const Text('إعادة ضبط الكل'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;
    setState(() => _selectedFilter = selected);
  }

  @override
  Widget build(BuildContext context) {
    final products = _visibleProducts;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final hasSearch = _searchController.text.trim().isNotEmpty;
    final hasActiveFilter = _selectedFilter != _CategoryViewFilter.all;
    final hasCustomSort = _selectedSort != _CategorySortOption.newest;
    final showFeatured = !_isLoading &&
        _error == null &&
        products.length >= 3;
    final featuredProducts = showFeatured
        ? products.take(2).toList(growable: false)
        : const <_SupabaseProduct>[];
    final gridProducts = showFeatured
        ? products.skip(2).toList(growable: false)
        : products;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: GestureDetector(
        onTap: () => _searchFocusNode.unfocus(),
        child: Scaffold(
          backgroundColor: const Color(0xFFF6F8FC),
          bottomNavigationBar: _localAddedCount > 0
              ? _StickyLocalCartBar(
                  itemsCount: _localAddedCount,
                  total: _localAddedTotal,
                )
              : null,
          body: RefreshIndicator(
            onRefresh: _loadProducts,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  backgroundColor: const Color(0xFFF6F8FC),
                  surfaceTintColor: Colors.transparent,
                  leading: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  ),
                  titleSpacing: 0,
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.categoryTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        '${products.length} نتيجة جاهزة للتصفح',
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    IconButton(
                      onPressed: _openFilterSheet,
                      tooltip: 'فلترة',
                      icon: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          const Icon(Icons.tune_rounded),
                          if (hasActiveFilter)
                            Positioned(
                              top: -1,
                              right: -2,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: AppTheme.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFFF6F8FC),
                                    width: 1.6,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _openSortSheet,
                      tooltip: 'ترتيب',
                      icon: const Icon(Icons.swap_vert_rounded),
                    ),
                    IconButton(
                      onPressed: _loadProducts,
                      tooltip: 'تحديث',
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    const SizedBox(width: 4),
                  ],
                  bottom: PreferredSize(
                    preferredSize: const Size.fromHeight(1),
                    child: Container(
                      height: 1,
                      color: Colors.black.withOpacity(0.03),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 18 + bottomInset),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate(
                      [
                        _CategoryHeaderBanner(
                          title: widget.categoryTitle,
                          coverUrl: widget.coverUrl,
                          icon: _iconForCategory(widget.categoryTitle),
                          subtitle: _categoryHeroSubtitle(),
                          productCount: _products.length,
                          availableCount: _availableCount,
                          discountedCount: _discountedCount,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: _StatsCard(
                                title: 'كل المنتجات',
                                value: '${_products.length}',
                                icon: Icons.inventory_2_outlined,
                                highlighted: true,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatsCard(
                                title: 'المتوفر',
                                value: '$_availableCount',
                                icon: Icons.check_circle_outline_rounded,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatsCard(
                                title: 'العروض',
                                value: '$_discountedCount',
                                icon: Icons.local_offer_outlined,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _SearchAndFiltersCard(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          selectedFilterLabel: _filterLabel(_selectedFilter),
                          selectedSortLabel: _sortLabel(_selectedSort),
                          onChanged: (_) => setState(() {}),
                          onClearFilters: _clearFilters,
                          onOpenSort: _openSortSheet,
                          onOpenFilters: _openFilterSheet,
                          hasSearch: hasSearch,
                          hasActiveFilter: hasActiveFilter || hasCustomSort,
                        ),
                        const SizedBox(height: 12),
                        if (!_isLoading && _error == null && _products.isNotEmpty)
                          _ResultsInfoBar(
                            shownCount: products.length,
                            totalCount: _products.length,
                            filterLabel: _filterLabel(_selectedFilter),
                            sortLabel: _sortLabel(_selectedSort),
                            hasSearch: hasSearch,
                          ),
                        if (_isLoading)
                          const _LoadingGridState()
                        else if (_error != null)
                          _ErrorStateCard(
                            message: _error!,
                            onRetry: _loadProducts,
                          )
                        else if (_products.isEmpty)
                          _EmptyCategoryState(
                            title: widget.categoryTitle,
                            reason:
                                'لا توجد منتجات مربوطة بهذا القسم حالياً من صفحة إضافة المنتج.',
                          )
                        else if (products.isEmpty)
                          _EmptyCategoryState(
                            title: widget.categoryTitle,
                            reason:
                                'لا توجد نتائج مطابقة داخل هذا القسم حسب البحث أو الفلترة الحالية.',
                          )
                        else ...[
                          if (showFeatured) ...[
                            const SizedBox(height: 8),
                            const _SectionHeader(
                              title: 'مختارات من هذا القسم',
                              subtitle: 'بداية أسرع بأفضل العناصر الظاهرة حالياً',
                            ),
                            const SizedBox(height: 12),
                            _FeaturedProductsSection(
                              products: featuredProducts,
                              iconBuilder: _iconForCategory,
                              priceBuilder: _displayProductPrice,
                              onOpen: _openProductDetails,
                              onAdd: _handleCardAdd,
                            ),
                            const SizedBox(height: 18),
                          ],
                          _SectionHeader(
                            title: showFeatured ? 'كل المنتجات' : 'منتجات القسم',
                            subtitle: '${gridProducts.length} عنصر جاهز للعرض',
                          ),
                          const SizedBox(height: 12),
                          GridView.builder(
                            itemCount: gridProducts.length,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: _gridCount(context),
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 14,
                              childAspectRatio: _gridAspectRatio(context),
                            ),
                            itemBuilder: (context, index) {
                              final product = gridProducts[index];

                              return ProductCard(
                                title: product.title,
                                price:
                                    _formatMoney(_displayProductPrice(product)),
                                icon: _iconForCategory(product.category),
                                stockQty: product.stockQty,
                                imageUrls: product.imageUrls,
                                skuCode: product.sku,
                                productCode: product.productCode,
                                mediaItems: product.mediaItems,
                                onTap: () => _openProductDetails(product),
                                onAdd: (customerPrice) =>
                                    _handleCardAdd(product, customerPrice),
                              );
                            },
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
    );
  }
}

class _CategoryHeaderBanner extends StatelessWidget {
  final String title;
  final String? coverUrl;
  final IconData icon;
  final String subtitle;
  final int productCount;
  final int availableCount;
  final int discountedCount;

  const _CategoryHeaderBanner({
    required this.title,
    required this.coverUrl,
    required this.icon,
    required this.subtitle,
    required this.productCount,
    required this.availableCount,
    required this.discountedCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 244,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppTheme.border),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (coverUrl != null && coverUrl!.trim().isNotEmpty)
              Image.network(
                coverUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _placeholder(),
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return _placeholder(showLoader: true);
                },
              )
            else
              _placeholder(),
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Color(0xEA06121D),
                    Color(0xA1142330),
                    Color(0x22000000),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 18,
              left: 18,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.14),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withOpacity(0.18)),
                ),
                child: Icon(
                  icon,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
            Positioned(
              right: 18,
              left: 18,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white.withOpacity(0.14)),
                    ),
                    child: const Text(
                      'قسم نشط',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _HeroStatPill(
                        label: 'كل المنتجات',
                        value: '$productCount',
                      ),
                      _HeroStatPill(
                        label: 'المتوفر',
                        value: '$availableCount',
                      ),
                      _HeroStatPill(
                        label: 'العروض',
                        value: '$discountedCount',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder({bool showLoader = false}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0xFF0F766E),
            Color(0xFF14532D),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: showLoader
          ? const CircularProgressIndicator(color: Colors.white)
          : Icon(
              icon,
              size: 54,
              color: Colors.white.withOpacity(0.92),
            ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final bool highlighted;

  const _StatsCard({
    required this.title,
    required this.value,
    required this.icon,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: highlighted ? AppTheme.primary.withOpacity(0.08) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: highlighted
              ? AppTheme.primary.withOpacity(0.16)
              : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            color: AppTheme.primary,
            size: 20,
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 19,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 12.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStatPill extends StatelessWidget {
  final String label;
  final String value;

  const _HeroStatPill({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.14)),
      ),
      child: Text(
        '$value $label',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.8,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _LocalCartInfoCard extends StatelessWidget {
  final int itemsCount;
  final double total;

  const _LocalCartInfoCard({
    required this.itemsCount,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppTheme.primary.withOpacity(0.18),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.shopping_bag_outlined,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'تمت إضافة $itemsCount منتج مؤقتًا من هذا القسم - الإجمالي ${_formatMoney(total)}',
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchAndFiltersCard extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String selectedFilterLabel;
  final String selectedSortLabel;
  final ValueChanged<String> onChanged;
  final VoidCallback onClearFilters;
  final VoidCallback onOpenFilters;
  final VoidCallback onOpenSort;
  final bool hasSearch;
  final bool hasActiveFilter;

  const _SearchAndFiltersCard({
    required this.controller,
    required this.focusNode,
    required this.selectedFilterLabel,
    required this.selectedSortLabel,
    required this.onChanged,
    required this.onClearFilters,
    required this.onOpenFilters,
    required this.onOpenSort,
    required this.hasSearch,
    required this.hasActiveFilter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            focusNode: focusNode,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'ابحث داخل هذا القسم بالاسم أو الكود أو الوصف...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: controller.text.trim().isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        controller.clear();
                        onChanged('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: const Color(0xFFF6F8FC),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ToolbarActionChip(
                  icon: Icons.tune_rounded,
                  label: selectedFilterLabel,
                  highlighted: hasActiveFilter,
                  onTap: onOpenFilters,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ToolbarActionChip(
                  icon: Icons.swap_vert_rounded,
                  label: selectedSortLabel,
                  onTap: onOpenSort,
                ),
              ),
            ],
          ),
          if (hasSearch || hasActiveFilter) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onClearFilters,
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('إعادة ضبط'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ToolbarActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  const _ToolbarActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: highlighted
              ? AppTheme.primary.withOpacity(0.08)
              : const Color(0xFFF6F8FC),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: highlighted
                ? AppTheme.primary.withOpacity(0.18)
                : AppTheme.border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: highlighted ? AppTheme.primary : AppTheme.textPrimary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: highlighted ? AppTheme.primaryDark : AppTheme.textPrimary,
                  fontSize: 12.8,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultsInfoBar extends StatelessWidget {
  final int shownCount;
  final int totalCount;
  final String filterLabel;
  final String sortLabel;
  final bool hasSearch;

  const _ResultsInfoBar({
    required this.shownCount,
    required this.totalCount,
    required this.filterLabel,
    required this.sortLabel,
    required this.hasSearch,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              shownCount == totalCount
                  ? 'يتم عرض $shownCount منتج حالياً'
                  : 'يتم عرض $shownCount من أصل $totalCount منتج',
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MiniInfoPill(label: filterLabel),
                _MiniInfoPill(label: sortLabel),
                if (hasSearch) const _MiniInfoPill(label: 'بحث نشط'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniInfoPill extends StatelessWidget {
  final String label;

  const _MiniInfoPill({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F8FC),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 11.6,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionHeader({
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
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(
            color: AppTheme.textSecondary,
            fontSize: 12.8,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _FeaturedProductsSection extends StatelessWidget {
  final List<_SupabaseProduct> products;
  final IconData Function(String category) iconBuilder;
  final double Function(_SupabaseProduct product) priceBuilder;
  final ValueChanged<_SupabaseProduct> onOpen;
  final void Function(_SupabaseProduct product, double customerPrice) onAdd;

  const _FeaturedProductsSection({
    required this.products,
    required this.iconBuilder,
    required this.priceBuilder,
    required this.onOpen,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 206,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: products.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final product = products[index];
          return _FeaturedProductTile(
            product: product,
            icon: iconBuilder(product.category),
            priceText: '${_formatMoney(priceBuilder(product))} د.ع',
            onOpen: () => onOpen(product),
            onAdd: () => onAdd(product, priceBuilder(product)),
          );
        },
      ),
    );
  }
}

class _FeaturedProductTile extends StatelessWidget {
  final _SupabaseProduct product;
  final IconData icon;
  final String priceText;
  final VoidCallback onOpen;
  final VoidCallback onAdd;

  const _FeaturedProductTile({
    required this.product,
    required this.icon,
    required this.priceText,
    required this.onOpen,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(28),
      child: Container(
        width: 270,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          color: Colors.white,
          border: Border.all(color: AppTheme.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x12000000),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (product.imageUrls.isNotEmpty)
                Image.network(
                  product.imageUrls.first,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _featuredPlaceholder(),
                )
              else
                _featuredPlaceholder(),
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Color(0xE8000000),
                      Color(0x8A000000),
                      Color(0x1A000000),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 14,
                left: 14,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
              ),
              if (product.hasDiscount)
                Positioned(
                  top: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF97316),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'عرض',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 16,
                left: 16,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      priceText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.14),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              product.stockQty > 0
                                  ? 'متوفر ${product.stockQty}'
                                  : 'غير متوفر',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        InkWell(
                          onTap: onAdd,
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.add_shopping_cart_rounded,
                              color: AppTheme.primary,
                            ),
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

  Widget _featuredPlaceholder() {
    return Container(
      color: const Color(0xFF103B48),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: 46,
        color: Colors.white.withOpacity(0.92),
      ),
    );
  }
}

class _StickyLocalCartBar extends StatelessWidget {
  final int itemsCount;
  final double total;

  const _StickyLocalCartBar({
    required this.itemsCount,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      top: false,
      child: Container(
        margin: EdgeInsets.fromLTRB(14, 0, 14, bottomInset > 0 ? 8 : 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x24000000),
              blurRadius: 24,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shopping_bag_outlined,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'تمت إضافة عناصر من هذا القسم',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$itemsCount قطعة • ${_formatMoney(total)} د.ع',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.82),
                      fontSize: 12.3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                'ممتاز',
                style: TextStyle(
                  color: AppTheme.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingGridState extends StatelessWidget {
  const _LoadingGridState();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 260,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
      ),
      child: const CircularProgressIndicator(),
    );
  }
}

class _ErrorStateCard extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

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
            size: 42,
            color: Colors.redAccent,
          ),
          const SizedBox(height: 12),
          const Text(
            'فشل تحميل منتجات القسم',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCategoryState extends StatelessWidget {
  final String title;
  final String reason;

  const _EmptyCategoryState({
    required this.title,
    required this.reason,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            size: 44,
            color: AppTheme.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            'لا توجد منتجات في قسم $title',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            reason,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
              height: 1.5,
            ),
          ),
        ],
      ),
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
  final bool isAvailable;
  final bool isFeatured;
  final bool isNew;
  final bool hasDiscount;
  final List<ProductVariantOption> colors;
  final List<ProductVariantOption> sizes;
  final String? productCode;
  final double? purchasePrice;
  final List<Map<String, dynamic>> mediaItems;
  final String? material;
  final String? source;
  final String? addedDate;
  final DateTime sortDate;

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
    required this.isAvailable,
    required this.isFeatured,
    required this.isNew,
    required this.hasDiscount,
    required this.colors,
    required this.sizes,
    required this.productCode,
    required this.purchasePrice,
    required this.mediaItems,
    required this.material,
    required this.source,
    required this.addedDate,
    required this.sortDate,
  });

  factory _SupabaseProduct.fromMap(Map<String, dynamic> map) {
    final mediaItems = _asResolvedMediaItems(map);

    return _SupabaseProduct(
      id: _asString(map['id']),
      title: _asString(map['title'], fallback: 'منتج بدون اسم'),
      sku: _asResolvedSku(map),
      category: _asString(map['category'], fallback: 'عام'),
      brand: _asNullableString(map['brand']),
      description: _asString(map['description']),
      imageUrls: _asResolvedImageUrls(map, mediaItems),
      salePrice: _asDouble(map['sale_price']),
      wholesalePrice: _asResolvedPurchasePrice(map),
      minPrice: _asNullableDouble(map['min_price']),
      oldPrice: _asNullableDouble(map['old_price']),
      stockQty: _asInt(map['stock_qty']),
      isAvailable: _asBool(map['is_available'], fallback: true),
      isFeatured: _asBool(map['is_featured']),
      isNew: _asBool(map['is_new']),
      hasDiscount: _asBool(map['has_discount']),
      colors: _variantOptionsFromJson(map['colors'], isColor: true),
      sizes: _variantOptionsFromJson(map['sizes'], isColor: false),
      productCode: _asResolvedProductCode(map),
      purchasePrice: _asNullableDouble(
        map['purchase_price'] ?? map['wholesale_price'],
      ),
      mediaItems: mediaItems,
      material: _asNullableString(map['material']),
      source: _asNullableString(map['source']),
      addedDate: _asNullableString(map['added_date']),
      sortDate: _parseDateTime(
            map['added_date'] ?? map['created_at'] ?? map['updated_at'],
          ) ??
          DateTime.now(),
    );
  }
}

List<Map<String, dynamic>> _asResolvedMediaItems(Map<String, dynamic> map) {
  final candidates = [
    map['media_items'],
    map['media'],
    map['gallery'],
    map['mediaItems'],
  ];

  for (final candidate in candidates) {
    final list = _asMapList(candidate);
    if (list.isNotEmpty) return list;
  }

  final images = _asStringList(
    map['image_urls'] ?? map['images'] ?? map['image_list'] ?? map['imageUrls'],
  );

  return images
      .map(
        (url) => <String, dynamic>{
          'id': url,
          'media_url': url,
          'is_video': _guessIsVideo(url),
          'product_code': _asResolvedProductCode(map),
          'media_code': _asResolvedProductCode(map) ?? _asResolvedSku(map),
          'stock_qty': _asInt(map['stock_qty']),
        },
      )
      .toList();
}

List<String> _asResolvedImageUrls(
  Map<String, dynamic> map,
  List<Map<String, dynamic>> resolvedMediaItems,
) {
  final directImages = _asStringList(
    map['image_urls'] ?? map['images'] ?? map['image_list'] ?? map['imageUrls'],
  );

  if (directImages.isNotEmpty) {
    return directImages;
  }

  final singleImage =
      _asNullableString(map['image_url'] ?? map['imageUrl']);
  if (singleImage != null) {
    return [singleImage];
  }

  return resolvedMediaItems
      .where((item) => !_readBool(item['is_video'], fallback: false))
      .map((item) => _asString(item['media_url']))
      .where((url) => url.trim().isNotEmpty)
      .toList();
}

String _asResolvedSku(Map<String, dynamic> map) {
  return _asString(
    map['sku'],
    fallback: _asString(
      map['product_code'],
      fallback: _asString(
        map['code'],
        fallback: 'SKU-${DateTime.now().millisecondsSinceEpoch}',
      ),
    ),
  );
}

String? _asResolvedProductCode(Map<String, dynamic> map) {
  return _asNullableString(
    map['product_code'] ?? map['code'] ?? map['sku'] ?? map['productCode'],
  );
}

double? _asResolvedPurchasePrice(Map<String, dynamic> map) {
  return _asNullableDouble(
    map['purchase_price'] ??
        map['wholesale_price'] ??
        map['purchasePrice'] ??
        map['cost_price'],
  );
}

List<ProductVariantOption> _variantOptionsFromJson(
  dynamic value, {
  required bool isColor,
}) {
  final rawList = _asDynamicList(value);
  if (rawList.isEmpty) return const [];

  return rawList.asMap().entries.map((entry) {
    final index = entry.key;
    final item = entry.value;

    if (item is Map) {
      final map = Map<String, dynamic>.from(item as Map);

      final label = _asString(
        map['label'],
        fallback: _asString(
          map['name'],
          fallback: _asString(
            map['value'],
            fallback: isColor ? 'لون ${index + 1}' : 'قياس ${index + 1}',
          ),
        ),
      );

      return ProductVariantOption(
        id: _asString(map['id'], fallback: '$label-$index'),
        label: label,
        value: _asString(map['value'], fallback: label),
        color: isColor
            ? _parseHexColor(map['color'] ?? map['color_hex'] ?? map['hex'])
            : null,
        isAvailable: _readBool(map['is_available'], fallback: true),
        stockQty: _asInt(map['stock_qty']),
        code: _asNullableString(map['code']),
      );
    }

    final label = _asString(
      item,
      fallback: isColor ? 'لون ${index + 1}' : 'قياس ${index + 1}',
    );

    return ProductVariantOption(
      id: '$label-$index',
      label: label,
      value: label,
      color: null,
      isAvailable: true,
      stockQty: 0,
      code: null,
    );
  }).toList();
}

Color? _parseHexColor(dynamic value) {
  final text = _asNullableString(value);
  if (text == null) return null;

  final cleaned = text.replaceAll('#', '').trim();
  if (cleaned.length != 6 && cleaned.length != 8) return null;

  final normalized = cleaned.length == 6 ? 'FF$cleaned' : cleaned;
  final parsed = int.tryParse(normalized, radix: 16);
  if (parsed == null) return null;

  return Color(parsed);
}

List<Map<String, dynamic>> _asMapList(dynamic value) {
  final list = _asDynamicList(value);
  return list
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

List<dynamic> _asDynamicList(dynamic value) {
  if (value is List) return value;
  return const [];
}

List<String> _asStringList(dynamic value) {
  if (value is! List) return const [];
  return value
      .map((e) => e?.toString().trim() ?? '')
      .where((e) => e.isNotEmpty)
      .toList();
}

String _normalize(String value) {
  return value.trim().toLowerCase();
}

String _asString(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  final text = value.toString().trim();
  return text.isEmpty ? fallback : text;
}

String? _asNullableString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  return text;
}

int _asInt(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is double) return value.toInt();
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().replaceAll(',', '').trim()) ?? fallback;
}

double _asDouble(dynamic value, {double fallback = 0}) {
  if (value == null) return fallback;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', '').trim()) ??
      fallback;
}

double? _asNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', '').trim());
}

bool _asBool(dynamic value, {bool fallback = false}) {
  if (value == null) return fallback;
  if (value is bool) return value;
  if (value is num) return value != 0;

  final text = value.toString().trim().toLowerCase();
  if (text == 'true' || text == '1' || text == 'yes') return true;
  if (text == 'false' || text == '0' || text == 'no') return false;

  return fallback;
}

bool _readBool(dynamic value, {bool fallback = false}) {
  return _asBool(value, fallback: fallback);
}

DateTime? _parseDateTime(dynamic value) {
  final text = _asNullableString(value);
  if (text == null) return null;
  return DateTime.tryParse(text);
}

bool _guessIsVideo(String url) {
  final clean = url.toLowerCase();
  return clean.endsWith('.mp4') ||
      clean.endsWith('.mov') ||
      clean.endsWith('.avi') ||
      clean.endsWith('.mkv') ||
      clean.endsWith('.webm') ||
      clean.endsWith('.m4v') ||
      clean.endsWith('.3gp');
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

  return '${buffer.toString().split('').reversed.join()} د.ع';
}
