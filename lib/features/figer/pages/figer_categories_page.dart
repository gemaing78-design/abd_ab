import 'package:flutter/material.dart';
import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/figer_categories_hero_banner.dart';
import '../widgets/figer_categories_section_header.dart';
import 'Profile_Category_Page.dart';

class FigerCategoriesPage extends StatefulWidget {
  const FigerCategoriesPage({super.key});

  @override
  State<FigerCategoriesPage> createState() => _FigerCategoriesPageState();
}

class _FigerCategoriesPageState extends State<FigerCategoriesPage> {
  static const String _kCategoriesTable = 'categories';

  bool _isLoading = true;
  String? _error;
  List<_SupabaseCategory> _dbCategories = [];

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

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

  void _openCategory(_SupabaseCategory item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfileCategoryPage(
          categoryTitle: item.title,
          coverUrl: item.coverUrl,
        ),
      ),
    );
  }

  List<_SupabaseCategory> get _categories {
    return _dbCategories.where((e) => e.isActive).toList();
  }

  double _bottomContentPadding(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final width = MediaQuery.sizeOf(context).width;

    if (width < 360) return 138 + bottomInset;
    if (width < 430) return 132 + bottomInset;
    if (width < 600) return 124 + bottomInset;
    return 112 + bottomInset;
  }

  double _cardHeight(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;

    if (width >= 1100) return 310;
    if (width >= 800) return 280;
    if (width >= 430) return 250;
    if (width >= 390) return 238;
    if (width >= 360) return 230;
    return 220;
  }

  int _crossAxisCount(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;

    if (width >= 1100) return 4;
    if (width >= 800) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F8FC),
        body: RefreshIndicator(
          onRefresh: _loadCategories,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverAppBar(
                pinned: true,
                floating: false,
                snap: false,
                elevation: 0,
                scrolledUnderElevation: 0,
                backgroundColor: const Color(0xFFF6F8FC),
                surfaceTintColor: Colors.transparent,
                toolbarHeight: 92,
                automaticallyImplyLeading: true,
                titleSpacing: 16,
                title: const _PremiumPageHeader(),
                actions: [
                  IconButton(
                    onPressed: _loadCategories,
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
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  _bottomContentPadding(context),
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate(
                    [
                      const _FadeSlideIn(
                        delay: 0,
                        child: FigerCategoriesHeroBanner(),
                      ),
                      const SizedBox(height: 24),
                      _FadeSlideIn(
                        delay: 80,
                        child: FigerCategoriesSectionHeader(
                          title: 'فئات البضاعة',
                          subtitle: _isLoading
                              ? 'جارِ تحميل الأقسام...'
                              : categories.isEmpty
                                  ? 'لا توجد أقسام حالياً'
                                  : 'عرض الأقسام حسب الأغلفة المضافة من لوحة الأدمن',
                          onTap: _loadCategories,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_isLoading && _dbCategories.isEmpty)
                        const _LoadingState()
                      else if (_error != null && _dbCategories.isEmpty)
                        _ErrorState(
                          message: _error!,
                          onRetry: _loadCategories,
                        )
                      else if (categories.isEmpty)
                        const _EmptyState()
                      else
                        _FadeSlideIn(
                          delay: 140,
                          child: _CategoryCoverGrid(
                            items: categories,
                            crossAxisCount: _crossAxisCount(context),
                            mainAxisExtent: _cardHeight(context),
                            onTap: _openCategory,
                          ),
                        ),
                    ],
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
      isActive: _asBool(map['is_active'], fallback: true),
    );
  }
}

class _CategoryCoverGrid extends StatelessWidget {
  final List<_SupabaseCategory> items;
  final int crossAxisCount;
  final double mainAxisExtent;
  final ValueChanged<_SupabaseCategory> onTap;

  const _CategoryCoverGrid({
    required this.items,
    required this.crossAxisCount,
    required this.mainAxisExtent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      itemCount: items.length,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        mainAxisExtent: mainAxisExtent,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        return _CategoryCoverCard(
          item: item,
          onTap: () => onTap(item),
        );
      },
    );
  }
}

class _CategoryCoverCard extends StatelessWidget {
  final _SupabaseCategory item;
  final VoidCallback onTap;

  const _CategoryCoverCard({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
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
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _CategoryCoverImage(coverUrl: item.coverUrl),
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.center,
                      colors: [
                        Color(0xD9000000),
                        Color(0x66000000),
                        Color(0x00000000),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  left: 14,
                  bottom: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.18),
                      ),
                    ),
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        height: 1.25,
                      ),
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

class _CategoryCoverImage extends StatelessWidget {
  final String? coverUrl;

  const _CategoryCoverImage({
    required this.coverUrl,
  });

  @override
  Widget build(BuildContext context) {
    if (coverUrl == null || coverUrl!.trim().isEmpty) {
      return _placeholder();
    }

    return Image.network(
      coverUrl!,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => _placeholder(),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return _placeholder(showLoader: true);
      },
    );
  }

  Widget _placeholder({bool showLoader = false}) {
    return Container(
      color: const Color(0xFF0F766E),
      alignment: Alignment.center,
      child: showLoader
          ? const CircularProgressIndicator(color: Colors.white)
          : const Icon(
              Icons.image_outlined,
              size: 46,
              color: Colors.white,
            ),
    );
  }
}

class _PremiumPageHeader extends StatelessWidget {
  const _PremiumPageHeader();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'الأقسام',
          style: TextStyle(
            color: AppTheme.textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w900,
            height: 1.05,
            letterSpacing: -0.4,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'اختر الفئة المناسبة وتصفح البضاعة بسهولة',
          style: TextStyle(
            color: AppTheme.textSecondary,
            fontSize: 13.2,
            fontWeight: FontWeight.w500,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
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

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.category_outlined,
            size: 42,
            color: AppTheme.textSecondary,
          ),
          SizedBox(height: 12),
          Text(
            'لا توجد أقسام متاحة حالياً',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'أضف أقسام من لوحة الأدمن حتى تظهر هنا.',
            textAlign: TextAlign.center,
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

class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorState({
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
            'فشل تحميل الأقسام',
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

class _FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int delay;

  const _FadeSlideIn({
    required this.child,
    this.delay = 0,
  });

  @override
  State<_FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<_FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    _opacity = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );

    _offset = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
      ),
    );

    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _offset,
        child: widget.child,
      ),
    );
  }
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
  return int.tryParse(value.toString().trim()) ?? fallback;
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