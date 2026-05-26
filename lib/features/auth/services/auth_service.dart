import 'package:supabase_flutter/supabase_flutter.dart';

enum AuthOtpStage {
  signupVerification,
  mfaEnrollment,
  mfaLoginChallenge,
}

class OtpSessionPayload {
  final String phone;
  final AuthOtpStage stage;
  final String? factorId;
  final String? challengeId;

  const OtpSessionPayload({
    required this.phone,
    required this.stage,
    this.factorId,
    this.challengeId,
  });

  OtpSessionPayload copyWith({
    String? phone,
    AuthOtpStage? stage,
    String? factorId,
    String? challengeId,
  }) {
    return OtpSessionPayload(
      phone: phone ?? this.phone,
      stage: stage ?? this.stage,
      factorId: factorId ?? this.factorId,
      challengeId: challengeId ?? this.challengeId,
    );
  }
}

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const String _loginOtpChallengeMarker = 'sms_login_otp';

  SupabaseClient get _sb => Supabase.instance.client;

  String normalizePhone({
    required String dialCode,
    required String rawPhone,
  }) {
    var phone = rawPhone.trim().replaceAll(' ', '');

    if (phone.startsWith('0')) {
      phone = phone.substring(1);
    }

    if (phone.startsWith('+')) {
      phone = phone.substring(1);
    }

    return '${dialCode.replaceAll('+', '')}$phone';
  }

  String toE164(String phone) {
    final normalized = phone.trim().replaceAll(' ', '');
    if (normalized.startsWith('+')) return normalized;
    return '+$normalized';
  }

  String _readString(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  String _firstNonEmpty(List<dynamic> values, {String fallback = ''}) {
    for (final value in values) {
      final text = _readString(value);
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  String _normalizeStoredPhone(String phone) {
    var value = phone.trim().replaceAll(' ', '');
    if (value.startsWith('+')) {
      value = value.substring(1);
    }
    return value;
  }

  String _normalizeEmployeePhoneLookup(String phone) {
    var digits = phone.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';

    if (digits.startsWith('964') && digits.length >= 12) {
      digits = '0${digits.substring(3)}';
    } else if (digits.length == 10 && digits.startsWith('7')) {
      digits = '0$digits';
    }

    return digits;
  }

  List<String> _candidateEmployeePhones(String phone) {
    final candidates = <String>{};

    final normalized = _normalizeEmployeePhoneLookup(phone);
    if (normalized.isNotEmpty) {
      candidates.add(normalized);
    }

    final digits = phone.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isNotEmpty) {
      candidates.add(digits);
    }

    if (digits.startsWith('964') && digits.length >= 12) {
      candidates.add('0${digits.substring(3)}');
    }

    if (digits.length == 10 && digits.startsWith('7')) {
      candidates.add('0$digits');
    }

    if (digits.length == 11 && digits.startsWith('07')) {
      candidates.add(digits);
      candidates.add('964${digits.substring(1)}');
    }

    return candidates.where((e) => e.trim().isNotEmpty).toList(growable: false);
  }

  Future<void> _clearCurrentSessionSilently() async {
    try {
      await _sb.auth.signOut();
    } catch (_) {
      try {
        await _sb.auth.signOut(scope: SignOutScope.global);
      } catch (_) {}
    }
  }

  bool _readBool(dynamic value, {bool fallback = false}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = _readString(value).toLowerCase();
    if (text.isEmpty) return fallback;
    return text == 'true' || text == '1' || text == 'yes';
  }

  Future<String> _readWalletCurrency() async {
    try {
      final row = await _sb
          .from('wallet_settings')
          .select('currency')
          .limit(1)
          .maybeSingle();

      final currency = _readString(row?['currency'], fallback: 'IQD');
      return currency.isEmpty ? 'IQD' : currency;
    } catch (_) {
      return 'IQD';
    }
  }

  Future<void> _ensureProfileAndWalletForCurrentUser() async {
    final user = _sb.auth.currentUser;
    if (user == null) return;

    final meta = user.userMetadata ?? <String, dynamic>{};

    final userId = user.id;
    final rawPhone = _firstNonEmpty([
      meta['phone'],
      user.phone,
    ]);
    final phone = _normalizeStoredPhone(rawPhone);

    final fullName = _firstNonEmpty(
      [
        meta['full_name'],
        meta['name'],
        meta['display_name'],
        phone,
      ],
      fallback: 'مستخدم جديد',
    );

    final username = _firstNonEmpty([
      meta['username'],
    ]);

    final currency = await _readWalletCurrency();

    await _ensureProfileRow(
      userId: userId,
      fullName: fullName,
      username: username,
      phone: phone,
    );

    await _ensureWalletRow(
      userId: userId,
      fullName: fullName,
      username: username,
      currency: currency,
    );
  }

  Future<void> _ensureProfileRow({
    required String userId,
    required String fullName,
    required String username,
    required String phone,
  }) async {
    try {
      final existing = await _sb
          .from('profiles')
          .select('id, full_name, username, phone')
          .eq('id', userId)
          .maybeSingle();

      if (existing == null) {
        await _sb.from('profiles').insert({
          'id': userId,
          'full_name': fullName,
          'username': username,
          'phone': phone,
        });
        return;
      }

      final updates = <String, dynamic>{};

      final existingFullName = _readString(existing['full_name']);
      final existingUsername = _readString(existing['username']);
      final existingPhone = _readString(existing['phone']);

      if (fullName.isNotEmpty && fullName != existingFullName) {
        updates['full_name'] = fullName;
      }

      if (username.isNotEmpty && username != existingUsername) {
        updates['username'] = username;
      }

      if (phone.isNotEmpty && phone != existingPhone) {
        updates['phone'] = phone;
      }

      if (updates.isNotEmpty) {
        await _sb.from('profiles').update(updates).eq('id', userId);
      }
    } catch (_) {
      // لا نكسر عملية الدخول/التسجيل إذا كانت صلاحيات profiles غير مضبوطة بعد.
    }
  }

  Future<void> _ensureWalletRow({
    required String userId,
    required String fullName,
    required String username,
    required String currency,
  }) async {
    try {
      final existing = await _sb
          .from('wallet_accounts')
          .select(
            'user_id, full_name, username, currency, balance, '
            'available_balance, pending_balance, locked_balance, total_earned',
          )
          .eq('user_id', userId)
          .maybeSingle();

      if (existing == null) {
        await _sb.from('wallet_accounts').insert({
          'user_id': userId,
          'full_name': fullName,
          'username': username,
          'balance': 0,
          'available_balance': 0,
          'pending_balance': 0,
          'locked_balance': 0,
          'total_earned': 0,
          'currency': currency,
          'created_at': DateTime.now().toIso8601String(),
        });
        return;
      }

      final updates = <String, dynamic>{};

      final existingFullName = _readString(existing['full_name']);
      final existingUsername = _readString(existing['username']);
      final existingCurrency = _readString(existing['currency']);

      if (fullName.isNotEmpty && fullName != existingFullName) {
        updates['full_name'] = fullName;
      }

      if (username.isNotEmpty && username != existingUsername) {
        updates['username'] = username;
      }

      if (existingCurrency.isEmpty && currency.isNotEmpty) {
        updates['currency'] = currency;
      }

      if (updates.isNotEmpty) {
        await _sb.from('wallet_accounts').update(updates).eq('user_id', userId);
      }
    } catch (_) {
      // لا نكسر عملية الدخول/التسجيل إذا كانت صلاحيات wallet_accounts غير مضبوطة بعد.
    }
  }

  Future<Map<String, dynamic>?> _findEmployeeLoginRow({
    required String phone,
    required String password,
  }) async {
    final normalizedPassword = password.trim();
    final candidatePhones = _candidateEmployeePhones(phone);

    if (candidatePhones.isEmpty || normalizedPassword.isEmpty) {
      return null;
    }

    try {
      for (final candidatePhone in candidatePhones) {
        final response = await _sb
            .from('account_employees')
            .select(
              'id, owner_user_id, owner_full_name, owner_phone, '
              'employee_full_name, phone, password, role, is_active, '
              'can_place_orders, can_view_wallet, can_view_stats, '
              'can_manage_employees',
            )
            .eq('phone', candidatePhone)
            .eq('is_active', true);

        final rows = (response as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        for (final row in rows) {
          final storedPassword = _readString(row['password']);
          if (storedPassword != normalizedPassword) continue;

          row.remove('password');
          return row;
        }
      }

      return null;
    } catch (e) {
      throw Exception('تعذر التحقق من حساب الموظف: $e');
    }
  }

  Future<Map<String, dynamic>?> _loadOwnerProfileRow(String ownerUserId) async {
    if (ownerUserId.trim().isEmpty) return null;

    try {
      final row = await _sb
          .from('profiles')
          .select('id, full_name, username, phone, email')
          .eq('id', ownerUserId)
          .maybeSingle();

      if (row == null) return null;
      return Map<String, dynamic>.from(row as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loginAsEmployee({
    required Map<String, dynamic> employeeRow,
    required String phone,
  }) async {
    await _clearCurrentSessionSilently();

    try {
      await _sb.auth.signInAnonymously();
    } catch (e) {
      throw Exception(
        'فشل إنشاء جلسة الموظف. تأكد من تفعيل Anonymous Sign-Ins في Supabase Auth. التفاصيل: $e',
      );
    }

    final ownerUserId = _readString(employeeRow['owner_user_id']);
    final ownerProfile = await _loadOwnerProfileRow(ownerUserId);

    final employeePhone = _firstNonEmpty([
      employeeRow['phone'],
      _normalizeEmployeePhoneLookup(phone),
    ]);

    final metadata = <String, dynamic>{
      'account_role': 'employee',
      'role': _firstNonEmpty([employeeRow['role']], fallback: 'employee'),
      'employee_id': _readString(employeeRow['id']),
      'employee_full_name': _readString(employeeRow['employee_full_name']),
      'full_name': _firstNonEmpty([
        employeeRow['employee_full_name'],
        employeeRow['full_name'],
        employeePhone,
      ]),
      'name': _firstNonEmpty([
        employeeRow['employee_full_name'],
        employeePhone,
      ]),
      'phone': employeePhone,
      'owner_user_id': ownerUserId,
      'owner_full_name': _firstNonEmpty([
        employeeRow['owner_full_name'],
        ownerProfile?['full_name'],
      ]),
      'owner_phone': _firstNonEmpty([
        employeeRow['owner_phone'],
        ownerProfile?['phone'],
      ]),
      'owner_username': _readString(ownerProfile?['username']),
      'owner_email': _readString(ownerProfile?['email']),
      'can_place_orders':
          _readBool(employeeRow['can_place_orders'], fallback: true),
      'can_view_wallet': _readBool(employeeRow['can_view_wallet']),
      'can_view_stats': _readBool(employeeRow['can_view_stats']),
      'can_manage_employees': _readBool(employeeRow['can_manage_employees']),
      'is_employee_account': true,
    };

    try {
      await _sb.auth.updateUser(
        UserAttributes(
          data: metadata,
        ),
      );
    } catch (_) {
      // نبقي جلسة الموظف شغالة حتى لو تعذر تحديث الميتاداتا.
    }
  }

  Future<OtpSessionPayload> register({
    required String fullName,
    required String username,
    required String phone,
    required DateTime birthDate,
    required String password,
  }) async {
    final e164Phone = toE164(phone);

    await _sb.auth.signUp(
      phone: e164Phone,
      password: password,
      channel: OtpChannel.sms,
      data: {
        'full_name': fullName,
        'username': username,
        'birth_date': birthDate.toIso8601String().split('T').first,
      },
    );

    return OtpSessionPayload(
      phone: e164Phone,
      stage: AuthOtpStage.signupVerification,
    );
  }

  Future<void> verifySignupOtp({
    required String phone,
    required String code,
  }) async {
    final e164Phone = toE164(phone);

    try {
      await _sb.auth.verifyOTP(
        phone: e164Phone,
        token: code,
        type: OtpType.signup,
      );
    } catch (_) {
      await _sb.auth.verifyOTP(
        phone: e164Phone,
        token: code,
        type: OtpType.sms,
      );
    }

    await _ensureProfileAndWalletForCurrentUser();
  }

  Future<void> loginWithPassword({
    required String phone,
    required String password,
  }) async {
    final normalizedPassword = password.trim();
    final e164Phone = toE164(phone);

    try {
      await _sb.auth.signInWithPassword(
        phone: e164Phone,
        password: normalizedPassword,
      );

      await _ensureProfileAndWalletForCurrentUser();
      return;
    } catch (ownerLoginError) {
      await _clearCurrentSessionSilently();

      Map<String, dynamic>? employeeRow;

      try {
        employeeRow = await _findEmployeeLoginRow(
          phone: phone,
          password: normalizedPassword,
        );
      } catch (employeeLookupError) {
        throw Exception('فشل التحقق من حساب الموظف: $employeeLookupError');
      }

      if (employeeRow == null) {
        throw ownerLoginError;
      }

      try {
        await _loginAsEmployee(
          employeeRow: employeeRow,
          phone: phone,
        );
        return;
      } catch (employeeLoginError) {
        throw Exception('فشل تسجيل دخول الموظف: $employeeLoginError');
      }
    }
  }

  Future<OtpSessionPayload> loginStepOne({
    required String phone,
    required String password,
  }) async {
    await loginWithPassword(
      phone: phone,
      password: password,
    );

    return OtpSessionPayload(
      phone: toE164(phone),
      stage: AuthOtpStage.mfaLoginChallenge,
      factorId: toE164(phone),
      challengeId: _loginOtpChallengeMarker,
    );
  }

  Future<void> verifyMfaCode({
    required String factorId,
    required String challengeId,
    required String code,
  }) async {
    if (challengeId == _loginOtpChallengeMarker) {
      await _sb.auth.verifyOTP(
        phone: factorId,
        token: code,
        type: OtpType.sms,
      );

      await _ensureProfileAndWalletForCurrentUser();
      return;
    }

    await _sb.auth.mfa.verify(
      factorId: factorId,
      challengeId: challengeId,
      code: code,
    );

    await _ensureProfileAndWalletForCurrentUser();
  }

  Future<OtpSessionPayload> resendOtp(OtpSessionPayload payload) async {
    switch (payload.stage) {
      case AuthOtpStage.signupVerification:
        await _sb.auth.signInWithOtp(
          phone: payload.phone,
          shouldCreateUser: false,
          channel: OtpChannel.sms,
        );
        return payload;

      case AuthOtpStage.mfaEnrollment:
      case AuthOtpStage.mfaLoginChallenge:
        if (payload.challengeId == _loginOtpChallengeMarker) {
          await _sb.auth.signInWithOtp(
            phone: payload.phone,
            shouldCreateUser: false,
            channel: OtpChannel.sms,
          );
          return payload.copyWith(
            factorId: payload.phone,
            challengeId: _loginOtpChallengeMarker,
          );
        }

        if (payload.factorId == null) {
          throw Exception('factorId مفقود');
        }

        final challenge = await _sb.auth.mfa.challenge(
          factorId: payload.factorId!,
        );

        return payload.copyWith(
          challengeId: challenge.id,
        );
    }
  }

  bool sessionNeedsSecondFactor() {
    return false;
  }

  Future<bool> sessionIsFullyVerified() async {
    return _sb.auth.currentSession != null;
  }

  bool isLoggedIn() {
    return _sb.auth.currentSession != null;
  }

  Session? currentSession() {
    return _sb.auth.currentSession;
  }

  User? currentUser() {
    return _sb.auth.currentUser;
  }

  Future<void> signOut() async {
    try {
      await _sb.auth.signOut(scope: SignOutScope.global);
    } catch (_) {
      await _sb.auth.signOut();
    }

    final stillLoggedIn =
        _sb.auth.currentSession != null || _sb.auth.currentUser != null;

    if (stillLoggedIn) {
      throw Exception('تعذر إنهاء الجلسة الحالية بشكل كامل');
    }
  }
}