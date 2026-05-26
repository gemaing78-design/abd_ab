import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/Employees_Dialog.dart';

class EmployeesPage extends StatefulWidget {
  const EmployeesPage({super.key});

  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage> {
  final SupabaseClient _sb = Supabase.instance.client;
  final TextEditingController _searchController = TextEditingController();

  List<_EmployeeRecord> _employees = <_EmployeeRecord>[];

  bool _isLoading = true;
  bool _isBusy = false;
  String? _error;
  String _statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadEmployees();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? _ownerUserId() {
    final user = _sb.auth.currentUser;
    final id = user?.id.trim();
    if (id == null || id.isEmpty) return null;
    return id;
  }

  Future<void> _loadEmployees() async {
    final ownerUserId = _ownerUserId();

    if (ownerUserId == null) {
      if (!mounted) return;
      setState(() {
        _employees = <_EmployeeRecord>[];
        _isLoading = false;
        _error = 'يجب تسجيل الدخول أولًا';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final response = await _sb
          .from('account_employees')
          .select('*')
          .eq('owner_user_id', ownerUserId)
          .order('created_at', ascending: false);

      final rows = (response as List)
          .map((e) => _EmployeeRecord.fromMap(Map<String, dynamic>.from(e)))
          .toList();

      if (!mounted) return;
      setState(() {
        _employees = rows;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _employees = <_EmployeeRecord>[];
        _isLoading = false;
        _error = 'فشل تحميل الموظفين: $e';
      });
    }
  }

  Future<void> _openAddEmployeeDialog() async {
    final result = await EmployeesDialog.show(
      context,
      onSaved: () {},
    );

    if (result == true) {
      await _loadEmployees();
    }
  }

  Future<void> _toggleEmployeeStatus(_EmployeeRecord employee) async {
    if (_isBusy) return;

    setState(() => _isBusy = true);

    try {
      await _sb.from('account_employees').update({
        'is_active': !employee.isActive,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', employee.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            employee.isActive
                ? 'تم إيقاف الموظف بنجاح'
                : 'تم تفعيل الموظف بنجاح',
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );

      await _loadEmployees();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
          content: Text(
            'فشل تحديث حالة الموظف: $e',
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _deleteEmployee(_EmployeeRecord employee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text(
            'حذف الموظف',
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: Text(
            'هل أنت متأكد من حذف الموظف:\n${employee.fullName}\n\nبعد الحذف لن يستطيع تسجيل الدخول.',
            style: const TextStyle(
              fontFamily: 'Tajawal',
              height: 1.55,
              fontSize: 12.8,
              fontWeight: FontWeight.w700,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text(
                'إلغاء',
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'حذف',
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;
    if (_isBusy) return;

    setState(() => _isBusy = true);

    try {
      await _sb.from('account_employees').delete().eq('id', employee.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'تم حذف الموظف بنجاح',
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );

      await _loadEmployees();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
          content: Text(
            'فشل حذف الموظف: $e',
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  List<_EmployeeRecord> get _filteredEmployees {
    final q = _searchController.text.trim().toLowerCase();

    return _employees.where((employee) {
      final statusOk = _statusFilter == 'all' ||
          (_statusFilter == 'active' && employee.isActive) ||
          (_statusFilter == 'inactive' && !employee.isActive);

      if (!statusOk) return false;

      if (q.isEmpty) return true;

      final haystack = <String>[
        employee.fullName,
        employee.phone,
        employee.role,
        employee.isActive ? 'نشط' : 'موقوف',
      ].join(' | ').toLowerCase();

      return haystack.contains(q);
    }).toList();
  }

  int get _activeCount =>
      _employees.where((employee) => employee.isActive).length;

  int get _inactiveCount =>
      _employees.where((employee) => !employee.isActive).length;

  String _formatDate(String value) {
    final parsed = DateTime.tryParse(value)?.toLocal();
    if (parsed == null) return '-';

    String two(int n) => n.toString().padLeft(2, '0');

    return '${parsed.year}/${two(parsed.month)}/${two(parsed.day)} - ${two(parsed.hour)}:${two(parsed.minute)}';
  }

  Widget _buildHeaderCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primary,
            colorScheme.primary.withOpacity(0.86),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withOpacity(0.12),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.groups_2_outlined,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إدارة الموظفين',
                      style: TextStyle(
                        fontFamily: 'Tajawal',
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'أضف موظفين يعملون على نفس حسابك حسب الصلاحيات.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Tajawal',
                        color: Colors.white,
                        fontSize: 11.5,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: const [
              _HeaderPermissionChip(
                icon: Icons.shopping_bag_outlined,
                label: 'طلبات',
              ),
              _HeaderPermissionChip(
                icon: Icons.lock_outline_rounded,
                label: 'بدون محفظة',
              ),
              _HeaderPermissionChip(
                icon: Icons.lock_outline_rounded,
                label: 'بدون إحصائيات',
              ),
            ],
          ),
        ],
      ),
    );
  }



  Widget _buildStatsSection(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            title: 'الإجمالي',
            value: _employees.length.toString(),
            icon: Icons.groups_outlined,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCard(
            title: 'نشط',
            value: _activeCount.toString(),
            icon: Icons.verified_user_outlined,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCard(
            title: 'موقوف',
            value: _inactiveCount.toString(),
            icon: Icons.person_off_outlined,
          ),
        ),
      ],
    );
  }



  Widget _buildSearchAndFilters(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.outline.withOpacity(0.08),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.025),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'ابحث باسم الموظف أو رقم الهاتف',
              hintStyle: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 12.5,
                color: theme.textTheme.bodyMedium?.color?.withOpacity(0.50),
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: colorScheme.primary,
                size: 20,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 38,
              ),
              suffixIcon: _searchController.text.trim().isEmpty
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _searchController.clear();
                        if (mounted) setState(() {});
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
              filled: true,
              fillColor: colorScheme.primary.withOpacity(0.035),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: colorScheme.outline.withOpacity(0.12),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: colorScheme.outline.withOpacity(0.12),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: colorScheme.primary,
                  width: 1.1,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _FilterChipButton(
                label: 'الكل',
                selected: _statusFilter == 'all',
                onTap: () => setState(() => _statusFilter = 'all'),
              ),
              const SizedBox(width: 7),
              _FilterChipButton(
                label: 'النشطون',
                selected: _statusFilter == 'active',
                onTap: () => setState(() => _statusFilter = 'active'),
              ),
              const SizedBox(width: 7),
              _FilterChipButton(
                label: 'الموقوفون',
                selected: _statusFilter == 'inactive',
                onTap: () => setState(() => _statusFilter = 'inactive'),
              ),
            ],
          ),
        ],
      ),
    );
  }



  Widget _buildErrorCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.red.shade100,
        ),
      ),
      child: Text(
        _error ?? 'حدث خطأ غير معروف',
        style: TextStyle(
          fontFamily: 'Tajawal',
          color: Colors.red.shade800,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          height: 1.55,
        ),
      ),
    );
  }



  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colorScheme.outline.withOpacity(0.08),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: colorScheme.primary.withOpacity(0.08),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.group_add_outlined,
              size: 30,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'لا يوجد موظفون حاليًا',
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'ابدأ بإضافة أول موظف حتى يقدر يشتغل على نفس الحساب.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 12.5,
              height: 1.55,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).textTheme.bodyMedium?.color?.withOpacity(0.62),
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _openAddEmployeeDialog,
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
            label: const Text(
              'إضافة موظف',
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 11,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      ),
    );
  }



  Widget _buildEmployeeCard(BuildContext context, _EmployeeRecord employee) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final activeColor = employee.isActive
        ? const Color(0xFF059669)
        : const Color(0xFFDC2626);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outline.withOpacity(0.08),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.025),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.badge_outlined,
                  size: 22,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      employee.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontFamily: 'Tajawal',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      employee.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'Tajawal',
                        fontSize: 12.2,
                        fontWeight: FontWeight.w700,
                        color:
                            theme.textTheme.bodyMedium?.color?.withOpacity(0.60),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: activeColor.withOpacity(0.09),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: activeColor.withOpacity(0.14),
                  ),
                ),
                child: Text(
                  employee.isActive ? 'نشط' : 'موقوف',
                  style: TextStyle(
                    fontFamily: 'Tajawal',
                    color: activeColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _InfoBox(
                  title: 'الدور',
                  value: employee.roleLabel,
                  icon: Icons.security_outlined,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoBox(
                  title: 'تاريخ الإضافة',
                  value: _formatDate(employee.createdAt),
                  icon: Icons.calendar_today_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _PermissionPill(
                label: 'الطلبات',
                enabled: employee.canPlaceOrders,
                icon: Icons.shopping_cart_checkout_rounded,
              ),
              _PermissionPill(
                label: 'المحفظة',
                enabled: employee.canViewWallet,
                icon: Icons.account_balance_wallet_outlined,
              ),
              _PermissionPill(
                label: 'الإحصائيات',
                enabled: employee.canViewStats,
                icon: Icons.bar_chart_rounded,
              ),
              _PermissionPill(
                label: 'الموظفين',
                enabled: employee.canManageEmployees,
                icon: Icons.admin_panel_settings_outlined,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colorScheme.primary.withOpacity(0.035),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colorScheme.primary.withOpacity(0.06),
              ),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 16),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'يعمل على نفس الحساب حسب الصلاحيات الحالية.',
                    style: TextStyle(
                      fontFamily: 'Tajawal',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isBusy ? null : () => _toggleEmployeeStatus(employee),
                  icon: Icon(
                    employee.isActive
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 18,
                  ),
                  label: Text(
                    employee.isActive ? 'إيقاف' : 'تفعيل',
                    style: const TextStyle(
                      fontFamily: 'Tajawal',
                      fontSize: 12.8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isBusy ? null : () => _deleteEmployee(employee),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text(
                    'حذف',
                    style: TextStyle(
                      fontFamily: 'Tajawal',
                      fontSize: 12.8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    final filtered = _filteredEmployees;
    final colorScheme = Theme.of(context).colorScheme;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: colorScheme.surface,
          surfaceTintColor: Colors.transparent,
          title: const Text(
            'الموظفون',
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _isLoading ? null : _loadEmployees,
              icon: const Icon(Icons.refresh_rounded, size: 21),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openAddEmployeeDialog,
          icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
          label: const Text(
            'إضافة موظف',
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
          extendedPadding: const EdgeInsets.symmetric(horizontal: 15),
          extendedIconLabelSpacing: 7,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        body: Stack(
          children: [
            RefreshIndicator(
              onRefresh: _loadEmployees,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 86),
                children: [
                  _buildHeaderCard(context),
                  const SizedBox(height: 10),
                  _buildStatsSection(context),
                  const SizedBox(height: 10),
                  _buildSearchAndFilters(context),
                  const SizedBox(height: 10),
                  if (_error != null) _buildErrorCard(),
                  if (_error != null) const SizedBox(height: 10),
                  if (_isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 58),
                      child: Center(
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (_error == null && filtered.isEmpty)
                    _buildEmptyState(context)
                  else
                    ...filtered.map(
                      (employee) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildEmployeeCard(context, employee),
                      ),
                    ),
                ],
              ),
            ),
            if (_isBusy)
              Container(
                color: Colors.black.withOpacity(0.06),
                child: const Center(
                  child: CircularProgressIndicator(),
                ),
              ),
          ],
        ),
      ),
    );
  }


}

class _EmployeeRecord {
  final String id;
  final String ownerUserId;
  final String fullName;
  final String phone;
  final String role;
  final bool isActive;
  final bool canPlaceOrders;
  final bool canViewWallet;
  final bool canViewStats;
  final bool canManageEmployees;
  final String createdAt;
  final String updatedAt;

  const _EmployeeRecord({
    required this.id,
    required this.ownerUserId,
    required this.fullName,
    required this.phone,
    required this.role,
    required this.isActive,
    required this.canPlaceOrders,
    required this.canViewWallet,
    required this.canViewStats,
    required this.canManageEmployees,
    required this.createdAt,
    required this.updatedAt,
  });

  String get roleLabel {
    switch (role.trim().toLowerCase()) {
      case 'employee':
        return 'موظف';
      case 'manager':
        return 'مدير';
      default:
        return role.trim().isEmpty ? 'موظف' : role;
    }
  }

  static bool _boolValue(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = (value ?? '').toString().trim().toLowerCase();
    return text == 'true' || text == '1' || text == 'yes';
  }

  factory _EmployeeRecord.fromMap(Map<String, dynamic> map) {
    return _EmployeeRecord(
      id: (map['id'] ?? '').toString(),
      ownerUserId: (map['owner_user_id'] ?? '').toString(),
      fullName: (map['employee_full_name'] ?? '').toString().trim(),
      phone: (map['phone'] ?? '').toString().trim(),
      role: (map['role'] ?? 'employee').toString(),
      isActive: _boolValue(map['is_active']),
      canPlaceOrders: _boolValue(map['can_place_orders']),
      canViewWallet: _boolValue(map['can_view_wallet']),
      canViewStats: _boolValue(map['can_view_stats']),
      canManageEmployees: _boolValue(map['can_manage_employees']),
      createdAt: (map['created_at'] ?? '').toString(),
      updatedAt: (map['updated_at'] ?? '').toString(),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 10, 9, 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: colorScheme.outline.withOpacity(0.08),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.018),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: colorScheme.primary.withOpacity(0.07),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              icon,
              size: 18,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 17,
              height: 1,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontSize: 11.2,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}


class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primary
                : colorScheme.primary.withOpacity(0.045),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected
                  ? colorScheme.primary
                  : colorScheme.primary.withOpacity(0.07),
            ),
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 12.3,
                color: selected ? Colors.white : colorScheme.primary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _HeaderPermissionChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _HeaderPermissionChip({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withOpacity(0.14),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: Colors.white,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}


class _PermissionPill extends StatelessWidget {
  final String label;
  final bool enabled;
  final IconData icon;

  const _PermissionPill({
    required this.label,
    required this.enabled,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? const Color(0xFF059669)
        : const Color(0xFFDC2626);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color.withOpacity(0.12),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Tajawal',
              color: color,
              fontSize: 11.2,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            enabled ? 'نعم' : 'لا',
            style: TextStyle(
              fontFamily: 'Tajawal',
              color: color,
              fontSize: 11.2,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}


class _InfoBox extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _InfoBox({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: colorScheme.primary.withOpacity(0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.primary.withOpacity(0.06),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: colorScheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 16,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'Tajawal',
                    fontSize: 10.8,
                    fontWeight: FontWeight.w700,
                    color: theme.textTheme.bodyMedium?.color?.withOpacity(0.56),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? '-' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'Tajawal',
                    fontSize: 11.6,
                    fontWeight: FontWeight.w900,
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
