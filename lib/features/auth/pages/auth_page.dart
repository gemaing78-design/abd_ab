import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import 'otp_verify_page.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage>
    with SingleTickerProviderStateMixin {
  final _loginFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();

  final _loginPhoneController = TextEditingController();
  final _loginPasswordController = TextEditingController();

  final _registerFullNameController = TextEditingController();
  final _registerUsernameController = TextEditingController();
  final _registerPhoneController = TextEditingController();
  final _registerPasswordController = TextEditingController();
  final _registerConfirmPasswordController = TextEditingController();

  late final TabController _tabController;

  String _loginCountryCode = '+964';
  String _registerCountryCode = '+964';

  DateTime? _birthDate;

  bool _isSubmittingLogin = false;
  bool _isSubmittingRegister = false;

  bool _acceptPolicies = false;

  bool _obscureLoginPassword = true;
  bool _obscureRegisterPassword = true;
  bool _obscureRegisterConfirmPassword = true;

  final List<_CountryPhoneCode> _countryCodes = const [
    _CountryPhoneCode(name: 'العراق', dialCode: '+964', flag: '🇮🇶'),
    _CountryPhoneCode(name: 'السعودية', dialCode: '+966', flag: '🇸🇦'),
    _CountryPhoneCode(name: 'الإمارات', dialCode: '+971', flag: '🇦🇪'),
    _CountryPhoneCode(name: 'الكويت', dialCode: '+965', flag: '🇰🇼'),
    _CountryPhoneCode(name: 'قطر', dialCode: '+974', flag: '🇶🇦'),
    _CountryPhoneCode(name: 'البحرين', dialCode: '+973', flag: '🇧🇭'),
    _CountryPhoneCode(name: 'عُمان', dialCode: '+968', flag: '🇴🇲'),
    _CountryPhoneCode(name: 'الأردن', dialCode: '+962', flag: '🇯🇴'),
    _CountryPhoneCode(name: 'سوريا', dialCode: '+963', flag: '🇸🇾'),
    _CountryPhoneCode(name: 'لبنان', dialCode: '+961', flag: '🇱🇧'),
    _CountryPhoneCode(name: 'مصر', dialCode: '+20', flag: '🇪🇬'),
    _CountryPhoneCode(name: 'تركيا', dialCode: '+90', flag: '🇹🇷'),
    _CountryPhoneCode(name: 'ألمانيا', dialCode: '+49', flag: '🇩🇪'),
    _CountryPhoneCode(name: 'فرنسا', dialCode: '+33', flag: '🇫🇷'),
    _CountryPhoneCode(name: 'بريطانيا', dialCode: '+44', flag: '🇬🇧'),
    _CountryPhoneCode(name: 'أمريكا', dialCode: '+1', flag: '🇺🇸'),
  ];

  bool get _isLoginTab => _tabController.index == 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _loginPhoneController.dispose();
    _loginPasswordController.dispose();
    _registerFullNameController.dispose();
    _registerUsernameController.dispose();
    _registerPhoneController.dispose();
    _registerPasswordController.dispose();
    _registerConfirmPasswordController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          textAlign: TextAlign.right,
        ),
        backgroundColor: const Color(0xFFD92D20),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          textAlign: TextAlign.right,
        ),
        backgroundColor: const Color(0xFF12B76A),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  bool _containsAny(String source, List<String> values) {
    for (final value in values) {
      if (source.contains(value)) return true;
    }
    return false;
  }

  String _translateAuthError(
    Object error, {
    required bool isLogin,
  }) {
    final raw = error.toString().trim();
    final message = raw.toLowerCase();

    // أخطاء تسجيل الدخول
    if (_containsAny(message, [
      'invalid login credentials',
      'invalid credentials',
      'invalid email or password',
      'email not confirmed',
      'wrong password',
      'invalid password',
      'password is incorrect',
      'password mismatch',
    ])) {
      return 'رقم الهاتف أو كلمة المرور غير صحيحة';
    }

    // حساب غير موجود
    if (_containsAny(message, [
      'user not found',
      'account not found',
      'profile not found',
      'no user found',
    ])) {
      return 'هذا الحساب غير موجود';
    }

    // مستخدم/هاتف/يوزر مكرر
    if (_containsAny(message, [
      'user already registered',
      'already registered',
      'already exists',
      'user already exists',
      'phone number already registered',
      'duplicate key value violates unique constraint',
      'duplicate key',
      'unique constraint',
    ])) {
      if (_containsAny(message, [
        'username',
        'user_name',
        'profiles_username_key',
        'users_username_key',
        'username_key',
      ])) {
        return 'اسم المستخدم مسجل بالفعل';
      }

      if (_containsAny(message, [
        'phone',
        'mobile',
        'phone_key',
        'mobile_key',
        'profiles_phone_key',
        'users_phone_key',
      ])) {
        return 'رقم الهاتف مسجل بالفعل';
      }

      return 'هذا الحساب مسجل بالفعل';
    }

    // OTP
    if (_containsAny(message, [
      'otp',
      'token',
      'code',
      'verification',
    ])) {
      if (_containsAny(message, [
        'expired',
        'has expired',
        'token expired',
      ])) {
        return 'انتهت صلاحية رمز التحقق';
      }

      if (_containsAny(message, [
        'invalid',
        'incorrect',
        'not valid',
      ])) {
        return 'رمز التحقق غير صحيح';
      }
    }

    // كلمة مرور ضعيفة
    if (_containsAny(message, [
      'weak password',
      'password should be at least',
      'password is too short',
      'password must be at least',
    ])) {
      return 'كلمة المرور ضعيفة أو قصيرة جدا';
    }

    // اسم مستخدم غير صالح
    if (_containsAny(message, [
      'invalid username',
      'username is invalid',
      'username format',
    ])) {
      return 'اسم المستخدم غير صالح';
    }

    // رقم هاتف غير صالح
    if (_containsAny(message, [
      'invalid phone',
      'invalid phone number',
      'phone number is invalid',
      'phone format',
    ])) {
      return 'رقم الهاتف غير صحيح';
    }

    // انترنت / اتصال
    if (_containsAny(message, [
      'socketexception',
      'failed host lookup',
      'connection closed',
      'network is unreachable',
      'network request failed',
      'clientexception',
      'connection error',
      'network error',
      'timed out',
      'timeout',
    ])) {
      return 'تعذر الاتصال بالانترنت. تحقق من الشبكة وحاول مرة أخرى';
    }

    // كثرة محاولات
    if (_containsAny(message, [
      'too many requests',
      'rate limit',
      'over request rate limit',
    ])) {
      return 'تمت المحاولة عدة مرات. انتظر قليلا ثم حاول مرة أخرى';
    }

    // صلاحيات
    if (_containsAny(message, [
      'permission denied',
      'not allowed',
      'forbidden',
      'unauthorized',
      'jwt',
      'rls',
      'row-level security',
    ])) {
      return 'لا تملك صلاحية تنفيذ هذا الإجراء';
    }

    // قواعد بيانات
    if (_containsAny(message, [
      'database error',
      'postgres',
      'postgrest',
      'unexpected_failure',
      'server error',
      'internal server error',
      '500',
    ])) {
      return isLogin
          ? 'حدث خلل أثناء تسجيل الدخول. حاول مرة أخرى'
          : 'حدث خلل أثناء إنشاء الحساب. حاول مرة أخرى';
    }

    // fallback
    return isLogin
        ? 'تعذر تسجيل الدخول. تحقق من البيانات وحاول مرة أخرى'
        : 'تعذر إنشاء الحساب. تحقق من البيانات وحاول مرة أخرى';
  }

  String? _validateFullName(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'يرجى إدخال الاسم الثلاثي';
    final parts =
        text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.length < 3) return 'يرجى إدخال الاسم الثلاثي بالكامل';
    return null;
  }

  String? _validateUsername(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'يرجى إدخال اسم المستخدم';
    if (text.length < 4) return 'اسم المستخدم قصير جداً';
    if (!RegExp(r'^[a-zA-Z0-9_.]+$').hasMatch(text)) {
      return 'اسم المستخدم يجب أن يحتوي أحرف إنكليزية أو أرقام أو _ أو .';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'يرجى إدخال رقم الهاتف';

    final normalized = text.replaceAll(' ', '');
    if (!RegExp(r'^\d+$').hasMatch(normalized)) {
      return 'رقم الهاتف يجب أن يحتوي أرقام فقط';
    }

    if (normalized.length < 7 || normalized.length > 15) {
      return 'رقم الهاتف غير صحيح';
    }

    return null;
  }

  String? _validatePassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) return 'يرجى إدخال كلمة المرور';
    if (text.length < 6) return 'كلمة المرور يجب أن تكون 6 أحرف على الأقل';
    return null;
  }

  String? _validateConfirmPassword(String? value) {
    if ((value ?? '').isEmpty) return 'يرجى إعادة كلمة المرور';
    if (value != _registerPasswordController.text) {
      return 'كلمتا المرور غير متطابقتين';
    }
    return null;
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(1950),
      lastDate: DateTime(now.year - 10, now.month, now.day),
      helpText: 'اختر تاريخ الميلاد',
      cancelText: 'إلغاء',
      confirmText: 'تأكيد',
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );

    if (picked != null) {
      setState(() => _birthDate = picked);
    }
  }

  String _formatBirthDate(DateTime? date) {
    if (date == null) return 'اختر تاريخ الميلاد';
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    final y = date.year.toString();
    return '$y/$m/$d';
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    if (!_loginFormKey.currentState!.validate()) return;

    setState(() => _isSubmittingLogin = true);

    try {
      final phone = AuthService.instance.normalizePhone(
        dialCode: _loginCountryCode,
        rawPhone: _loginPhoneController.text,
      );

      await AuthService.instance.loginWithPassword(
        phone: phone,
        password: _loginPasswordController.text.trim(),
      );

      if (!mounted) return;
      _showSuccess('تم تسجيل الدخول بنجاح');
    } catch (e) {
      _showError(_translateAuthError(e, isLogin: true));
    } finally {
      if (mounted) {
        setState(() => _isSubmittingLogin = false);
      }
    }
  }

  Future<void> _submitRegister() async {
    FocusScope.of(context).unfocus();
    if (!_registerFormKey.currentState!.validate()) return;

    if (_birthDate == null) {
      _showError('يرجى اختيار تاريخ الميلاد');
      return;
    }

    if (!_acceptPolicies) {
      _showError('يجب الموافقة على الشروط والسياسات');
      return;
    }

    setState(() => _isSubmittingRegister = true);

    try {
      final phone = AuthService.instance.normalizePhone(
        dialCode: _registerCountryCode,
        rawPhone: _registerPhoneController.text,
      );

      final payload = await AuthService.instance.register(
        fullName: _registerFullNameController.text.trim(),
        username: _registerUsernameController.text.trim(),
        phone: phone,
        birthDate: _birthDate!,
        password: _registerPasswordController.text,
      );

      if (!mounted) return;

      final verified = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => OtpVerifyPage(payload: payload),
        ),
      );

      if (!mounted) return;

      if (verified == true) {
        _showSuccess('تم تأكيد إنشاء الحساب. سجل دخولك الآن.');
        _clearRegisterFields();
        _tabController.animateTo(0);
      }
    } catch (e) {
      _showError(_translateAuthError(e, isLogin: false));
    } finally {
      if (mounted) {
        setState(() => _isSubmittingRegister = false);
      }
    }
  }

  void _clearRegisterFields() {
    _registerFullNameController.clear();
    _registerUsernameController.clear();
    _registerPhoneController.clear();
    _registerPasswordController.clear();
    _registerConfirmPasswordController.clear();
    setState(() {
      _birthDate = null;
      _acceptPolicies = false;
      _obscureRegisterPassword = true;
      _obscureRegisterConfirmPassword = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xFFF7F8FC),
                Color(0xFFF4F6FB),
                Color(0xFFF9FAFB),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxWidth =
                    constraints.maxWidth > 470 ? 470.0 : constraints.maxWidth;

                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    bottomInset > 0 ? bottomInset + 18 : 18,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.96),
                          borderRadius: BorderRadius.circular(32),
                          border: Border.all(
                            color: const Color(0xFFE7ECF3),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: primary.withOpacity(0.08),
                              blurRadius: 34,
                              offset: const Offset(0, 18),
                            ),
                            const BoxShadow(
                              color: Color(0x0A000000),
                              blurRadius: 14,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _TopIntro(primary: primary),
                            const SizedBox(height: 22),
                            Container(
                              height: 52,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2F4F7),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: TabBar(
                                controller: _tabController,
                                dividerColor: Colors.transparent,
                                indicatorSize: TabBarIndicatorSize.tab,
                                splashBorderRadius: BorderRadius.circular(14),
                                indicator: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x12000000),
                                      blurRadius: 12,
                                      offset: Offset(0, 4),
                                    ),
                                  ],
                                ),
                                labelColor: primary,
                                unselectedLabelColor: const Color(0xFF667085),
                                labelStyle: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                ),
                                tabs: const [
                                  Tab(text: 'تسجيل الدخول'),
                                  Tab(text: 'إنشاء حساب'),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 260),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) {
                                return FadeTransition(
                                  opacity: animation,
                                  child: SizeTransition(
                                    sizeFactor: animation,
                                    axisAlignment: -1,
                                    child: child,
                                  ),
                                );
                              },
                              child: _isLoginTab
                                  ? _buildLoginSection(theme)
                                  : _buildRegisterSection(theme),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginSection(ThemeData theme) {
    return Form(
      key: _loginFormKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        key: const ValueKey('login_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _MiniHeader(
            title: 'تسجيل الدخول',
            subtitle: 'أدخل بيانات حسابك للمتابعة',
          ),
          const SizedBox(height: 18),
          const _SectionLabel(title: 'رقم الهاتف'),
          const SizedBox(height: 8),
          _PhoneInputRow(
            countryCodes: _countryCodes,
            selectedCode: _loginCountryCode,
            onChanged: (value) => setState(() => _loginCountryCode = value),
            controller: _loginPhoneController,
            validator: _validatePhone,
          ),
          const SizedBox(height: 14),
          const _SectionLabel(title: 'كلمة المرور'),
          const SizedBox(height: 8),
          _AuthTextField(
            controller: _loginPasswordController,
            hintText: 'اكتب كلمة المرور',
            prefixIcon: Icons.lock_outline_rounded,
            validator: _validatePassword,
            obscureText: _obscureLoginPassword,
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  _obscureLoginPassword = !_obscureLoginPassword;
                });
              },
              icon: Icon(
                _obscureLoginPassword
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                color: const Color(0xFF667085),
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: _isSubmittingLogin ? null : _submitLogin,
              icon: _isSubmittingLogin
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.login_rounded, size: 20),
              label: Text(
                _isSubmittingLogin ? 'جاري تسجيل الدخول...' : 'تسجيل الدخول',
              ),
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterSection(ThemeData theme) {
    return Form(
      key: _registerFormKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        key: const ValueKey('register_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _MiniHeader(
            title: 'إنشاء حساب جديد',
            subtitle: 'أكمل البيانات التالية لبدء استخدام التطبيق',
          ),
          const SizedBox(height: 18),
          const _SectionLabel(title: 'الاسم الكامل'),
          const SizedBox(height: 8),
          _AuthTextField(
            controller: _registerFullNameController,
            hintText: 'اكتب الاسم الكامل',
            prefixIcon: Icons.badge_outlined,
            validator: _validateFullName,
            keyboardType: TextInputType.name,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'[\u0600-\u06FFa-zA-Z\s]'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _SectionLabel(title: 'اسم المستخدم'),
          const SizedBox(height: 8),
          _AuthTextField(
            controller: _registerUsernameController,
            hintText: 'اكتب اسم المستخدم',
            prefixIcon: Icons.alternate_email_rounded,
            validator: _validateUsername,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.text,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'[a-zA-Z0-9_.]'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _SectionLabel(title: 'رقم الهاتف'),
          const SizedBox(height: 8),
          _PhoneInputRow(
            countryCodes: _countryCodes,
            selectedCode: _registerCountryCode,
            onChanged: (value) =>
                setState(() => _registerCountryCode = value),
            controller: _registerPhoneController,
            validator: _validatePhone,
          ),
          const SizedBox(height: 14),
          const _SectionLabel(title: 'تاريخ الميلاد'),
          const SizedBox(height: 8),
          _DatePickerField(
            value: _formatBirthDate(_birthDate),
            onTap: _pickBirthDate,
          ),
          const SizedBox(height: 14),
          const _SectionLabel(title: 'كلمة المرور'),
          const SizedBox(height: 8),
          _AuthTextField(
            controller: _registerPasswordController,
            hintText: 'اكتب كلمة المرور',
            prefixIcon: Icons.lock_outline_rounded,
            validator: _validatePassword,
            obscureText: _obscureRegisterPassword,
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  _obscureRegisterPassword = !_obscureRegisterPassword;
                });
              },
              icon: Icon(
                _obscureRegisterPassword
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                color: const Color(0xFF667085),
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: 14),
          const _SectionLabel(title: 'تأكيد كلمة المرور'),
          const SizedBox(height: 8),
          _AuthTextField(
            controller: _registerConfirmPasswordController,
            hintText: 'أعد كتابة كلمة المرور',
            prefixIcon: Icons.lock_reset_rounded,
            validator: _validateConfirmPassword,
            obscureText: _obscureRegisterConfirmPassword,
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  _obscureRegisterConfirmPassword =
                      !_obscureRegisterConfirmPassword;
                });
              },
              icon: Icon(
                _obscureRegisterConfirmPassword
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                color: const Color(0xFF667085),
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE4E7EC)),
            ),
            child: Row(
              children: [
                Checkbox(
                  value: _acceptPolicies,
                  activeColor: theme.colorScheme.primary,
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                  onChanged: (value) {
                    setState(() => _acceptPolicies = value ?? false);
                  },
                ),
                const SizedBox(width: 4),
                const Expanded(
                  child: Text(
                    'أوافق على الشروط والأحكام وسياسة الخصوصية',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF344054),
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: _isSubmittingRegister ? null : _submitRegister,
              icon: _isSubmittingRegister
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.person_add_alt_1_rounded, size: 20),
              label: Text(
                _isSubmittingRegister ? 'جاري إنشاء الحساب...' : 'إنشاء الحساب',
              ),
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopIntro extends StatelessWidget {
  final Color primary;

  const _TopIntro({required this.primary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Container(
          width: 140,
          height: 140,
          alignment: Alignment.center,
          child: Image.asset(
            'assets/logo/rizq_icon.png',
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'الدخول إلى حسابك أو إنشاء حساب جديد',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
            color: const Color(0xFF101828),
            fontSize: 22,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'واجهة مرتبة وسهلة للوصول السريع إلى حسابك',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: const Color(0xFF667085),
            height: 1.65,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _MiniHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _MiniHeader({
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          textAlign: TextAlign.right,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w900,
                color: const Color(0xFF101828),
                fontSize: 18,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          textAlign: TextAlign.right,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: const Color(0xFF667085),
                height: 1.55,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String title;

  const _SectionLabel({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      textAlign: TextAlign.right,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w900,
            fontSize: 13.5,
            color: const Color(0xFF101828),
          ),
    );
  }
}

class _AuthTextField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final IconData prefixIcon;
  final String? Function(String?)? validator;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextDirection? textDirection;

  const _AuthTextField({
    required this.controller,
    required this.hintText,
    required this.prefixIcon,
    required this.validator,
    this.obscureText = false,
    this.suffixIcon,
    this.keyboardType,
    this.inputFormatters,
    this.textDirection,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      validator: validator,
      obscureText: obscureText,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      textAlign: TextAlign.right,
      textDirection: textDirection,
      style: const TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        color: Color(0xFF101828),
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(
          color: Color(0xFF98A2B3),
          fontWeight: FontWeight.w500,
          fontSize: 13.5,
        ),
        prefixIcon: Icon(
          prefixIcon,
          color: const Color(0xFF667085),
          size: 20,
        ),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE4E7EC)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: Color(0xFF3B82F6),
            width: 1.3,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: Color(0xFFD92D20),
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: Color(0xFFD92D20),
            width: 1.3,
          ),
        ),
      ),
    );
  }
}

class _PhoneInputRow extends StatelessWidget {
  final List<_CountryPhoneCode> countryCodes;
  final String selectedCode;
  final ValueChanged<String> onChanged;
  final TextEditingController controller;
  final String? Function(String?)? validator;

  const _PhoneInputRow({
    required this.countryCodes,
    required this.selectedCode,
    required this.onChanged,
    required this.controller,
    required this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: TextFormField(
            controller: controller,
            validator: validator,
            keyboardType: TextInputType.phone,
            textAlign: TextAlign.left,
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF101828),
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9]')),
            ],
            decoration: InputDecoration(
              hintText: 'اكتب رقم الهاتف',
              hintStyle: const TextStyle(
                color: Color(0xFF98A2B3),
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
              prefixIcon: const Icon(
                Icons.phone_iphone_rounded,
                color: Color(0xFF667085),
                size: 20,
              ),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFE4E7EC)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFF3B82F6),
                  width: 1.3,
                ),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFFD92D20),
                ),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Color(0xFFD92D20),
                  width: 1.3,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE4E7EC)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selectedCode,
                isExpanded: true,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xFF667085),
                  size: 20,
                ),
                items: countryCodes.map((country) {
                  return DropdownMenuItem<String>(
                    value: country.dialCode,
                    child: Text(
                      '${country.flag} ${country.dialCode}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: Color(0xFF101828),
                      ),
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) onChanged(value);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DatePickerField extends StatelessWidget {
  final String value;
  final VoidCallback onTap;

  const _DatePickerField({
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = value != 'اختر تاريخ الميلاد';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE4E7EC)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.calendar_month_rounded,
              color: Color(0xFF667085),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: hasValue
                      ? const Color(0xFF101828)
                      : const Color(0xFF98A2B3),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountryPhoneCode {
  final String name;
  final String dialCode;
  final String flag;

  const _CountryPhoneCode({
    required this.name,
    required this.dialCode,
    required this.flag,
  });
}