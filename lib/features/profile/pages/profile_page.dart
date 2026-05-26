import 'package:flutter/material.dart';
import '../../auth/services/auth_service.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/profile_header_section.dart';
import '../widgets/profile_stats_section.dart';
import '../widgets/profile_quick_actions_section.dart';
import '../widgets/profile_info_section.dart';
import '../widgets/profile_menu_section.dart';
import 'my_orders_page.dart';

class ProfilePage extends StatefulWidget {
  static const String _fontFamily = 'Tajawal';

  const ProfilePage({super.key});

  static Widget _withTajawalTheme(BuildContext context, Widget child) {
    final baseTheme = Theme.of(context);
    final updatedTextTheme = baseTheme.textTheme.apply(
      fontFamily: _fontFamily,
      bodyColor: AppTheme.textPrimary,
      displayColor: AppTheme.textPrimary,
    );

    return Theme(
      data: baseTheme.copyWith(
        textTheme: updatedTextTheme,
        primaryTextTheme: baseTheme.primaryTextTheme.apply(
          fontFamily: _fontFamily,
        ),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          fontFamily: _fontFamily,
        ),
        child: child,
      ),
    );
  }

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _isLoggingOut = false;

  Map<String, dynamic> get _meta {
    final user = AuthService.instance.currentUser();
    final raw = user?.userMetadata;
    if (raw is Map<String, dynamic>) return raw;
    return <String, dynamic>{};
  }

  String _readMetaString(List<String> keys, {String fallback = ''}) {
    for (final key in keys) {
      final value = _meta[key];
      if (value == null) continue;
      final text = value.toString().trim();
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  String get _fullName {
    return _readMetaString(
      ['full_name', 'name', 'fullName'],
      fallback: 'مستخدم التطبيق',
    );
  }

  String get _username {
    return _readMetaString(
      ['username', 'user_name'],
      fallback: '',
    );
  }

  String get _phone {
    final userPhone = AuthService.instance.currentUser()?.phone?.trim() ?? '';
    if (userPhone.isNotEmpty) return userPhone;
    return _readMetaString(['phone']);
  }

  String get _email {
    final userEmail = AuthService.instance.currentUser()?.email?.trim() ?? '';
    if (userEmail.isNotEmpty) return userEmail;
    return _readMetaString(['email']);
  }

  String get _birthDate {
    return _readMetaString(['birth_date', 'birthDate']);
  }

  String get _city {
    return _readMetaString(['city', 'governorate'], fallback: 'غير مضافة');
  }

  String get _address {
    return _readMetaString(
      ['address', 'landmark', 'notes'],
      fallback: 'غير مضاف',
    );
  }

  String get _avatarUrl {
    return _readMetaString(['avatar_url', 'image_url', 'photo_url']);
  }

  String get _headerName {
    if (_fullName.trim().isNotEmpty && _fullName != 'مستخدم التطبيق') {
      return _fullName;
    }
    if (_username.trim().isNotEmpty) return _username;
    return 'مستخدم التطبيق';
  }

  String get _headerSubtitleEmail {
    if (_email.trim().isNotEmpty) return _email;
    if (_username.trim().isNotEmpty) return '@$_username';
    return 'لا يوجد بريد إلكتروني';
  }

  void _openMyOrdersPage() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: const MyOrdersPage(),
          );
        },
        transitionsBuilder: (_, animation, secondaryAnimation, child) {
          final offsetAnimation = Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );

          final fadeAnimation = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOut,
          );

          return SlideTransition(
            position: offsetAnimation,
            child: FadeTransition(
              opacity: fadeAnimation,
              child: child,
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleLogout() async {
    if (_isLoggingOut) return;

    setState(() => _isLoggingOut = true);

    try {
      Navigator.of(context).pop();
      await AuthService.instance.signOut();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'فشل تسجيل الخروج: $e',
            textAlign: TextAlign.right,
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppTheme.danger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoggingOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ProfilePage._withTajawalTheme(
      context,
      Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          elevation: 0,
          centerTitle: true,
          backgroundColor: AppTheme.background,
          surfaceTintColor: Colors.transparent,
          title: const Text(
            'الملف الشخصي',
            style: TextStyle(
              fontFamily: ProfilePage._fontFamily,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              children: [
                ProfileHeaderSection(
                  name: _headerName,
                  phone: _phone,
                  email: _headerSubtitleEmail,
                  imageUrl: _avatarUrl,
                  onEditTap: () {},
                ),
                const SizedBox(height: 16),
                _StatsOpenButton(
                  onTap: () {
                    _showStatsDialog(context);
                  },
                ),
                const SizedBox(height: 16),
                _MyOrdersOpenButton(
                  onTap: _openMyOrdersPage,
                ),
                const SizedBox(height: 16),
                ProfileQuickActionsSection(
                  onEditProfileTap: () {},
                  onWalletTap: () {},
                  onSupportTap: () {},
                  onNotificationsTap: () {},
                ),
                const SizedBox(height: 16),
                ProfileInfoSection(
                  fullName: _fullName,
                  phone: _phone,
                  email: _email.isNotEmpty ? _email : _birthDate,
                  city: _city,
                  address: _address,
                ),
                const SizedBox(height: 16),
                ProfileMenuSection(
                  onLogoutTap: () {
                    _showLogoutSheet(context);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showStatsDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) {
        return ProfilePage._withTajawalTheme(
          context,
          Dialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'إحصائيات الحساب',
                          style: TextStyle(
                            fontFamily: ProfilePage._fontFamily,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => Navigator.pop(context),
                        borderRadius: BorderRadius.circular(14),
                        child: Ink(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: AppTheme.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: ProfileStatsSection(
                        ordersCount: 128,
                        rejectedOrdersCount: 11,
                        reviewingOrdersCount: 17,
                        deliveringOrdersCount: 23,
                        deferredOrdersCount: 9,
                        totalBalance: 2450000,
                        profits: 780000,
                        walletBalance: 615000,
                        onCalendarFilterTap: () async {
                          Navigator.pop(context);
                          await _showCalendarFilter(context);
                        },
                        onMoreFilterTap: () {
                          Navigator.pop(context);
                          _showStatsMoreFilter(context);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showCalendarFilter(BuildContext context) async {
    final now = DateTime.now();
    await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 3),
      initialDateRange: DateTimeRange(
        start: DateTime(now.year, now.month, 1),
        end: now,
      ),
      helpText: 'تحديد فترة الإحصائيات',
      cancelText: 'إلغاء',
      confirmText: 'تطبيق',
      saveText: 'حفظ',
      fieldStartHintText: 'من تاريخ',
      fieldEndHintText: 'إلى تاريخ',
      builder: (context, child) {
        return ProfilePage._withTajawalTheme(
          context,
          Theme(
            data: Theme.of(context).copyWith(
              colorScheme: ColorScheme.fromSeed(
                seedColor: AppTheme.primary,
                primary: AppTheme.primary,
              ),
            ),
            child: child!,
          ),
        );
      },
    );
  }

  void _showStatsMoreFilter(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        return ProfilePage._withTajawalTheme(
          context,
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              boxShadow: AppTheme.softShadow,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppTheme.textSecondary.withOpacity(0.20),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'فلترة الإحصائيات',
                  style: TextStyle(
                    fontFamily: ProfilePage._fontFamily,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                _StatsFilterOption(
                  title: 'كل الطلبات',
                  icon: Icons.apps_rounded,
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(height: 10),
                _StatsFilterOption(
                  title: 'الطلبات المكتملة فقط',
                  icon: Icons.verified_rounded,
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(height: 10),
                _StatsFilterOption(
                  title: 'طلبات الأرباح الأعلى',
                  icon: Icons.auto_graph_rounded,
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(height: 10),
                _StatsFilterOption(
                  title: 'طلبات المحافظات',
                  icon: Icons.location_city_rounded,
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showLogoutSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      isDismissible: !_isLoggingOut,
      enableDrag: !_isLoggingOut,
      builder: (_) {
        return ProfilePage._withTajawalTheme(
          context,
          StatefulBuilder(
            builder: (context, setSheetState) {
              return Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  boxShadow: AppTheme.softShadow,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 52,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppTheme.textSecondary.withOpacity(0.20),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppTheme.danger.withOpacity(0.10),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.logout_rounded,
                        color: AppTheme.danger,
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'تسجيل الخروج',
                      style: TextStyle(
                        fontFamily: ProfilePage._fontFamily,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'هل تريد تسجيل الخروج من الحساب الحالي؟',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: ProfilePage._fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _isLoggingOut
                                ? null
                                : () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(54),
                              side: const BorderSide(color: AppTheme.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: const Text(
                              'إلغاء',
                              style: TextStyle(
                                fontFamily: ProfilePage._fontFamily,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _isLoggingOut ? null : _handleLogout,
                            style: ElevatedButton.styleFrom(
                              elevation: 0,
                              backgroundColor: AppTheme.danger,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: _isLoggingOut
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'تأكيد الخروج',
                                    style: TextStyle(
                                      fontFamily: ProfilePage._fontFamily,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _StatsOpenButton extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final VoidCallback onTap;

  const _StatsOpenButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppTheme.primary,
                      AppTheme.primaryDark,
                    ],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'عرض الإحصائيات',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'اضغط لفتح إحصائيات الطلبات والأرباح والمحفظة',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: AppTheme.textPrimary,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyOrdersOpenButton extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final VoidCallback onTap;

  const _MyOrdersOpenButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF0EA5E9),
                      AppTheme.primaryDark,
                    ],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.assignment_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'طلباتي',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'اضغط لفتح صفحة تتبع حالات الطلبات بالتفصيل',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: AppTheme.textPrimary,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsFilterOption extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  const _StatsFilterOption({
    required this.title,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: AppTheme.surfaceSoft,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: AppTheme.primaryDark,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: AppTheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}