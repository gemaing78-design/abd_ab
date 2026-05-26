import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

class ProfileHeaderSection extends StatelessWidget {
  final String name;
  final String phone;
  final String email;
  final String? imageUrl;
  final VoidCallback? onEditTap;

  const ProfileHeaderSection({
    super.key,
    required this.name,
    required this.phone,
    required this.email,
    this.imageUrl,
    this.onEditTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.surfaceSoft,
              border: Border.all(color: AppTheme.border),
              boxShadow: AppTheme.softShadow,
              image: imageUrl != null && imageUrl!.trim().isNotEmpty
                  ? DecorationImage(
                      image: NetworkImage(imageUrl!),
                      fit: BoxFit.cover,
                    )
                  : null,
            ),
            child: imageUrl == null || imageUrl!.trim().isEmpty
                ? Icon(
                    Icons.person_rounded,
                    size: 36,
                    color: AppTheme.primary,
                  )
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isNotEmpty ? name : 'مستخدم التطبيق',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 8),
                _InfoRow(
                  icon: Icons.phone_rounded,
                  text: phone.isNotEmpty ? phone : 'لا يوجد رقم هاتف',
                ),
                const SizedBox(height: 6),
                _InfoRow(
                  icon: Icons.email_rounded,
                  text: email.isNotEmpty ? email : 'لا يوجد بريد إلكتروني',
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: onEditTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.10),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                Icons.edit_rounded,
                color: AppTheme.primary,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoRow({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: AppTheme.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Colors.black54,
            ),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}