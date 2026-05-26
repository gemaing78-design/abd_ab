import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

class ProductDescriptionSection extends StatefulWidget {
  final String description;

  const ProductDescriptionSection({
    super.key,
    required this.description,
  });

  @override
  State<ProductDescriptionSection> createState() =>
      _ProductDescriptionSectionState();
}

class _ProductDescriptionSectionState extends State<ProductDescriptionSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final hasLongText = widget.description.trim().length > 140;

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
            'الوصف',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: Text(
              widget.description.trim().isEmpty
                  ? 'لا يوجد وصف لهذا المنتج حالياً.'
                  : widget.description,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                height: 1.75,
                color: AppTheme.textPrimary,
              ),
            ),
            secondChild: Text(
              widget.description.trim().isEmpty
                  ? 'لا يوجد وصف لهذا المنتج حالياً.'
                  : widget.description,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                height: 1.75,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          if (hasLongText) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () {
                setState(() => _expanded = !_expanded);
              },
              icon: Icon(
                _expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 20,
              ),
              label: Text(_expanded ? 'عرض أقل' : 'عرض المزيد'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: AppTheme.primary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}