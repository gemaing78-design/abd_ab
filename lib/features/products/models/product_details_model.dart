import 'package:flutter/material.dart';

class ProductDetailsModel {
  final String id;
  final String title;
  final String sku;
  final String category;
  final String? brand;
  final String description;

  final List<String> imageUrls;
  final List<Map<String, dynamic>> mediaItems;

  /// يبقى موجود للتوافق مع الصفحات الحالية،
  /// لكن في منطق الدروبشيبينغ سعر البيع النهائي يحدده التاجر من الحقل المخصص.
  final double salePrice;

  final double? wholesalePrice;
  final double? purchasePrice;
  final double? minPrice;
  final double? oldPrice;

  /// المخزون الحقيقي الكلي
  final int stockQty;

  /// الكمية المحجوزة بطلبات مفتوحة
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

  const ProductDetailsModel({
    required this.id,
    required this.title,
    required this.sku,
    required this.category,
    this.brand,
    required this.description,
    required this.imageUrls,
    this.mediaItems = const [],
    required this.salePrice,
    this.wholesalePrice,
    this.purchasePrice,
    this.minPrice,
    this.oldPrice,
    required this.stockQty,
    this.reservedQty = 0,
    required this.isAvailable,
    this.isFeatured = false,
    this.isNew = false,
    this.hasDiscount = false,
    this.colors = const [],
    this.sizes = const [],
    this.productCode,
    this.material,
    this.source,
    this.addedDate,
  });

  bool get hasImages => imageUrls.isNotEmpty;

  bool get hasWholesalePrice => wholesalePrice != null;

  bool get hasPurchasePrice => purchasePrice != null;

  bool get hasMinPrice => minPrice != null;

  bool get hasOldPrice => oldPrice != null;

  bool get hasBrand => brand != null && brand!.trim().isNotEmpty;

  bool get hasMaterial => material != null && material!.trim().isNotEmpty;

  bool get hasSource => source != null && source!.trim().isNotEmpty;

  bool get hasAddedDate => addedDate != null && addedDate!.trim().isNotEmpty;

  bool get hasColors => colors.isNotEmpty;

  bool get hasSizes => sizes.isNotEmpty;

  bool get hasMediaItems => mediaItems.isNotEmpty;

  /// الكمية المتاحة فعلياً للبيع بعد استبعاد المحجوز
  int get availableQty {
    final value = stockQty - reservedQty;
    return value < 0 ? 0 : value;
  }

  bool get hasAvailableStock => isAvailable && availableQty > 0;

  String get stockLabel {
    if (!isAvailable || availableQty <= 0) return 'نافد';
    if (availableQty <= 5) return 'كمية قليلة';
    return 'متوفر';
  }

  Color get stockColor {
    if (!isAvailable || availableQty <= 0) return Colors.red;
    if (availableQty <= 5) return Colors.orange;
    return Colors.green;
  }

  ProductDetailsModel copyWith({
    String? id,
    String? title,
    String? sku,
    String? category,
    String? brand,
    String? description,
    List<String>? imageUrls,
    List<Map<String, dynamic>>? mediaItems,
    double? salePrice,
    double? wholesalePrice,
    double? purchasePrice,
    double? minPrice,
    double? oldPrice,
    int? stockQty,
    int? reservedQty,
    bool? isAvailable,
    bool? isFeatured,
    bool? isNew,
    bool? hasDiscount,
    List<ProductVariantOption>? colors,
    List<ProductVariantOption>? sizes,
    String? productCode,
    String? material,
    String? source,
    String? addedDate,
  }) {
    return ProductDetailsModel(
      id: id ?? this.id,
      title: title ?? this.title,
      sku: sku ?? this.sku,
      category: category ?? this.category,
      brand: brand ?? this.brand,
      description: description ?? this.description,
      imageUrls: imageUrls ?? this.imageUrls,
      mediaItems: mediaItems ?? this.mediaItems,
      salePrice: salePrice ?? this.salePrice,
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      minPrice: minPrice ?? this.minPrice,
      oldPrice: oldPrice ?? this.oldPrice,
      stockQty: stockQty ?? this.stockQty,
      reservedQty: reservedQty ?? this.reservedQty,
      isAvailable: isAvailable ?? this.isAvailable,
      isFeatured: isFeatured ?? this.isFeatured,
      isNew: isNew ?? this.isNew,
      hasDiscount: hasDiscount ?? this.hasDiscount,
      colors: colors ?? this.colors,
      sizes: sizes ?? this.sizes,
      productCode: productCode ?? this.productCode,
      material: material ?? this.material,
      source: source ?? this.source,
      addedDate: addedDate ?? this.addedDate,
    );
  }
}

class ProductVariantOption {
  final String id;
  final String label;
  final String? value;
  final Color? color;
  final bool isAvailable;

  /// المخزون الحقيقي لهذا اللون/المقاس
  final int stockQty;

  /// الكمية المحجوزة لهذا اللون/المقاس
  final int reservedQty;

  final String? code;

  const ProductVariantOption({
    required this.id,
    required this.label,
    this.value,
    this.color,
    this.isAvailable = true,
    this.stockQty = 0,
    this.reservedQty = 0,
    this.code,
  });

  /// الكمية المتاحة فعلياً لهذا الخيار
  int get availableQty {
    final value = stockQty - reservedQty;
    return value < 0 ? 0 : value;
  }

  bool get hasAvailableStock => isAvailable && availableQty > 0;

  ProductVariantOption copyWith({
    String? id,
    String? label,
    String? value,
    Color? color,
    bool? isAvailable,
    int? stockQty,
    int? reservedQty,
    String? code,
  }) {
    return ProductVariantOption(
      id: id ?? this.id,
      label: label ?? this.label,
      value: value ?? this.value,
      color: color ?? this.color,
      isAvailable: isAvailable ?? this.isAvailable,
      stockQty: stockQty ?? this.stockQty,
      reservedQty: reservedQty ?? this.reservedQty,
      code: code ?? this.code,
    );
  }
}