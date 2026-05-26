import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import 'product_image_viewer.dart';

class ProductImagesSlider extends StatefulWidget {
  final List<String> imageUrls;
  final String title;
  final bool isFeatured;
  final bool isNew;
  final bool hasDiscount;

  const ProductImagesSlider({
    super.key,
    required this.imageUrls,
    required this.title,
    this.isFeatured = false,
    this.isNew = false,
    this.hasDiscount = false,
  });

  @override
  State<ProductImagesSlider> createState() => _ProductImagesSliderState();
}

class _ProductImagesSliderState extends State<ProductImagesSlider> {
  late final PageController _pageController;
  int _currentIndex = 0;

  bool get _hasImages => widget.imageUrls.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _openViewer(int initialIndex) {
    if (!_hasImages) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductImageViewer(
          title: widget.title,
          imageUrls: widget.imageUrls,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final badges = <String>[
      if (widget.isNew) 'جديد',
      if (widget.isFeatured) 'مميز',
      if (widget.hasDiscount) 'خصم',
    ];

    return Container(
      height: 360,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFF4F4F4),
        borderRadius: BorderRadius.circular(34),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: Stack(
          children: [
            Positioned.fill(
              child: _hasImages
                  ? PageView.builder(
                      controller: _pageController,
                      itemCount: widget.imageUrls.length,
                      onPageChanged: (index) {
                        setState(() => _currentIndex = index);
                      },
                      itemBuilder: (context, index) {
                        final imageUrl = widget.imageUrls[index];

                        return GestureDetector(
                          onTap: () => _openViewer(index),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 28, 22, 44),
                            child: Image.network(
                              imageUrl,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) {
                                return const _ProductImagePlaceholder();
                              },
                              loadingBuilder:
                                  (context, child, loadingProgress) {
                                if (loadingProgress == null) {
                                  return child;
                                }

                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              },
                            ),
                          ),
                        );
                      },
                    )
                  : const Padding(
                      padding: EdgeInsets.fromLTRB(22, 28, 22, 44),
                      child: _ProductImagePlaceholder(),
                    ),
            ),
            if (badges.isNotEmpty)
              Positioned(
                top: 16,
                right: 16,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: badges
                      .map((label) => _ImageBadge(label: label))
                      .toList(),
                ),
              ),
            Positioned(
              bottom: 16,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  _hasImages ? widget.imageUrls.length : 4,
                  (index) {
                    final isActive = index == _currentIndex;

                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: isActive ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppTheme.textPrimary
                            : AppTheme.textSecondary.withOpacity(0.28),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageBadge extends StatelessWidget {
  final String label;

  const _ImageBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _ProductImagePlaceholder extends StatelessWidget {
  const _ProductImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.image_outlined,
            size: 64,
            color: AppTheme.textSecondary,
          ),
          SizedBox(height: 10),
          Text(
            'لا توجد صور لهذا المنتج',
            style: TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}