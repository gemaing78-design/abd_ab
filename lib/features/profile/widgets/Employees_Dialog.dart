import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class EmployeesDialog extends StatefulWidget {
  final VoidCallback? onSaved;

  const EmployeesDialog({
    super.key,
    this.onSaved,
  });

  static Future<bool?> show(
    BuildContext context, {
    VoidCallback? onSaved,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EmployeesDialog(onSaved: onSaved),
    );
  }

  @override
  State<EmployeesDialog> createState() => _EmployeesDialogState();
}

class _EmployeesDialogState extends State<EmployeesDialog> {
  final SupabaseClient _sb = Supabase.instance.client;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _isSaving = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  String _ownerName = '';
  String _ownerPhone = '';

  @override
  void initState() {
    super.initState();
    _loadOwnerData();
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _loadOwnerData() async {
    try {
      final user = _sb.auth.currentUser;
      if (user == null) return;

      final response = await _sb
          .from('profiles')
          .select('full_name, phone')
          .eq('id', user.id)
          .maybeSingle();

      if (!mounted || response == null) return;

      setState(() {
        _ownerName = (response['full_name'] ?? '').toString().trim();
        _ownerPhone = (response['phone'] ?? '').toString().trim();
      });
    } catch (_) {}
  }

  String _normalizePhone(String value) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');

    if (digits.startsWith('964') && digits.length >= 12) {
      digits = '0${digits.substring(3)}';
    }

    return digits;
  }

