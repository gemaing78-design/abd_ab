
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/product_details_model.dart';

class CartPage extends StatefulWidget {
  const CartPage({super.key});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  static const String _fontFamily = 'Tajawal';

  static const Color _pageBg = Color(0xFFE9E6E3);
  static const Color _surface = Color(0xFFF8F6F3);
  static const Color _surfaceMuted = Color(0xFFF1EEEA);
  static const Color _textPrimary = Color(0xFF5A5652);
  static const Color _textSecondary = Color(0xFF8C857E);
  static const Color _border = Color(0xFFD9D2CB);
  static const Color _danger = Color(0xFFD97878);
  static const Color _accentDark = Color(0xFFF2A05A);

  late List<_CartItemModel> _cartItems;
  final TextEditingController _couponController = TextEditingController();
  int _bottomNavIndex = 3;

  @override
  void initState() {
    super.initState();
    _cartItems = List<_CartItemModel>.from(_demoCartItems);
  }

  @override
  void dispose() {
    _couponController.dispose();
    super.dispose();
  }

  double get _subtotal {
    return _cartItems.fold<double>(
      0,
      (sum, item) => sum + (item.product.salePrice * item.quantity),
    );
  }

  double get _shippingFee => 5000;

  double get _total => _subtotal + _shippingFee;

  int get _itemsCount {
    return _cartItems.fold<int>(0, (sum, item) => sum + item.quantity);
  }

  void _increaseQty(int index) {
    final item = _cartItems[index];
    if (!item.product.isAvailable || item.product.stockQty <= 0) return;
    if (item.quantity >= item.product.stockQty) return;

    setState(() {
      _cartItems[index] = item.copyWith(quantity: item.quantity + 1);
    });
  }

  void _decreaseQty(int index) {
    final item = _cartItems[index];
    if (item.quantity <= 1) return;

    setState(() {
      _cartItems[index] = item.copyWith(quantity: item.quantity - 1);
    });
  }

