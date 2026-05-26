import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_client.dart';
import '../core/theme/app_theme.dart';
import 'fav_page.dart';
import 'products/models/product_details_model.dart';
import 'products/pages/product_details_page.dart';

typedef KhasaAddToCartCallback = void Function(
  ProductDetailsModel product,
  int quantity,
  String? selectedColorId,
  String? selectedSizeId,
);

const String _kProductsTable = 'products';
const String _kProductsSearchView = 'products_search_view';
const String _kProfilesTable = 'profiles';
const String _kAppFontFamily = 'Tajawal';
const int _kPrivateProductsPageSize = 1000;

class KhasaPage extends StatefulWidget {
  final KhasaAddToCartCallback? onAddToCart;

  const KhasaPage({
    super.key,
    this.onAddToCart,
  });

  @override
  State<KhasaPage> createState() => _KhasaPageState();
}

class Khasa extends KhasaPage {
  const Khasa({
    super.key,
    super.onAddToCart,
  });
}

class PrivateProductsPage extends KhasaPage {
  const PrivateProductsPage({
    super.key,
    super.onAddToCart,
  });
}

enum _PrivateProductsFilter {
  all,
  available,
  unavailable,
}

class _KhasaPageState extends State<KhasaPage> {
  final TextEditingController _searchController = TextEditingController();

  List<_PrivateProductViewModel> _items = <_PrivateProductViewModel>[];
  Set<String> _currentUserLookupKeys = <String>{};

  bool _isLoading = true;
  String? _error;
  _PrivateProductsFilter _selectedFilter = _PrivateProductsFilter.all;

  User? get _currentUser => supabase.auth.currentUser;

  @override
  void initState() {
    super.initState();
    _loadPrivateProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPrivateProducts() async {
    final currentUser = _currentUser;

    if (currentUser == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = <_PrivateProductViewModel>[];
        _error = 'يرجى تسجيل الدخول حتى تظهر المنتجات الخاصة بك.';
      });
      return;
    }

