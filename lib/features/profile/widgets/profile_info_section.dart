import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

class ProfileInfoSection extends StatelessWidget {
  final String fullName;
  final String phone;
  final String email;
  final String city;
  final String address;

  const ProfileInfoSection({
    super.key,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.city,
    required this.address,
  });

  @override
  Widget build(BuildContext context) {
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
            'معلومات الحساب',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 14),
          _ProfileInfoTile(
            icon: Icons.person_rounded,
            title: 'الاسم الكامل',
            value: fullName.isNotEmpty ? fullName : 'غير مضاف',
          ),
          const SizedBox(height: 12),
          _ProfileInfoTile(
            icon: Icons.phone_rounded,
            title: 'رقم الهاتف',
            value: phone.isNotEmpty ? phone : 'غير مضاف',
          ),
          const SizedBox(height: 12),
          _ProfileInfoTile(
            icon: Icons.email_rounded,
            title: 'البريد الإلكتروني',
            value: email.isNotEmpty ? email : 'غير مضاف',
          ),
          const SizedBox(height: 12),
          _ProfileInfoTile(
            icon: Icons.location_city_rounded,
            title: 'المدينة',
            value: city.isNotEmpty ? city : 'غير مضافة',
          ),
          const SizedBox(height: 12),
          _ProfileInfoTile(
            icon: Icons.home_rounded,
            title: 'العنوان',
            value: address.isNotEmpty ? address : 'غير مضاف',
            isMultiline: true,
          ),
        ],
      ),
    );
  }
}

class _ProfileInfoTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final bool isMultiline;

  const _ProfileInfoTile({
    required this.icon,
    required this.title,
    required this.value,
    this.isMultiline = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        crossAxisAlignment:
            isMultiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              icon,
              color: AppTheme.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  maxLines: isMultiline ? 3 : 1,
                  overflow:
                      isMultiline ? TextOverflow.ellipsis : TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                    height: 1.4,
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