  void _removeItem(int index) {
    if (index < 0 || index >= _cartItems.length) return;
    final removed = _cartItems[index];

    setState(() {
      _cartItems.removeAt(index);
    });

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('تم حذف ${removed.product.title} من السلة'),
        ),
      );
  }

  void _openProduct(_CartItemModel item) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('فتح تفاصيل ${item.product.title}'),
        ),
      );
  }

  Future<void> _checkout() async {
    if (_cartItems.isEmpty) return;

    final result = await showDialog<_CheckoutCustomerData>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CheckoutCustomerDialog(
        total: _total,
        itemsCount: _itemsCount,
      ),
    );

    if (!mounted || result == null) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'تم استلام طلب ${result.customerName} وسيتم التواصل على ${result.phone}',
          ),
        ),
      );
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

  String _variantLabel(_CartItemModel item) {
    String? colorLabel;
    String? sizeLabel;

    for (final option in item.product.colors) {
      if (option.id == item.selectedColorId) {
        colorLabel = option.label;
        break;
      }
    }

    for (final option in item.product.sizes) {
      if (option.id == item.selectedSizeId) {
        sizeLabel = option.label;
        break;
      }
    }

    final parts = <String>[];
    if (colorLabel != null && colorLabel.trim().isNotEmpty) {
      parts.add(colorLabel.trim());
    }
    if (sizeLabel != null && sizeLabel.trim().isNotEmpty) {
      parts.add(sizeLabel.trim());
    }
    if (parts.isEmpty) {
      parts.add(item.product.category);
    }

    return parts.join(' • ');
  }

  Widget _buildDeleteBackground() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _danger,
        borderRadius: BorderRadius.circular(28),
      ),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Container(
        width: 58,
        height: 90,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Icon(
          Icons.delete_outline_rounded,
          color: Colors.white,
          size: 30,
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Row(
        children: [
          _TopCircleButton(
            icon: Icons.arrow_back_ios_new_rounded,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const Expanded(
            child: Text(
              'سلة الطلبات',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: _textPrimary,
              ),
            ),
          ),
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _surface,
              shape: BoxShape.circle,
              border: Border.all(color: _border),
            ),
            child: Text(
              '$_itemsCount',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: _textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 180),
      children: [
        const SizedBox(height: 60),
        Container(
          width: 120,
          height: 120,
          margin: const EdgeInsets.only(bottom: 18),
          decoration: BoxDecoration(
            color: _surface,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: const Icon(
            Icons.shopping_bag_outlined,
            size: 54,
            color: _textPrimary,
          ),
        ),
        const Text(
          'السلة فارغة',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: _textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'ابدأ بإضافة المنتجات التي تريد بيعها أو طلبها، وبعدها راجعها هنا قبل إتمام الطلب.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.8,
            fontWeight: FontWeight.w600,
            color: _textSecondary,
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          style: FilledButton.styleFrom(
            backgroundColor: _accentDark,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          child: const Text(
            'العودة للتسوق',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCartList() {
    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 255),
      itemCount: _cartItems.length,
      itemBuilder: (context, index) {
        final item = _cartItems[index];

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Dismissible(
            key: ValueKey(
              '${item.product.id}_${item.selectedColorId}_${item.selectedSizeId}_$index',
            ),
            direction: DismissDirection.startToEnd,
            background: _buildDeleteBackground(),
            onDismissed: (_) => _removeItem(index),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _CartRowCard(
                item: item,
                formatPrice: _formatPrice,
                subtitle: _variantLabel(item),
                onTap: () => _openProduct(item),
                onRemove: () => _removeItem(index),
                onIncrease: () => _increaseQty(index),
                onDecrease: () => _decreaseQty(index),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomSection() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 30,
              offset: const Offset(0, -10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _CouponField(controller: _couponController),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'الإجمالي',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                          color: _textPrimary,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'اطلب الآن واحصل على شحن مجاني',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${_formatPrice(_total)} د.ع',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: _textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'أجور التوصيل ${_formatPrice(_shippingFee)} د.ع',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _cartItems.isEmpty
                    ? null
                    : () {
                        _checkout();
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: _accentDark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(58),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: const Text(
                  'إتمام الطلب',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _BottomMockNavigationBar(
              currentIndex: _bottomNavIndex,
              badgeCount: _cartItems.length,
              onTap: (index) {
                setState(() => _bottomNavIndex = index);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEmpty = _cartItems.isEmpty;
    final baseTheme = Theme.of(context);

    return Theme(
      data: baseTheme.copyWith(
        textTheme: baseTheme.textTheme.apply(fontFamily: _fontFamily),
        primaryTextTheme: baseTheme.primaryTextTheme.apply(fontFamily: _fontFamily),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: _fontFamily),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: _pageBg,
            body: Column(
              children: [
                SafeArea(bottom: false, child: _buildAppBar()),
                Expanded(
                  child: isEmpty ? _buildEmptyState() : _buildCartList(),
                ),
              ],
            ),
            bottomNavigationBar: _buildBottomSection(),
          ),
        ),
      ),
    );
  }
}

class _CartRowCard extends StatelessWidget {
  final _CartItemModel item;
  final String subtitle;
  final String Function(double value) formatPrice;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  const _CartRowCard({
    required this.item,
    required this.subtitle,
    required this.formatPrice,
    required this.onTap,
    required this.onRemove,
    required this.onIncrease,
    required this.onDecrease,
  });

  static const Color _surface = Color(0xFFF8F6F3);
  static const Color _textPrimary = Color(0xFF5A5652);
  static const Color _textSecondary = Color(0xFF8C857E);
  static const Color _border = Color(0xFFD9D2CB);

  @override
  Widget build(BuildContext context) {
    final product = item.product;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: _border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.035),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              _CartThumb(product: product),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            product.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.2,
                              fontWeight: FontWeight.w800,
                              color: _textPrimary,
                              height: 1.25,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: onRemove,
                          child: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: _textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${formatPrice(product.salePrice)} د.ع',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: _textPrimary,
                            ),
                          ),
                        ),
                        _QuantityPill(
                          quantity: item.quantity,
                          onIncrease: onIncrease,
                          onDecrease: onDecrease,
                        ),
                      ],
                    ),
                    if (!product.isAvailable || product.stockQty <= 0) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'المنتج غير متوفر حالياً',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFD97878),
                        ),
                      ),
                    ],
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

class _CartThumb extends StatelessWidget {
  final ProductDetailsModel product;

  const _CartThumb({required this.product});

  static const Color _surfaceMuted = Color(0xFFF1EEEA);
  static const Color _border = Color(0xFFD9D2CB);
  static const Color _textPrimary = Color(0xFF5A5652);
  static const Color _textSecondary = Color(0xFF8C857E);

  IconData _categoryIcon() {
    final category = product.category;
    if (category.contains('عطر')) return Icons.spa_rounded;
    if (category.contains('جهاز')) return Icons.devices_other_rounded;
    if (category.contains('منزل')) return Icons.chair_rounded;
    if (category.contains('عناية')) return Icons.favorite_outline_rounded;
    if (category.contains('حقيبة') || category.contains('اكسسوارات')) {
      return Icons.shopping_bag_outlined;
    }
    return Icons.checkroom_rounded;
  }

  Color _placeholderColor() {
    final color = product.colors.isNotEmpty ? product.colors.first.color : null;
    return color ?? const Color(0xFFE7D8CA);
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = product.imageUrls.isNotEmpty ? product.imageUrls.first : null;

    return Container(
      width: 78,
      height: 78,
      decoration: BoxDecoration(
        color: _surfaceMuted,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: imageUrl != null && imageUrl.trim().isNotEmpty
            ? Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _buildPlaceholder(),
              )
            : _buildPlaceholder(),
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      color: _surfaceMuted,
      alignment: Alignment.center,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _placeholderColor().withOpacity(0.22),
              shape: BoxShape.circle,
            ),
          ),
          Icon(
            _categoryIcon(),
            size: 28,
            color: _placeholderColor().computeLuminance() > 0.7
                ? _textPrimary
                : _textSecondary,
          ),
        ],
      ),
    );
  }
}

