import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../stors/pages/stors_page.dart';

class ProfileMenuSection extends StatelessWidget {
  final VoidCallback? onOrdersTap;
  final VoidCallback? onFavoritesTap;
  final VoidCallback? onAddressesTap;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onLogoutTap;

  const ProfileMenuSection({
    super.key,
    this.onOrdersTap,
    this.onFavoritesTap,
    this.onAddressesTap,
    this.onSettingsTap,
    this.onLogoutTap,
  });

  void _openStorsPage(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const StorsPage(),
      ),
    );
  }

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
        children: [
          _ProfileMenuTile(
            icon: Icons.web_rounded,
            title: 'صفحات العميل',
            subtitle: 'فتح صفحة تنظيم وإدارة بيجات العميل داخل التطبيق',
            onTap: () => _openStorsPage(context),
          ),
          const SizedBox(height: 12),
          _ProfileMenuTile(
            icon: Icons.dashboard_customize_rounded,
            title: 'إدارة البيجات',
            subtitle: 'الدخول إلى واجهة ترتيب ومتابعة صفحات العميل بسهولة',
            onTap: () => _openStorsPage(context),
          ),
          const SizedBox(height: 12),
          _ProfileMenuTile(
            icon: Icons.account_tree_rounded,
            title: 'تنظيم الصفحات',
            subtitle: 'عرض وتنظيم البيجات الخاصة بالعميل بشكل مرتب وواضح',
            onTap: () => _openStorsPage(context),
          ),
          const SizedBox(height: 12),
          _ProfileMenuTile(
            icon: Icons.settings_applications_rounded,
            title: 'إعدادات البيجات',
            subtitle: 'التحكم بطريقة عرض وإدارة صفحات العميل من مكان واحد',
            onTap: () => _openStorsPage(context),
          ),
          const SizedBox(height: 12),
          _ProfileMenuTile(
            icon: Icons.logout_rounded,
            title: 'تسجيل الخروج',
            subtitle: 'الخروج من الحساب الحالي',
            isDanger: true,
            onTap: onLogoutTap,
          ),
        ],
      ),
    );
  }
}

class _ProfileMenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isDanger;
  final VoidCallback? onTap;

  const _ProfileMenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.isDanger = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accentColor = isDanger ? Colors.red : AppTheme.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDanger ? Colors.red.withOpacity(0.04) : AppTheme.surfaceSoft,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDanger
                ? Colors.red.withOpacity(0.18)
                : AppTheme.border,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: accentColor.withOpacity(0.10),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(
                icon,
                color: accentColor,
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
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: isDanger ? Colors.red.shade700 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16,
              color: accentColor,
            ),
          ],
        ),
      ),
    );
  }
}