    try {
      if (mounted) {
        setState(() {
          _isLoading = true;
          _error = null;
        });
      }

      final userKeys = await _buildCurrentUserLookupKeys(currentUser);
      final rawRows = await _fetchProductsRows();

      final filteredRows = rawRows.where((row) {
        return _rowVisibleForCurrentUser(row, userKeys);
      }).toList(growable: true);

      filteredRows.sort((a, b) {
        final ad = _dateSortValue(a);
        final bd = _dateSortValue(b);
        return bd.compareTo(ad);
      });

      final items = filteredRows
          .map((row) => _PrivateProductViewModel.fromMap(row))
          .where((item) => item.details.id.trim().isNotEmpty)
          .toList(growable: false);

      if (!mounted) return;
      setState(() {
        _currentUserLookupKeys = userKeys;
        _items = items;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل المنتجات الخاصة: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<Set<String>> _buildCurrentUserLookupKeys(User currentUser) async {
    final keys = <String>{};

    void add(dynamic value) {
      _addUserLookupKeys(keys, value);
    }

    add(currentUser.id);
    add(currentUser.email);
    add(currentUser.phone);

    final metadata = currentUser.userMetadata ?? <String, dynamic>{};
    add(metadata['id']);
    add(metadata['user_id']);
    add(metadata['account_user_id']);
    add(metadata['profile_id']);
    add(metadata['username']);
    add(metadata['user_name']);
    add(metadata['full_name']);
    add(metadata['fullName']);
    add(metadata['name']);
    add(metadata['phone']);
    add(metadata['phone_number']);
    add(metadata['email']);

    try {
      final row = await supabase
          .from(_kProfilesTable)
          .select()
          .eq('id', currentUser.id)
          .maybeSingle();

      if (row is Map) {
        final profile = Map<String, dynamic>.from(row as Map);
        add(profile['id']);
        add(profile['user_id']);
        add(profile['account_user_id']);
        add(profile['username']);
        add(profile['user_name']);
        add(profile['full_name']);
        add(profile['name']);
        add(profile['phone']);
        add(profile['email']);
      }
    } catch (_) {}

    keys.removeWhere((value) => value.trim().isEmpty);
    return keys;
  }

  Future<List<Map<String, dynamic>>> _fetchProductsRows() async {
    return _fetchProductsRowsFromTable(_kProductsTable);
  }

  Future<List<Map<String, dynamic>>> _fetchProductsRowsFromTable(
    String table,
  ) async {
    final rows = <Map<String, dynamic>>[];
    int from = 0;

    while (true) {
      final response = await supabase
          .from(table)
          .select()
          .range(from, from + _kPrivateProductsPageSize - 1);

      if (response is! List || response.isEmpty) break;

      rows.addAll(
        response
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false),
      );

      if (response.length < _kPrivateProductsPageSize) break;
      from += _kPrivateProductsPageSize;
    }

    return rows;
  }

  List<_PrivateProductViewModel> get _filteredItems {
    final query = _normalizeSearchText(_searchController.text);

    return _items.where((item) {
      final matchesFilter = switch (_selectedFilter) {
        _PrivateProductsFilter.all => true,
        _PrivateProductsFilter.available => item.isAvailable,
        _PrivateProductsFilter.unavailable => !item.isAvailable,
      };

      if (!matchesFilter) return false;
      if (query.isEmpty) return true;

      final haystack = _normalizeSearchText(item.searchText);
      final parts = query
          .split(RegExp(r'\s+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);

      if (parts.isEmpty) return true;
      return parts.every(haystack.contains);
    }).toList(growable: false);
  }

  int get _availableCount => _items.where((e) => e.isAvailable).length;

  int get _unavailableCount => _items.where((e) => !e.isAvailable).length;

  void _openDetails(_PrivateProductViewModel item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
          product: item.details,
          onAddToCart: _handleAddToCart,
        ),
      ),
    );
  }

  void _handleAddToCart(
    ProductDetailsModel product,
    int quantity,
    String? selectedColorId,
    String? selectedSizeId,
  ) {
    final callback = widget.onAddToCart;
    if (callback != null) {
      callback(product, quantity, selectedColorId, selectedSizeId);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        content: Text('تم اختيار المنتج.'),
      ),
    );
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
              'المنتجات الخاصة',
              style: TextStyle(
                fontFamily: _kAppFontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: _loadPrivateProducts,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              children: [
                _PrivateSummaryCard(
                  totalCount: _items.length,
                  availableCount: _availableCount,
                  unavailableCount: _unavailableCount,
                ),
                const SizedBox(height: 14),
                _PrivateSearchBox(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _PrivateFilterChip(
                        title: 'الكل',
                        count: _items.length,
                        isSelected:
                            _selectedFilter == _PrivateProductsFilter.all,
                        onTap: () {
                          setState(() {
                            _selectedFilter = _PrivateProductsFilter.all;
                          });
                        },
                      ),
                      _PrivateFilterChip(
                        title: 'المتوفرة',
                        count: _availableCount,
                        isSelected:
                            _selectedFilter == _PrivateProductsFilter.available,
                        onTap: () {
                          setState(() {
                            _selectedFilter =
                                _PrivateProductsFilter.available;
                          });
                        },
                      ),
                      _PrivateFilterChip(
                        title: 'غير المتوفرة',
                        count: _unavailableCount,
                        isSelected: _selectedFilter ==
                            _PrivateProductsFilter.unavailable,
                        onTap: () {
                          setState(() {
                            _selectedFilter =
                                _PrivateProductsFilter.unavailable;
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_isLoading)
                  const _PrivateLoadingGrid()
                else if (_error != null)
                  _PrivateStateCard(
                    icon: Icons.error_outline_rounded,
                    title: 'تعذر تحميل المنتجات',
                    subtitle: _error!,
                    buttonText: 'إعادة المحاولة',
                    onPressed: _loadPrivateProducts,
                  )
                else if (_filteredItems.isEmpty)
                  _PrivateStateCard(
                    icon: Icons.lock_outline_rounded,
                    title: _items.isEmpty
                        ? 'لا توجد منتجات خاصة حالياً'
                        : 'لا توجد نتائج مطابقة',
                    subtitle: _items.isEmpty
                        ? 'أي منتج خاص يتم تخصيصه لحسابك من الإدارة سيظهر هنا فقط.'
                        : 'غيّر البحث أو الفلتر لعرض النتائج المطلوبة.',
                    buttonText: _items.isEmpty ? 'تحديث' : 'مسح البحث',
                    onPressed: () async {
                      if (_items.isEmpty) {
                        await _loadPrivateProducts();
                        return;
                      }

                      _searchController.clear();
                      setState(() {
                        _selectedFilter = _PrivateProductsFilter.all;
                      });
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
                      return _PrivateProductCard(
                        item: item,
                        onTap: () => _openDetails(item),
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

  bool _rowVisibleForCurrentUser(
    Map<String, dynamic> row,
    Set<String> currentUserKeys,
  ) {
    if (currentUserKeys.isEmpty) return false;
    if (_rowIsHidden(row)) return false;
    if (!_rowHasPrivateMarker(row)) return false;

    // المنتج الخاص يظهر فقط للمستخدم المحدد داخل حقول التخصيص الصريحة.
    // لا نعتمد على الاسم أو الهاتف أو أي حقل عام داخل المنتج حتى لا يظهر لشخص آخر بالخطأ.
    return _strictAssignmentMatches(row, currentUserKeys);
  }

  bool _rowIsHidden(Map<String, dynamic> row) {
    if (_asBool(row['is_hidden'])) return true;
    if (_asBool(row['hidden'])) return true;

    final status = _normalizeSearchText(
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

  bool _rowHasPrivateMarker(Map<String, dynamic> row) {
    final boolFields = <String>[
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

    final textFields = <String>[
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
      final value = _normalizeSearchText(row[key]?.toString() ?? '');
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

  bool _strictAssignmentMatches(
    Map<String, dynamic> row,
    Set<String> currentUserKeys,
  ) {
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
      if (_valueMatchesCurrentUser(row[key], currentUserKeys)) return true;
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
      if (_valueMatchesCurrentUser(row[key], currentUserKeys)) return true;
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
      if (_valueMatchesCurrentUser(row[key], currentUserKeys)) return true;
    }

    return false;
  }

  bool _weakAssignmentMatches(
    Map<String, dynamic> row,
    Set<String> currentUserKeys,
  ) {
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
      if (_valueMatchesCurrentUser(row[key], currentUserKeys)) return true;
    }

    return false;
  }
}

class _PrivateProductViewModel {
  final Map<String, dynamic> raw;
  final ProductDetailsModel details;
  final Map<String, dynamic>? primaryMediaItem;
  final String imageUrl;
  final String searchText;
  final int availableQty;

  const _PrivateProductViewModel({
    required this.raw,
    required this.details,
    required this.primaryMediaItem,
    required this.imageUrl,
    required this.searchText,
    required this.availableQty,
  });

  bool get isAvailable => details.isAvailable && availableQty > 0;

  factory _PrivateProductViewModel.fromMap(Map<String, dynamic> map) {
    final mediaItems = _resolvedMediaItems(map);
    final imageUrls = _resolvedImageUrls(map);
    final primaryMedia = mediaItems.isNotEmpty ? mediaItems.first : null;

    final productCode = _firstNonEmptyString(<dynamic>[
      _mediaCode(primaryMedia),
      map['product_code'],
      map['code'],
      map['sku'],
      map['barcode'],
    ]);

    final title = _firstNonEmptyString(<dynamic>[
          map['title'],
          map['name'],
          map['product_name'],
        ]) ??
        'منتج خاص';

    final category = _firstNonEmptyString(<dynamic>[
          map['category'],
          map['category_name'],
        ]) ??
        'خاص';

    final description = _firstNonEmptyString(<dynamic>[
          map['description'],
          map['details'],
          map['note'],
        ]) ??
        '';

    final rawStockQty = _asInt(
      _firstNonEmptyString(<dynamic>[
        map['stock_qty'],
        map['stock'],
        map['quantity'],
        map['qty'],
      ]),
    );

    final rawReservedQty = _asInt(
      _firstNonEmptyString(<dynamic>[
        map['reserved_qty'],
        map['reserved'],
      ]),
    );

    final directAvailableQty = _asNullableInt(
      _firstNonEmptyString(<dynamic>[
        map['available_qty'],
        map['available'],
        map['available_quantity'],
      ]),
    );

    final mediaAvailableQuantities = mediaItems
        .map(_mediaAvailableQty)
        .whereType<int>()
        .toList(growable: false);

    final int stockQty;
    final int reservedQty;
    final int availableQty;

    if (mediaAvailableQuantities.isNotEmpty) {
      availableQty = mediaAvailableQuantities.fold<int>(
        0,
        (sum, value) => sum + math.max(0, value),
      );
      stockQty = availableQty;
      reservedQty = 0;
    } else if (directAvailableQty != null) {
      availableQty = math.max(0, directAvailableQty);
      stockQty = availableQty;
      reservedQty = 0;
    } else {
      stockQty = rawStockQty;
      reservedQty = rawReservedQty;
      availableQty = math.max(0, stockQty - reservedQty);
    }

    final isAvailable = _asBool(
          map['is_available'] ??
              map['available_status'] ??
              map['is_active'] ??
              true,
        ) &&
        availableQty > 0;

    final details = ProductDetailsModel(
      id: _firstNonEmptyString(<dynamic>[
            map['id'],
            map['product_id'],
          ]) ??
          '',
      title: title,
      sku: _firstNonEmptyString(<dynamic>[
            map['sku'],
            productCode,
            map['code'],
          ]) ??
          '',
      category: category,
      brand: _asNullableString(map['brand']),
      description: description,
      imageUrls: imageUrls,
      mediaItems: mediaItems,
      salePrice: _asDouble(
        _firstNonEmptyString(<dynamic>[
          map['sale_price'],
          map['price'],
          map['selling_price'],
          map['final_price'],
        ]),
      ),
      wholesalePrice: _asNullableDouble(
        _firstNonEmptyString(<dynamic>[
          map['wholesale_price'],
          map['wholesale'],
          map['purchase_price'],
          map['cost_price'],
        ]),
      ),
      purchasePrice: _asNullableDouble(
        _firstNonEmptyString(<dynamic>[
          map['purchase_price'],
          map['buy_price'],
          map['cost_price'],
        ]),
      ),
      minPrice: _asNullableDouble(map['min_price']),
      oldPrice: _asNullableDouble(map['old_price']),
      stockQty: stockQty,
      reservedQty: reservedQty,
      isAvailable: isAvailable,
      isFeatured: _asBool(map['is_featured']),
      isNew: _asBool(map['is_new']),
      hasDiscount: _asBool(map['has_discount']),
      colors: _variantOptionsFromJson(map['colors'], isColor: true),
      sizes: _variantOptionsFromJson(map['sizes'], isColor: false),
      productCode: productCode,
      material: _asNullableString(map['material']),
      source: _asNullableString(map['source']),
      addedDate: _firstNonEmptyString(<dynamic>[
        map['added_date'],
        map['created_at'],
      ]),
    );

    final searchText = <String>[
      title,
      category,
      description,
      productCode ?? '',
      details.sku,
      details.brand ?? '',
      details.material ?? '',
      details.source ?? '',
    ].join(' ');

    return _PrivateProductViewModel(
      raw: map,
      details: details,
      primaryMediaItem: primaryMedia,
      imageUrl: imageUrls.isNotEmpty ? imageUrls.first : '',
      searchText: searchText,
      availableQty: availableQty,
    );
  }
}

class _PrivateSummaryCard extends StatelessWidget {
  final int totalCount;
  final int availableCount;
  final int unavailableCount;

  const _PrivateSummaryCard({
    required this.totalCount,
    required this.availableCount,
    required this.unavailableCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.lock_person_rounded,
              color: AppTheme.primary,
              size: 25,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'منتجات مخصصة لحسابك',
                  style: TextStyle(
                    fontFamily: _kAppFontFamily,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 15.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'العدد الكلي $totalCount · المتوفر $availableCount · غير المتوفر $unavailableCount',
                  style: const TextStyle(
                    fontFamily: _kAppFontFamily,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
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

class _PrivateSearchBox extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _PrivateSearchBox({
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: const TextStyle(
        fontFamily: _kAppFontFamily,
        color: AppTheme.textPrimary,
        fontWeight: FontWeight.w700,
        fontSize: 14,
      ),
      decoration: InputDecoration(
        hintText: 'ابحث بالاسم أو الكود',
        hintStyle: const TextStyle(
          fontFamily: _kAppFontFamily,
          color: AppTheme.textSecondary,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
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
        filled: true,
        fillColor: AppTheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppTheme.primary, width: 1.2),
        ),
      ),
    );
  }
}

class _PrivateFilterChip extends StatelessWidget {
  final String title;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  const _PrivateFilterChip({
    required this.title,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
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
                    fontFamily: _kAppFontFamily,
                    fontSize: 13.2,
                    fontWeight: FontWeight.w800,
                    color: isSelected ? Colors.white : AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.white.withOpacity(0.18)
                        : AppTheme.surfaceSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontFamily: _kAppFontFamily,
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

class _PrivateProductCard extends StatelessWidget {
  final _PrivateProductViewModel item;
  final VoidCallback onTap;

  const _PrivateProductCard({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final details = item.details;
    final code = _firstNonEmptyString(<dynamic>[
      details.productCode,
      details.sku,
    ]);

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
                                gaplessPlayback: true,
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
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.42),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'خاص لك',
                          style: TextStyle(
                            fontFamily: _kAppFontFamily,
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 9,
                      left: 9,
                      child: FavoriteHeartButton(
                        product: details,
                        mediaItem: item.primaryMediaItem,
                        size: 18,
                        padding: const EdgeInsets.all(8),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: item.isAvailable
                              ? const Color(0xFF0F766E).withOpacity(0.92)
                              : Colors.red.withOpacity(0.90),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          item.isAvailable
                              ? 'المتاح ${item.availableQty}'
                              : 'غير متوفر',
                          style: const TextStyle(
                            fontFamily: _kAppFontFamily,
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (code != null && code.trim().isNotEmpty) ...[
                      Text(
                        code,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: _kAppFontFamily,
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w800,
                          fontSize: 11.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      details.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _kAppFontFamily,
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 13.6,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '${_formatPrice(details.salePrice)} د.ع',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: _kAppFontFamily,
                          color: AppTheme.primary,
                          fontWeight: FontWeight.w900,
                          fontSize: 13.2,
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

class _PrivateLoadingGrid extends StatelessWidget {
  const _PrivateLoadingGrid();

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
                  decoration: const BoxDecoration(
                    color: AppTheme.surfaceSoft,
                    borderRadius: BorderRadius.vertical(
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

class _PrivateStateCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonText;
  final FutureOr<void> Function() onPressed;

  const _PrivateStateCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        children: [
          Icon(
            icon,
            color: AppTheme.textSecondary,
            size: 42,
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 15.5,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _kAppFontFamily,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
              height: 1.45,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => onPressed(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 11,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              buttonText,
              style: const TextStyle(
                fontFamily: _kAppFontFamily,
                fontWeight: FontWeight.w900,
                fontSize: 13.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

List<Map<String, dynamic>> _resolvedMediaItems(Map<String, dynamic> map) {
  final raw = _decodeMaybeJson(map['media_items']);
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

  final rawImageUrls = _decodeMaybeJson(map['image_urls']);
  if (rawImageUrls is List) {
    for (final item in rawImageUrls) {
      final text = item?.toString().trim() ?? '';
      if (text.isNotEmpty) urls.add(text);
    }
  }

  final directImages = <dynamic>[
    map['image_url'],
    map['image'],
    map['cover_url'],
    map['thumbnail_url'],
    map['preview_url'],
    map['poster_url'],
    map['media_url'],
    map['url'],
  ];

  for (final item in directImages) {
    final text = item?.toString().trim() ?? '';
    if (text.isNotEmpty) urls.add(text);
  }

  for (final media in _resolvedMediaItems(map)) {
    final url = _mediaDisplayUrl(media) ?? '';
    if (url.trim().isNotEmpty) {
      urls.add(url.trim());
    }
  }

  return _uniqueNonEmptyStrings(urls);
}

String? _mediaDisplayUrl(Map<String, dynamic>? media) {
  if (media == null) return null;

  return _firstNonEmptyString(<dynamic>[
    media['thumbnail_url'],
    media['preview_url'],
    media['image_url'],
    media['poster_url'],
    media['media_url'],
    media['url'],
    media['cover_url'],
  ]);
}

String? _mediaCode(Map<String, dynamic>? media) {
  if (media == null) return null;

  return _firstNonEmptyString(<dynamic>[
    media['media_code'],
    media['product_code'],
    media['code'],
    media['sku'],
    media['barcode'],
  ]);
}

int? _mediaAvailableQty(Map<String, dynamic> media) {
  final direct = _asNullableInt(
    _firstNonEmptyString(<dynamic>[
      media['available_qty'],
      media['available'],
      media['available_quantity'],
    ]),
  );

  if (direct != null) return math.max(0, direct);

  final stock = _asNullableInt(
    _firstNonEmptyString(<dynamic>[
      media['stock_qty'],
      media['stock'],
      media['quantity'],
      media['qty'],
    ]),
  );

  if (stock == null) return null;

  final reserved = _asInt(
    _firstNonEmptyString(<dynamic>[
      media['reserved_qty'],
      media['reserved'],
    ]),
  );

  return math.max(0, stock - reserved);
}

List<ProductVariantOption> _variantOptionsFromJson(
  dynamic raw, {
  required bool isColor,
}) {
  final decoded = _decodeMaybeJson(raw);
  if (decoded is! List) return const <ProductVariantOption>[];

  return decoded.whereType<Map>().map((entry) {
    final map = Map<String, dynamic>.from(entry);
    final label = _firstNonEmptyString(<dynamic>[
          map['label'],
          map['name'],
          map['value'],
        ]) ??
        'خيار';

    return ProductVariantOption(
      id: _firstNonEmptyString(<dynamic>[
            map['id'],
            map['value'],
            label,
          ]) ??
          label,
      label: label,
      value: _asNullableString(map['value']),
      color: isColor
          ? _parseHexColor(
              _firstNonEmptyString(<dynamic>[
                map['color_hex'],
                map['hex_color'],
                map['hex'],
              ]),
            )
          : null,
      isAvailable: _asBool(map['is_available'] ?? true),
      stockQty: _asInt(map['stock_qty']),
      reservedQty: _asInt(map['reserved_qty']),
      code: _asNullableString(map['code']),
    );
  }).toList(growable: false);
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

bool _valueMatchesCurrentUser(
  dynamic value,
  Set<String> currentUserKeys,
) {
  final decoded = _decodeMaybeJson(value);

  if (!identical(decoded, value)) {
    return _valueMatchesCurrentUser(decoded, currentUserKeys);
  }

  if (value == null) return false;

  if (value is List) {
    for (final item in value) {
      if (_valueMatchesCurrentUser(item, currentUserKeys)) return true;
    }
    return false;
  }

  if (value is Map) {
    for (final entry in value.entries) {
      final key = entry.key.toString().trim().toLowerCase();

      if (_looksLikeUserFieldKey(key) ||
          key.contains('assigned_user') ||
          key.contains('target_user') ||
          key.contains('private_user') ||
          key.contains('allowed_user') ||
          key.contains('visible_to_user') ||
          key.contains('selected_user') ||
          key == 'user' ||
          key == 'users') {
        if (_valueMatchesCurrentUser(entry.value, currentUserKeys)) {
          return true;
        }
      }
    }
    return false;
  }

  final text = value.toString().trim();
  if (text.isEmpty) return false;

  final splitParts = _splitCompositeText(text);
  if (splitParts.length > 1) {
    return splitParts.any(
      (part) => _valueMatchesCurrentUser(part, currentUserKeys),
    );
  }

  final candidates = <String>{};

  void addCandidate(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return;

    candidates.add(value.toLowerCase());
    candidates.add(_normalizeSearchText(value));

    for (final phone in _expandPhoneCandidates(value)) {
      candidates.add(phone);
    }
  }

  addCandidate(text);

  return candidates.any(currentUserKeys.contains);
}

bool _looksLikeUserFieldKey(String key) {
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

void _addUserLookupKeys(Set<String> keys, dynamic value) {
  if (value == null) return;

  final decoded = _decodeMaybeJson(value);
  if (!identical(decoded, value)) {
    _addUserLookupKeys(keys, decoded);
    return;
  }

  if (value is List) {
    for (final item in value) {
      _addUserLookupKeys(keys, item);
    }
    return;
  }

  if (value is Map) {
    for (final item in value.values) {
      _addUserLookupKeys(keys, item);
    }
    return;
  }

  final text = value.toString().trim();
  if (text.isEmpty) return;

  keys.add(text.toLowerCase());
  keys.add(_normalizeSearchText(text));

  for (final phone in _expandPhoneCandidates(text)) {
    keys.add(phone);
  }
}

List<String> _expandPhoneCandidates(String value) {
  final normalized = _normalizePhone(value);
  if (normalized.isEmpty) return const <String>[];

  final candidates = <String>{
    normalized,
    '0$normalized',
    '964$normalized',
    '+964$normalized',
    '00964$normalized',
  };

  return candidates.where((e) => e.trim().isNotEmpty).toList(growable: false);
}

String _normalizePhone(String value) {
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

List<String> _splitCompositeText(String value) {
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
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList(growable: false);
}

dynamic _decodeMaybeJson(dynamic value) {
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

String _normalizeSearchText(String value) {
  return _normalizeArabicDigits(value)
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

String? _firstNonEmptyString(List<dynamic> values) {
  for (final value in values) {
    final text = _asNullableString(value);
    if (text != null && text.trim().isNotEmpty) {
      return text.trim();
    }
  }
  return null;
}

String? _asNullableString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

bool _asBool(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;

  final text = _normalizeSearchText(value.toString());
  if (text.isEmpty) return false;

  return text == 'true' ||
      text == '1' ||
      text == 'yes' ||
      text == 'y' ||
      text == 'active' ||
      text == 'available' ||
      text == 'enabled' ||
      text == 'on' ||
      text == 'خاص' ||
      text == 'نعم' ||
      text == 'فعال' ||
      text == 'متوفر';
}

int _asInt(dynamic value) {
  return _asNullableInt(value) ?? 0;
}

int? _asNullableInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.round();

  final text = _normalizeArabicDigits(value.toString())
      .replaceAll(',', '')
      .trim();

  if (text.isEmpty) return null;

  final asInt = int.tryParse(text);
  if (asInt != null) return asInt;

  final asDouble = double.tryParse(text);
  if (asDouble != null) return asDouble.round();

  return null;
}

double _asDouble(dynamic value) {
  return _asNullableDouble(value) ?? 0;
}

double? _asNullableDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();

  final text = _normalizeArabicDigits(value.toString())
      .replaceAll(',', '')
      .trim();

  if (text.isEmpty) return null;
  return double.tryParse(text);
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

int _dateSortValue(Map<String, dynamic> row) {
  final value = _firstNonEmptyString(<dynamic>[
    row['updated_at'],
    row['created_at'],
    row['added_date'],
  ]);

  if (value == null) return 0;

  final parsed = DateTime.tryParse(value);
  return parsed?.millisecondsSinceEpoch ?? 0;
}

String _formatPrice(double value) {
  final rounded = value.round();
  final text = rounded.toString();
  final buffer = StringBuffer();

  for (int i = 0; i < text.length; i++) {
    final reverseIndex = text.length - i;
    buffer.write(text[i]);

    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }

  return buffer.toString();
}