class _QuantityPill extends StatelessWidget {
  final int quantity;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  const _QuantityPill({
    required this.quantity,
    required this.onIncrease,
    required this.onDecrease,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EEEA),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFD9D2CB)),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _QtyIconButton(
              icon: Icons.remove_rounded,
              onTap: onDecrease,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '$quantity',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF5A5652),
                ),
              ),
            ),
            _QtyIconButton(
              icon: Icons.add_rounded,
              onTap: onIncrease,
            ),
          ],
        ),
      ),
    );
  }
}

class _QtyIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _QtyIconButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Ink(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: 17,
          color: const Color(0xFF7B746D),
        ),
      ),
    );
  }
}

class _CouponField extends StatelessWidget {
  final TextEditingController controller;

  const _CouponField({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EEEA),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.confirmation_number_outlined,
            size: 19,
            color: Color(0xFF8C857E),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: 'أدخل كود الخصم',
                hintStyle: TextStyle(
                  color: Color(0xFFA39B94),
                  fontSize: 13.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: const TextStyle(
                color: Color(0xFF5A5652),
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomMockNavigationBar extends StatelessWidget {
  final int currentIndex;
  final int badgeCount;
  final ValueChanged<int> onTap;

  const _BottomMockNavigationBar({
    required this.currentIndex,
    required this.badgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      Icons.home_outlined,
      Icons.grid_view_rounded,
      Icons.chat_bubble_outline_rounded,
      Icons.shopping_bag_outlined,
      Icons.person_outline_rounded,
    ];

    return Container(
      height: 58,
      decoration: const BoxDecoration(
        color: Color(0xFFF8F6F3),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(items.length, (index) {
          final selected = currentIndex == index;
          final icon = items[index];

          return GestureDetector(
            onTap: () => onTap(index),
            child: SizedBox(
              width: 44,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 22,
                        color: selected
                            ? const Color(0xFF5A5652)
                            : const Color(0xFFB3ABA4),
                      ),
                      const SizedBox(height: 6),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: selected ? 18 : 0,
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF2A05A),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ],
                  ),
                  if (index == 3 && badgeCount > 0)
                    Positioned(
                      top: 6,
                      left: 22,
                      child: Container(
                        width: 17,
                        height: 17,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF2A05A),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _TopCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _TopCircleButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Ink(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFFF8F6F3),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFD9D2CB)),
        ),
        child: Icon(
          icon,
          size: 18,
          color: const Color(0xFF5A5652),
        ),
      ),
    );
  }
}

class _CheckoutCustomerData {
  final String customerName;
  final String phone;
  final String? alternatePhone;
  final String governorate;
  final String city;
  final String? landmark;
  final String? notes;
  final String? sourcePageId;
  final String? sourcePageName;

  const _CheckoutCustomerData({
    required this.customerName,
    required this.phone,
    required this.alternatePhone,
    required this.governorate,
    required this.city,
    required this.landmark,
    required this.notes,
    this.sourcePageId,
    this.sourcePageName,
  });
}

class _CheckoutCustomerDialog extends StatefulWidget {
  final double total;
  final int itemsCount;

  const _CheckoutCustomerDialog({
    required this.total,
    required this.itemsCount,
  });

  @override
  State<_CheckoutCustomerDialog> createState() => _CheckoutCustomerDialogState();
}

class _CheckoutCustomerDialogState extends State<_CheckoutCustomerDialog> {
  static const String _fontFamily = 'Tajawal';
  static const String _storsPagesTable = 'stors_pages';

  final SupabaseClient _sb = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _alternatePhoneController = TextEditingController();
  final _cityController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _notesController = TextEditingController();

  String? _selectedGovernorate;
  String? _selectedPageId;
  bool _isLoadingPages = true;
  List<_CheckoutStorePage> _pages = const [];

  @override
  void initState() {
    super.initState();
    _loadPages();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _alternatePhoneController.dispose();
    _cityController.dispose();
    _landmarkController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadPages() async {
    try {
      setState(() => _isLoadingPages = true);

      final currentUser = _sb.auth.currentUser;
      if (currentUser == null) {
        if (!mounted) return;
        setState(() {
          _pages = const [];
          _isLoadingPages = false;
        });
        return;
      }

      final response = await _sb
          .from(_storsPagesTable)
          .select()
          .order('created_at', ascending: false);

      if (response is! List) {
        if (!mounted) return;
        setState(() {
          _pages = const [];
          _isLoadingPages = false;
        });
        return;
      }

      final rows = response
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final userKeys = _buildCurrentUserKeys(currentUser);
      final pages = <_CheckoutStorePage>[];

      for (final row in rows) {
        if (!_pageBelongsToCurrentUser(row, userKeys)) {
          continue;
        }
        final page = _CheckoutStorePage.fromMap(row);
        if (page.title.trim().isEmpty) continue;
        pages.add(page);
      }

      final unique = <String, _CheckoutStorePage>{};
      for (final page in pages) {
        final key = page.id.trim().isNotEmpty ? page.id.trim() : page.title.trim();
        unique[key] = page;
      }

      if (!mounted) return;
      final resolvedPages = unique.values.toList();
      setState(() {
        _pages = resolvedPages;
        if (resolvedPages.length == 1) {
          _selectedPageId = resolvedPages.first.id;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pages = const [];
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingPages = false);
      }
    }
  }

  Set<String> _buildCurrentUserKeys(User currentUser) {
    final metadata = currentUser.userMetadata ?? <String, dynamic>{};

    final values = <String?>[
      currentUser.id,
      currentUser.email,
      currentUser.phone,
      metadata['id']?.toString(),
      metadata['user_id']?.toString(),
      metadata['profile_id']?.toString(),
      metadata['owner_id']?.toString(),
      metadata['username']?.toString(),
      metadata['user_name']?.toString(),
      metadata['full_name']?.toString(),
      metadata['fullName']?.toString(),
      metadata['name']?.toString(),
      metadata['phone']?.toString(),
      metadata['phone_number']?.toString(),
      metadata['email']?.toString(),
    ];

    return values
        .map((e) => e?.trim().toLowerCase() ?? '')
        .where((e) => e.isNotEmpty)
        .toSet();
  }

  bool _pageBelongsToCurrentUser(
    Map<String, dynamic> row,
    Set<String> userKeys,
  ) {
    final candidates = <String?>[
      row['user_id']?.toString(),
      row['owner_id']?.toString(),
      row['profile_id']?.toString(),
      row['created_by']?.toString(),
      row['created_by_user_id']?.toString(),
      row['customer_id']?.toString(),
      row['account_id']?.toString(),
      row['admin_id']?.toString(),
      row['username']?.toString(),
      row['user_name']?.toString(),
      row['owner_username']?.toString(),
      row['phone']?.toString(),
      row['owner_phone']?.toString(),
      row['email']?.toString(),
      row['owner_email']?.toString(),
      row['full_name']?.toString(),
      row['name']?.toString(),
    ];

    for (final candidate in candidates) {
      final value = candidate?.trim().toLowerCase() ?? '';
      if (value.isNotEmpty && userKeys.contains(value)) {
        return true;
      }
    }

    return false;
  }

  _CheckoutStorePage? get _selectedPage {
    if (_selectedPageId == null) return null;
    for (final page in _pages) {
      if (page.id == _selectedPageId) return page;
    }
    return null;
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

  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFF8C857E)),
      prefixIcon: Icon(icon, color: const Color(0xFF5A5652)),
      filled: true,
      fillColor: const Color(0xFFF1EEEA),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFD9D2CB)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFD9D2CB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFF2A05A), width: 1.3),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFD97878)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFD97878), width: 1.3),
      ),
    );
  }

  void _submit() {
    if (_pages.isNotEmpty &&
        (_selectedPageId == null || _selectedPageId!.trim().isEmpty)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('يرجى اختيار البيج'),
          ),
        );
      return;
    }

    if (!_formKey.currentState!.validate()) return;
    if (_selectedGovernorate == null || _selectedGovernorate!.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('يرجى اختيار المحافظة'),
          ),
        );
      return;
    }

    Navigator.of(context).pop(
      _CheckoutCustomerData(
        customerName: _nameController.text.trim(),
        phone: _phoneController.text.trim(),
        alternatePhone: _alternatePhoneController.text.trim().isEmpty
            ? null
            : _alternatePhoneController.text.trim(),
        governorate: _selectedGovernorate!,
        city: _cityController.text.trim(),
        landmark: _landmarkController.text.trim().isEmpty
            ? null
            : _landmarkController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
        sourcePageId: _selectedPage?.id,
        sourcePageName: _selectedPage?.title,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);

    return Theme(
      data: baseTheme.copyWith(
        textTheme: baseTheme.textTheme.apply(fontFamily: _fontFamily),
        primaryTextTheme: baseTheme.primaryTextTheme.apply(fontFamily: _fontFamily),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: _fontFamily),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F6F3),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0xFFD9D2CB)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF2A05A).withOpacity(0.14),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.shopping_bag_outlined,
                              color: Color(0xFFF2A05A),
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'إتمام الطلب',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF5A5652),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'أدخل بيانات العميل لإرسال ${widget.itemsCount} منتج بإجمالي ${_formatPrice(widget.total)} د.ع',
                                  style: const TextStyle(
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFF8C857E),
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (_isLoadingPages)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          alignment: Alignment.center,
                          child: const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else if (_pages.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          value: _selectedPageId,
                          isExpanded: true,
                          items: _pages
                              .map(
                                (page) => DropdownMenuItem<String>(
                                  value: page.id,
                                  child: Text(
                                    page.subtitle.trim().isEmpty
                                        ? page.title
                                        : '${page.title} - ${page.subtitle}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            setState(() => _selectedPageId = value);
                          },
                          decoration: _fieldDecoration(
                            label: 'البيج',
                            icon: Icons.storefront_rounded,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'اسم العميل',
                          icon: Icons.person_outline,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'يرجى إدخال اسم العميل';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'رقم الهاتف',
                          icon: Icons.phone_outlined,
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) {
                            return 'يرجى إدخال رقم الهاتف';
                          }
                          if (text.length < 8) {
                            return 'رقم الهاتف غير صحيح';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _alternatePhoneController,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'رقم هاتف احتياطي',
                          icon: Icons.phone_enabled_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _selectedGovernorate,
                        items: _iraqGovernorates
                            .map(
                              (item) => DropdownMenuItem<String>(
                                value: item,
                                child: Text(item),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          setState(() => _selectedGovernorate = value);
                        },
                        decoration: _fieldDecoration(
                          label: 'المحافظة',
                          icon: Icons.map_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _cityController,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'المدينة',
                          icon: Icons.location_city_outlined,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'يرجى إدخال المدينة';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _landmarkController,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          label: 'نقطة دالة',
                          icon: Icons.place_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _notesController,
                        minLines: 3,
                        maxLines: 3,
                        decoration: _fieldDecoration(
                          label: 'ملاحظات',
                          icon: Icons.notes_outlined,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                side: const BorderSide(
                                  color: Color(0xFFD9D2CB),
                                ),
                              ),
                              child: const Text(
                                'إلغاء',
                                style: TextStyle(
                                  fontSize: 14.2,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF5A5652),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: _submit,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFF2A05A),
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(54),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              child: const Text(
                                'تأكيد الطلب',
                                style: TextStyle(
                                  fontSize: 14.8,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckoutStorePage {
  final String id;
  final String title;
  final String subtitle;

  const _CheckoutStorePage({
    required this.id,
    required this.title,
    this.subtitle = '',
  });

  factory _CheckoutStorePage.fromMap(Map<String, dynamic> map) {
    final title = _firstFilled([
      map['title'],
      map['name'],
      map['page_name'],
      map['store_name'],
      map['username'],
    ]);

    final subtitle = _firstFilled([
      map['username'],
      map['phone'],
      map['email'],
      map['slug'],
    ]);

    return _CheckoutStorePage(
      id: (map['id'] ?? '').toString().trim(),
      title: title.isEmpty ? 'بيج بدون اسم' : title,
      subtitle: subtitle,
    );
  }
}

String _firstFilled(List<dynamic> values) {
  for (final value in values) {
    final text = (value ?? '').toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

class _CartItemModel {
  final ProductDetailsModel product;
  final int quantity;
  final String? selectedColorId;
  final String? selectedSizeId;

  const _CartItemModel({
    required this.product,
    required this.quantity,
    this.selectedColorId,
    this.selectedSizeId,
  });

  _CartItemModel copyWith({
    ProductDetailsModel? product,
    int? quantity,
    String? selectedColorId,
    String? selectedSizeId,
  }) {
    return _CartItemModel(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      selectedColorId: selectedColorId ?? this.selectedColorId,
      selectedSizeId: selectedSizeId ?? this.selectedSizeId,
    );
  }
}

const List<String> _iraqGovernorates = [
  'بغداد',
  'البصرة',
  'نينوى',
  'أربيل',
  'النجف',
  'كربلاء',
  'بابل',
  'ذي قار',
  'ديالى',
  'الأنبار',
  'كركوك',
  'السليمانية',
  'واسط',
  'صلاح الدين',
  'ميسان',
  'المثنى',
  'الديوانية',
  'دهوك',
];

final List<_CartItemModel> _demoCartItems = [
  _CartItemModel(
    product: ProductDetailsModel(
      id: '1',
      title: 'فستان سهرة نسائي',
      sku: 'SKU-1',
      category: 'ملابس',
      description: 'فستان تجريبي',
      imageUrls: const [],
      salePrice: 35000,
      wholesalePrice: 25000,
      minPrice: 0,
      oldPrice: 0,
      stockQty: 8,
      isAvailable: true,
      isFeatured: false,
      isNew: true,
      hasDiscount: false,
      colors: const [],
      sizes: const [],
    ),
    quantity: 1,
  ),
  _CartItemModel(
    product: ProductDetailsModel(
      id: '2',
      title: 'جلابية بيتية',
      sku: 'SKU-2',
      category: 'ملابس',
      description: 'جلابية تجريبية',
      imageUrls: const [],
      salePrice: 28000,
      wholesalePrice: 19000,
      minPrice: 0,
      oldPrice: 0,
      stockQty: 5,
      isAvailable: true,
      isFeatured: false,
      isNew: false,
      hasDiscount: false,
      colors: const [],
      sizes: const [],
    ),
    quantity: 2,
  ),
];