  String? _validateFullName(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'يرجى إدخال الاسم الثلاثي';
    if (text.length < 8) return 'الاسم قصير جدًا';
    if (text.split(' ').where((e) => e.trim().isNotEmpty).length < 3) {
      return 'يرجى إدخال الاسم الثلاثي كاملًا';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final phone = _normalizePhone(value ?? '');
    if (phone.isEmpty) return 'يرجى إدخال رقم الهاتف';
    if (!phone.startsWith('07')) return 'رقم الهاتف يجب أن يبدأ بـ 07';
    if (phone.length != 11) return 'رقم الهاتف يجب أن يكون 11 رقمًا';
    return null;
  }

  String? _validatePassword(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'يرجى إدخال كلمة المرور';
    if (text.length < 6) return 'كلمة المرور يجب أن تكون 6 أحرف أو أكثر';
    return null;
  }

  String? _validateConfirmPassword(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'يرجى تأكيد كلمة المرور';
    if (text != _passwordController.text.trim()) {
      return 'كلمتا المرور غير متطابقتين';
    }
    return null;
  }

  InputDecoration _fieldDecoration({
    required BuildContext context,
    required String label,
    required IconData icon,
    Widget? suffixIcon,
    String? hint,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffixIcon,
      prefixIcon: Icon(
        icon,
        color: colorScheme.primary,
      ),
      filled: true,
      fillColor: colorScheme.surface,
      labelStyle: const TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w700,
      ),
      hintStyle: TextStyle(
        fontFamily: 'Tajawal',
        color: theme.textTheme.bodyMedium?.color?.withOpacity(0.55),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 18,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: colorScheme.outline.withOpacity(0.18),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: colorScheme.outline.withOpacity(0.18),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: colorScheme.primary,
          width: 1.4,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: colorScheme.error,
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: colorScheme.error,
          width: 1.3,
        ),
      ),
    );
  }

  Future<void> _saveEmployee() async {
    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) return;

    final user = _sb.auth.currentUser;
    if (user == null) {
      _showError('يجب تسجيل الدخول أولًا');
      return;
    }

    final fullName = _fullNameController.text.trim();
    final phone = _normalizePhone(_phoneController.text);
    final password = _passwordController.text.trim();

    setState(() => _isSaving = true);

    try {
      final existingEmployee = await _sb
          .from('account_employees')
          .select('id')
          .eq('owner_user_id', user.id)
          .eq('phone', phone)
          .maybeSingle();

      if (existingEmployee != null) {
        _showError('هذا الرقم مسجل مسبقًا كموظف ضمن هذا الحساب');
        return;
      }

      final now = DateTime.now().toIso8601String();

      await _sb.from('account_employees').insert({
        'owner_user_id': user.id,
        'owner_full_name': _ownerName,
        'owner_phone': _ownerPhone,
        'employee_full_name': fullName,
        'phone': phone,
        'password': password,
        'role': 'employee',
        'is_active': true,
        'can_place_orders': true,
        'can_view_wallet': false,
        'can_view_stats': false,
        'can_manage_employees': false,
        'created_at': now,
        'updated_at': now,
      });

      if (!mounted) return;

      widget.onSaved?.call();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'تم إضافة الموظف بنجاح',
            style: const TextStyle(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );

      Navigator.of(context).pop(true);
    } catch (e) {
      _showError('فشل إضافة الموظف: $e');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.red.shade700,
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: 'Tajawal',
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildTopCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primary,
            colorScheme.primary.withOpacity(0.82),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withOpacity(0.16),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.badge_outlined,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إضافة موظف جديد',
                      style: TextStyle(
                        fontFamily: 'Tajawal',
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'الموظف يسجل دخول ويشتغل على نفس الحساب، لكن بدون صلاحية الإحصائيات والمحفظة.',
                      style: TextStyle(
                        fontFamily: 'Tajawal',
                        color: Colors.white,
                        height: 1.6,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: const [
              _EmployeePermissionChip(
                label: 'يسوي طلبات',
                icon: Icons.check_circle_outline_rounded,
                enabled: true,
              ),
              _EmployeePermissionChip(
                label: 'يشوف الإحصائيات',
                icon: Icons.bar_chart_rounded,
                enabled: false,
              ),
              _EmployeePermissionChip(
                label: 'يشوف المحفظة',
                icon: Icons.account_balance_wallet_outlined,
                enabled: false,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerInfoCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colorScheme.outline.withOpacity(0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'الحساب الأساسي',
            style: theme.textTheme.titleMedium?.copyWith(
              fontFamily: 'Tajawal',
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _OwnerInfoBox(
                  title: 'اسم صاحب الحساب',
                  value: _ownerName.isEmpty ? 'غير متوفر حاليًا' : _ownerName,
                  icon: Icons.person_outline_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _OwnerInfoBox(
                  title: 'رقم صاحب الحساب',
                  value: _ownerPhone.isEmpty ? 'غير متوفر حاليًا' : _ownerPhone,
                  icon: Icons.phone_outlined,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colorScheme.outline.withOpacity(0.12),
        ),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            TextFormField(
              controller: _fullNameController,
              textInputAction: TextInputAction.next,
              style: const TextStyle(
                fontFamily: 'Tajawal',
                fontWeight: FontWeight.w700,
              ),
              decoration: _fieldDecoration(
                context: context,
                label: 'الاسم الثلاثي للموظف',
                icon: Icons.badge_outlined,
                hint: 'مثال: علي أحمد محمود',
              ),
              validator: _validateFullName,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
              ],
              style: const TextStyle(
                fontFamily: 'Tajawal',
                fontWeight: FontWeight.w700,
              ),
              decoration: _fieldDecoration(
                context: context,
                label: 'رقم هاتف الموظف',
                icon: Icons.phone_iphone_rounded,
                hint: '07xxxxxxxxx',
              ),
              validator: _validatePhone,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.next,
              style: const TextStyle(
                fontFamily: 'Tajawal',
                fontWeight: FontWeight.w700,
              ),
              decoration: _fieldDecoration(
                context: context,
                label: 'كلمة المرور',
                icon: Icons.lock_outline_rounded,
                hint: '6 أحرف أو أكثر',
                suffixIcon: IconButton(
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
              validator: _validatePassword,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _confirmPasswordController,
              obscureText: _obscureConfirmPassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _isSaving ? null : _saveEmployee(),
              style: const TextStyle(
                fontFamily: 'Tajawal',
                fontWeight: FontWeight.w700,
              ),
              decoration: _fieldDecoration(
                context: context,
                label: 'تأكيد كلمة المرور',
                icon: Icons.verified_user_outlined,
                hint: 'أعد كتابة كلمة المرور',
                suffixIcon: IconButton(
                  onPressed: () {
                    setState(() {
                      _obscureConfirmPassword = !_obscureConfirmPassword;
                    });
                  },
                  icon: Icon(
                    _obscureConfirmPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
              validator: _validateConfirmPassword,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotesCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colorScheme.primary.withOpacity(0.14),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'بعد إضافة الموظف، ينحفظ ضمن نفس حسابك حتى يكدر يسجل دخول ويضيف طلبات، لكن بدون صلاحية الوصول إلى الإحصائيات أو المحفظة.',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: 'Tajawal',
                fontWeight: FontWeight.w700,
                height: 1.8,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              side: BorderSide(
                color: colorScheme.outline.withOpacity(0.25),
              ),
            ),
            child: const Text(
              'إلغاء',
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: ElevatedButton.icon(
            onPressed: _isSaving ? null : _saveEmployee,
            style: ElevatedButton.styleFrom(
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
            ),
            icon: _isSaving
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        colorScheme.onPrimary,
                      ),
                    ),
                  )
                : const Icon(Icons.person_add_alt_1_rounded),
            label: Text(
              _isSaving ? 'جارٍ الحفظ...' : 'حفظ الموظف',
              style: const TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        backgroundColor: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: 640,
          ),
          decoration: BoxDecoration(
            color: theme.scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 24,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTopCard(context),
                  const SizedBox(height: 16),
                  _buildOwnerInfoCard(context),
                  const SizedBox(height: 16),
                  _buildFormCard(context),
                  const SizedBox(height: 16),
                  _buildNotesCard(context),
                  const SizedBox(height: 18),
                  _buildActions(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmployeePermissionChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool enabled;

  const _EmployeePermissionChip({
    required this.label,
    required this.icon,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: enabled
            ? Colors.white.withOpacity(0.16)
            : Colors.white.withOpacity(0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withOpacity(0.16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 18,
            color: Colors.white,
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Tajawal',
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _OwnerInfoBox extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _OwnerInfoBox({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.primary.withOpacity(0.05),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.primary.withOpacity(0.10),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colorScheme.primary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              icon,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'Tajawal',
                    fontWeight: FontWeight.w700,
                    color: theme.textTheme.bodyMedium?.color?.withOpacity(0.65),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'Tajawal',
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