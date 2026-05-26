import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../models/product_details_model.dart';

class ProductVariantsSection extends StatelessWidget {
  final List<ProductVariantOption> colors;
  final List<ProductVariantOption> sizes;
  final String? selectedColorId;
  final String? selectedSizeId;
  final ValueChanged<String> onSelectColor;
  final ValueChanged<String> onSelectSize;

  const ProductVariantsSection({
    super.key,
    required this.colors,
    required this.sizes,
    required this.selectedColorId,
    required this.selectedSizeId,
    required this.onSelectColor,
    required this.onSelectSize,
  });

  @override
  Widget build(BuildContext context) {
    final hasColors = colors.isNotEmpty;
    final hasSizes = sizes.isNotEmpty;

    if (!hasColors && !hasSizes) {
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
            'خيارات المنتج',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),

          if (hasColors) ...[
            const SizedBox(height: 14),
            const Text(
              'الألوان',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: colors.map((item) {
                final isSelected = item.id == selectedColorId;

                return _ColorOptionChip(
                  item: item,
                  isSelected: isSelected,
                  onTap: item.isAvailable ? () => onSelectColor(item.id) : null,
                );
              }).toList(),
            ),
          ],

          if (hasColors && hasSizes) const SizedBox(height: 16),

          if (hasSizes) ...[
            const Text(
              'المقاسات',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: sizes.map((item) {
                final isSelected = item.id == selectedSizeId;

                return _SizeOptionChip(
                  item: item,
                  isSelected: isSelected,
                  onTap: item.isAvailable ? () => onSelectSize(item.id) : null,
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _ColorOptionChip extends StatelessWidget {
  final ProductVariantOption item;
  final bool isSelected;
  final VoidCallback? onTap;

  const _ColorOptionChip({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorCircle = item.color ?? AppTheme.primary;

    return Opacity(
      opacity: item.isAvailable ? 1 : 0.55,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.primary.withOpacity(0.08)
                : AppTheme.surfaceSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppTheme.primary : AppTheme.border,
              width: isSelected ? 1.4 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppTheme.primary.withOpacity(0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: colorCircle,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.black.withOpacity(0.08),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: item.isAvailable
                      ? AppTheme.textPrimary
                      : AppTheme.textSecondary,
                ),
              ),
              if (!item.isAvailable) ...[
                const SizedBox(width: 6),
                const Text(
                  '(غير متوفر)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SizeOptionChip extends StatelessWidget {
  final ProductVariantOption item;
  final bool isSelected;
  final VoidCallback? onTap;

  const _SizeOptionChip({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: item.isAvailable ? 1 : 0.55,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.primary : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppTheme.primary : AppTheme.border,
              width: isSelected ? 1.4 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppTheme.primary.withOpacity(0.16),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Text(
            item.label,
            style: TextStyle(
              fontSize: 12.8,
              fontWeight: FontWeight.w800,
              color: isSelected
                  ? Colors.white
                  : item.isAvailable
                      ? AppTheme.textPrimary
                      : AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}