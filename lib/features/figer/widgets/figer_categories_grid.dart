import 'package:flutter/material.dart';
import '../models/figer_category_item.dart';
import 'figer_category_card.dart';

class FigerCategoriesGrid extends StatelessWidget {
  final List<FigerCategoryItem> items;
  final void Function(FigerCategoryItem item)? onCategoryTap;

  const FigerCategoriesGrid({
    super.key,
    required this.items,
    this.onCategoryTap,
  });

  double _cardHeight(double width) {
    if (width >= 1100) return 312;
    if (width >= 800) return 286;
    if (width >= 600) return 272;
    if (width >= 430) return 262;
    if (width >= 390) return 254;
    if (width >= 360) return 248;
    return 242;
  }

  double _spacing(double width) {
    if (width >= 700) return 18;
    if (width < 390) return 12;
    return 14;
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _FigerCategoriesEmptyState();
    }

    final width = MediaQuery.sizeOf(context).width;
    final horizontalPadding = width >= 700 ? 24.0 : 0.0;
    final spacing = _spacing(width);
    final crossAxisCount = width >= 1100
        ? 4
        : width >= 800
            ? 3
            : 2;

    final cardHeight = _cardHeight(width);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: GridView.builder(
        itemCount: items.length,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        clipBehavior: Clip.none,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
          mainAxisExtent: cardHeight,
        ),
        itemBuilder: (context, index) {
          final item = items[index];

          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.94, end: 1),
            duration: Duration(milliseconds: 260 + (index * 35)),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) {
              return Opacity(
                opacity: value.clamp(0, 1),
                child: Transform.translate(
                  offset: Offset(0, (1 - value) * 18),
                  child: child,
                ),
              );
            },
            child: RepaintBoundary(
              child: FigerCategoryCard(
                title: item.title,
                subtitle: item.subtitle,
                icon: item.icon,
                colors: item.colors,
                imageUrl: item.imageUrl,
                assetImagePath: item.assetImagePath,
                onTap: () => onCategoryTap?.call(item),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FigerCategoriesEmptyState extends StatelessWidget {
  const _FigerCategoriesEmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFFE7ECF3),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.grid_view_rounded,
              size: 30,
              color: Color(0xFF6D5DF6),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'لا توجد فئات حالياً',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'عند إضافة فئات جديدة ستظهر هنا بشكل مرتب وواضح.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              fontWeight: FontWeight.w500,
              color: Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    );
  }
}
