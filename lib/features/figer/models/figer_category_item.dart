import 'package:flutter/material.dart';

class FigerCategoryItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final String? imageUrl;
  final String? assetImagePath;

  const FigerCategoryItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    this.imageUrl,
    this.assetImagePath,
  });
}