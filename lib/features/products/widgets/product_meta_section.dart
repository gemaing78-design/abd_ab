import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../models/product_details_model.dart';

class ProductMetaSection extends StatelessWidget {
  final ProductDetailsModel product;

  const ProductMetaSection({
    super.key,
    required this.product,
  });

  @override
  Widget build(BuildContext context) {
    final items = <_MetaItem>[
      _MetaItem(
        icon: Icons.qr_code_rounded,
        title: 'كود المنتج',
        value: product.sku,
      ),
      _MetaItem(
        icon: Icons.category_outlined,
        title: 'القسم',
        value: product.category,
      ),
      if (product.hasBrand)
        _MetaItem(
          icon: Icons.storefront_outlined,
          title: 'العلامة',
          value: product.brand!,
        ),
      if (product.hasMaterial)
        _MetaItem(
          icon: Icons.layers_outlined,
          title: 'الخامة',
          value: product.material!,
        ),
      if (product.hasSource)
        _MetaItem(
          icon: Icons.public_outlined,
          title: 'المصدر',
          value: product.source!,
        ),
      if (product.hasAddedDate)
        _MetaItem(
          icon: Icons.event_outlined,
          title: 'تاريخ الإضافة',
          value: product.addedDate!,
        ),
    ];

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'معلومات إضافية',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          GridView.builder(
            itemCount: items.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.7,
            ),
            itemBuilder: (context, index) {
              final item = items[index];
              return _MetaCard(item: item);
            },
          ),
        ],
      ),
    );
  }
}

class _MetaCard extends StatelessWidget {
  final _MetaItem item;

  const _MetaCard({
    required this.item,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppTheme.border.withOpacity(0.9),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              item.icon,
              color: AppTheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                    height: 1.3,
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

class _MetaItem {
  final IconData icon;
  final String title;
  final String value;

  const _MetaItem({
    required this.icon,
    required this.title,
    required this.value,
  });
}