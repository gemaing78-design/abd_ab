import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';

const MethodChannel _kRizqWalletNotificationChannel = MethodChannel('rizq/notifications');
const Color _walletAmountGreen = Color(0xFF0F766E);

class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> with WidgetsBindingObserver {
  static const String _walletChatBucketName = 'wallet_chat_images';

  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _transferAmountController =
      TextEditingController();
  final TextEditingController _transferNoteController =
      TextEditingController();
  final TextEditingController _withdrawAmountController =
      TextEditingController();
  final TextEditingController _withdrawDestinationController =
      TextEditingController();
  final TextEditingController _withdrawCardHolderController =
      TextEditingController();
  final TextEditingController _withdrawNoteController =
      TextEditingController();
  final TextEditingController _chatMessageController =
      TextEditingController();

  Timer? _pollTimer;
  Timer? _lookupDebounce;

  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isSubmittingTransfer = false;
  bool _isSubmittingWithdraw = false;
  bool _isSendingChat = false;
  bool _isResolvingUser = false;

  int _tabIndex = 0;
  String _historyFilter = 'all';
  String _withdrawMethod = 'zain_cash';
  String? _softError;
  String? _lookupError;

  _WalletAccount _account = _WalletAccount.empty();
  _WalletSettings _settings = _WalletSettings.defaults();
  _WalletLookupUser? _recipient;
  List<_WalletTransaction> _transactions = <_WalletTransaction>[];
  List<_WalletMessage> _messages = <_WalletMessage>[];
  _EmployeeWalletAccessState _accessState =
      const _EmployeeWalletAccessState.owner();

  final Set<String> _knownWalletNotificationTransactionIds = <String>{};
  final Set<String> _knownWalletNotificationMessageKeys = <String>{};
  bool _walletNotificationsPrimed = false;
  bool _isRequestingWalletNotificationPermission = false;
  int _walletNotificationBadgeCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _usernameController.addListener(_onUsernameChanged);
    _transferAmountController.addListener(_onLiveFieldChanged);
    _withdrawAmountController.addListener(_onLiveFieldChanged);
    _withdrawDestinationController.addListener(_onLiveFieldChanged);
    _withdrawCardHolderController.addListener(_onLiveFieldChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_ensureWalletNotificationPermission());
    });

    _bootstrap();

    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _loadWalletData(silent: true),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _lookupDebounce?.cancel();

    _usernameController.removeListener(_onUsernameChanged);
    _transferAmountController.removeListener(_onLiveFieldChanged);
    _withdrawAmountController.removeListener(_onLiveFieldChanged);
    _withdrawDestinationController.removeListener(_onLiveFieldChanged);
    _withdrawCardHolderController.removeListener(_onLiveFieldChanged);

    _usernameController.dispose();
    _transferAmountController.dispose();
    _transferNoteController.dispose();
    _withdrawAmountController.dispose();
    _withdrawDestinationController.dispose();
    _withdrawCardHolderController.dispose();
    _withdrawNoteController.dispose();
    _chatMessageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;

    unawaited(_ensureWalletNotificationPermission());
    unawaited(_loadWalletData(silent: true));
  }

  Future<bool> _ensureWalletNotificationPermission() async {
    if (_isRequestingWalletNotificationPermission) return false;

    _isRequestingWalletNotificationPermission = true;

    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isLimited) {
        return true;
      }

      if (status.isPermanentlyDenied || status.isRestricted) {
        await openAppSettings();
        return false;
      }

      final requested = await Permission.notification.request();
      if (requested.isGranted || requested.isLimited) {
        return true;
      }

      if (requested.isPermanentlyDenied || requested.isRestricted) {
        await openAppSettings();
      }

      return false;
    } catch (_) {
      return true;
    } finally {
      _isRequestingWalletNotificationPermission = false;
    }
  }

  Future<void> _showWalletExternalNotification({
    required String title,
    required String body,
  }) async {
    final allowed = await _ensureWalletNotificationPermission();
    if (!allowed) return;

    _walletNotificationBadgeCount += 1;

    try {
      await _kRizqWalletNotificationChannel.invokeMethod<void>(
        'showNotification',
        <String, dynamic>{
          'title': title,
          'body': body,
          'badge': _walletNotificationBadgeCount,
          'logoText': 'رزق',
        },
      );
    } catch (_) {}
  }

  String _walletTransactionNotificationKey(_WalletTransaction tx) {
    final safeId = tx.id.trim();

    return [
      safeId,
      tx.type,
      tx.status,
      tx.userId,
      tx.senderUserId,
      tx.receiverUserId,
      tx.amount.toStringAsFixed(2),
      tx.totalDeduction.toStringAsFixed(2),
      tx.createdAt?.toIso8601String() ?? '',
      tx.note,
    ].join('|');
  }

  String _walletMessageNotificationKey(_WalletMessage message) {
    return [
      message.senderType,
      message.createdAt?.toIso8601String() ?? '',
      message.message,
      message.imageUrl,
    ].join('|');
  }

  bool _walletTransactionStatusCanNotify(_WalletTransaction tx) {
    final status = tx.status.trim().toLowerCase();
    return status.isEmpty ||
        status == 'completed' ||
        status == 'approved' ||
        status == 'done' ||
        status == 'success' ||
        status == 'paid';
  }

  bool _walletTransactionIsProfitLike(_WalletTransaction tx) {
    final type = tx.type.trim().toLowerCase();
    return type.contains('profit') ||
        type.contains('earning') ||
        type.contains('commission') ||
        type.contains('deposit') ||
        type.contains('credit') ||
        type.contains('reward') ||
        type == 'income' ||
        type == 'sale_profit' ||
        type == 'order_profit' ||
        type == 'merchant_profit' ||
        type == 'owner_profit' ||
        type == 'delivery_profit' ||
        type == 'wallet_profit';
  }

  bool _walletTransactionShouldNotify(
    _WalletTransaction tx,
    String walletUserId,
  ) {
    if (walletUserId.trim().isEmpty) return false;
    if (tx.amount <= 0) return false;
    if (!_walletTransactionStatusCanNotify(tx)) return false;

    final type = tx.type.trim().toLowerCase();
    if (type == 'withdrawal' || type == 'withdraw' || type == 'withdraw_request') return false;

    if (_walletTransactionIsProfitLike(tx)) {
      return tx.userId == walletUserId ||
          tx.receiverUserId == walletUserId ||
          tx.senderUserId.trim().isEmpty;
    }

    return tx.isReceivedBy(walletUserId) && !tx.isSentBy(walletUserId);
  }

  Map<String, String> _walletNotificationTextForTransaction(
    _WalletTransaction tx,
    String walletUserId,
    String currency,
  ) {
    final amountText = '${_formatMoney(tx.amount)} $currency';
    final type = tx.type.trim().toLowerCase();

    if (_walletTransactionIsProfitLike(tx)) {
      return <String, String>{
        'title': 'إضافة أرباح إلى المحفظة',
        'body': 'تمت إضافة $amountText إلى رصيدك المتاح.',
      };
    }

    if (tx.isReceivedBy(walletUserId)) {
      final senderName = tx.senderName.trim();
      return <String, String>{
        'title': 'وارد جديد إلى المحفظة',
        'body': senderName.isEmpty
            ? 'تم استلام $amountText في محفظتك.'
            : 'استلمت $amountText من $senderName.',
      };
    }

    return <String, String>{
      'title': 'تحديث المحفظة',
      'body': 'تم تسجيل حركة مالية جديدة بقيمة $amountText.',
    };
  }

  void _syncWalletExternalNotifications({
    required String walletUserId,
    required _WalletAccount previousAccount,
    required _WalletAccount nextAccount,
    required List<_WalletTransaction> nextTransactions,
    required List<_WalletMessage> nextMessages,
    required String currency,
  }) {
    if (!_walletNotificationsPrimed) {
      _knownWalletNotificationTransactionIds
        ..clear()
        ..addAll(nextTransactions.map(_walletTransactionNotificationKey));
      _knownWalletNotificationMessageKeys
        ..clear()
        ..addAll(nextMessages.map(_walletMessageNotificationKey));
      _walletNotificationsPrimed = true;
      return;
    }

    var hasTransactionNotification = false;

    for (final tx in nextTransactions.reversed) {
      final key = _walletTransactionNotificationKey(tx);
      if (!_knownWalletNotificationTransactionIds.add(key)) continue;
      if (!_walletTransactionShouldNotify(tx, walletUserId)) continue;

      final text = _walletNotificationTextForTransaction(
        tx,
        walletUserId,
        currency,
      );

      hasTransactionNotification = true;
      unawaited(
        _showWalletExternalNotification(
          title: text['title'] ?? 'تحديث المحفظة',
          body: text['body'] ?? 'تم تسجيل حركة مالية جديدة على حسابك.',
        ),
      );
    }

    for (final message in nextMessages) {
      final key = _walletMessageNotificationKey(message);
      if (!_knownWalletNotificationMessageKeys.add(key)) continue;
      if (message.senderType == 'user') continue;

      final preview = message.message.trim();
      unawaited(
        _showWalletExternalNotification(
          title: 'رسالة من الإدارة',
          body: preview.isEmpty
              ? 'يوجد تحديث جديد بخصوص محفظتك. افتح المحفظة للاطلاع على التفاصيل.'
              : _compactWalletNotificationText(preview),
        ),
      );
    }

    final availableIncrease =
        nextAccount.availableBalance - previousAccount.availableBalance;
    if (!hasTransactionNotification && availableIncrease > 0) {
      unawaited(
        _showWalletExternalNotification(
          title: 'تحديث الرصيد',
          body:
              'زاد رصيدك المتاح بمقدار ${_formatMoney(availableIncrease)} $currency.',
        ),
      );
    }
  }

  String _compactWalletNotificationText(String value) {
    final text = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length <= 92) return text;
    return '${text.substring(0, 92)}...';
  }

  bool get _walletAccessBlocked =>
      _accessState.isEmployee && !_accessState.canViewWallet;

  String get _walletOwnerUserId {
    if (_accessState.ownerUserId.trim().isNotEmpty) {
      return _accessState.ownerUserId.trim();
    }
    return supabase.auth.currentUser?.id ?? '';
  }

  Future<void> _bootstrap() async {
    await _loadWalletData();
  }

  String _normalizeEmployeePhone(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('964') && digits.length >= 12) {
      return '0${digits.substring(3)}';
    }
    if (digits.startsWith('7') && digits.length == 10) {
      return '0$digits';
    }
    return digits;
  }

  Future<_EmployeeWalletAccessState> _resolveAccessState() async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) {
      return const _EmployeeWalletAccessState.owner();
    }

    final metadata = currentUser.userMetadata ?? <String, dynamic>{};
    final ownerUserIdFromMeta = _firstNonEmpty([
      metadata['owner_user_id'],
      metadata['linked_owner_user_id'],
      metadata['account_owner_user_id'],
    ]) ?? '';
    final roleFromMeta = (_firstNonEmpty([
      metadata['session_role'],
      metadata['account_role'],
      metadata['app_role'],
      metadata['role'],
    ]) ?? '')
        .trim()
        .toLowerCase();

    final normalizedPhones = <String>{
      _normalizeEmployeePhone(_stringFromAny(currentUser.phone)),
      _normalizeEmployeePhone(_stringFromAny(metadata['phone'])),
      _normalizeEmployeePhone(_stringFromAny(metadata['phone_number'])),
    }..removeWhere((e) => e.trim().isEmpty);

    for (final phone in normalizedPhones) {
      try {
        final row = await supabase
            .from('account_employees')
            .select(
              'owner_user_id, employee_full_name, phone, can_view_wallet, is_active, role',
            )
            .eq('phone', phone)
            .eq('is_active', true)
            .maybeSingle();

        if (row != null) {
          final map = Map<String, dynamic>.from(row);
          return _EmployeeWalletAccessState(
            isEmployee: true,
            ownerUserId: _readString(map, ['owner_user_id']),
            canViewWallet: _readBool(map, ['can_view_wallet']),
            employeeName: _readString(
              map,
              ['employee_full_name', 'full_name', 'name', 'phone'],
              fallback: 'الموظف',
            ),
          );
        }
      } catch (_) {}
    }

    if (roleFromMeta == 'employee') {
      return _EmployeeWalletAccessState(
        isEmployee: true,
        ownerUserId: ownerUserIdFromMeta,
        canViewWallet: false,
        employeeName: _firstNonEmpty([
              metadata['employee_full_name'],
              metadata['full_name'],
              metadata['name'],
              metadata['phone'],
            ]) ??
            'الموظف',
      );
    }

    return const _EmployeeWalletAccessState.owner();
  }

  void _onLiveFieldChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onUsernameChanged() {
    _lookupDebounce?.cancel();

    _lookupDebounce = Timer(
      const Duration(milliseconds: 500),
      () async {
        await _lookupRecipient();
      },
    );

    if (_lookupError != null || _recipient != null) {
      setState(() {
        _lookupError = null;
        _recipient = null;
      });
    }
  }

  Future<void> _loadWalletData({bool silent = false}) async {
    final currentUser = supabase.auth.currentUser;

    if (currentUser == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _softError = 'يجب تسجيل الدخول أولاً لفتح المحفظة.';
      });
      return;
    }

    if (!silent) {
      setState(() {
        _isLoading = true;
        _softError = null;
      });
    } else {
      if (mounted) {
        setState(() {
          _isRefreshing = true;
        });
      }
    }

    try {
      final accessState = await _resolveAccessState();
      final walletUserId = accessState.ownerUserId.trim().isEmpty
          ? currentUser.id
          : accessState.ownerUserId.trim();

      if (!mounted) return;

      if (accessState.isEmployee && !accessState.canViewWallet) {
        setState(() {
          _accessState = accessState;
          _account = _WalletAccount.empty();
          _transactions = <_WalletTransaction>[];
          _messages = <_WalletMessage>[];
          _softError = null;
        });
        return;
      }

      await _ensureWalletAccount(walletUserId);

      final results = await Future.wait<dynamic>([
        _loadWalletAccount(walletUserId),
        _loadWalletSettings(),
        _loadTransactions(walletUserId),
        _loadMessages(walletUserId),
        _loadPendingOrderProfits(walletUserId),
      ]);

      if (!mounted) return;

      final walletAccount = results[0] as _WalletAccount;
      final nextSettings = results[1] as _WalletSettings;
      final nextTransactions = results[2] as List<_WalletTransaction>;
      final nextMessages = results[3] as List<_WalletMessage>;
      final nextPendingOrderProfits = results[4] as double;
      final nextAccount = walletAccount.copyWith(
        pendingBalance: nextPendingOrderProfits,
      );

      _syncWalletExternalNotifications(
        walletUserId: walletUserId,
        previousAccount: _account,
        nextAccount: nextAccount,
        nextTransactions: nextTransactions,
        nextMessages: nextMessages,
        currency: nextSettings.currency,
      );

      setState(() {
        _accessState = accessState;
        _account = nextAccount;
        _settings = nextSettings;
        _transactions = nextTransactions;
        _messages = nextMessages;
        _softError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _softError =
            'تعذر تحميل بيانات المحفظة حالياً. يرجى المحاولة مرة أخرى.';
      });
    } finally {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Future<void> _ensureWalletAccount(String userId) async {
    try {
      final existing = await supabase
          .from('wallet_accounts')
          .select('user_id')
          .eq('user_id', userId)
          .maybeSingle();

      if (existing != null) return;

      final metadata =
          supabase.auth.currentUser?.userMetadata ?? <String, dynamic>{};

      String username = _stringFromAny(metadata['username']);
      String fullName = _displayNameFromAuth();

      try {
        final profile = await supabase
            .from('profiles')
            .select('username, full_name, name, phone')
            .eq('id', userId)
            .maybeSingle();

        if (profile != null) {
          username = _readString(
            Map<String, dynamic>.from(profile),
            ['username'],
            fallback: username,
          );
          fullName = _readString(
            Map<String, dynamic>.from(profile),
            ['full_name', 'name', 'phone'],
            fallback: fullName,
          );
        }
      } catch (_) {}

      await supabase.from('wallet_accounts').insert({
        'user_id': userId,
        'username': username,
        'full_name': fullName,
        'balance': 0,
        'available_balance': 0,
        'pending_balance': 0,
        'locked_balance': 0,
        'total_earned': 0,
        'currency': 'IQD',
      });
    } catch (_) {}
  }

  Future<_WalletAccount> _loadWalletAccount(String userId) async {
    final row = await supabase
        .from('wallet_accounts')
        .select('*')
        .eq('user_id', userId)
        .maybeSingle();

    return _WalletAccount.fromMap(
      row,
      fallbackName: _displayNameFromAuth(),
      fallbackUsername:
          _stringFromAny(supabase.auth.currentUser?.userMetadata?['username']),
    );
  }

  Future<_WalletSettings> _loadWalletSettings() async {
    final row = await supabase
        .from('wallet_settings')
        .select('*')
        .limit(1)
        .maybeSingle();

    return _WalletSettings.fromMap(row);
  }

  Future<List<_WalletTransaction>> _loadTransactions(String userId) async {
    final rows = await supabase
        .from('wallet_transactions')
        .select('*')
        .or(
          'user_id.eq.$userId,sender_user_id.eq.$userId,receiver_user_id.eq.$userId',
        )
        .order('created_at', ascending: false)
        .limit(100);

    return (rows as List<dynamic>)
        .map(
          (e) => _WalletTransaction.fromMap(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  Future<List<_WalletMessage>> _loadMessages(String userId) async {
    final rows = await supabase
        .from('wallet_messages')
        .select('*')
        .eq('user_id', userId)
        .order('created_at', ascending: true)
        .limit(300);

    return (rows as List<dynamic>)
        .map(
          (e) => _WalletMessage.fromMap(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
  }

  Future<double> _loadPendingOrderProfits(String userId) async {
    final safeUserId = userId.trim();

    final attempts = <Future<List<Map<String, dynamic>>> Function()>[
      if (safeUserId.isNotEmpty)
        () => _loadPendingProfitOrdersByColumn('owner_user_id', safeUserId),
      if (safeUserId.isNotEmpty)
        () => _loadPendingProfitOrdersByColumn('account_user_id', safeUserId),
      if (safeUserId.isNotEmpty)
        () => _loadPendingProfitOrdersByColumn('user_id', safeUserId),
      if (safeUserId.isNotEmpty)
        () => _loadPendingProfitOrdersByColumn('created_by_user_id', safeUserId),
      () => _loadPendingProfitOrdersWithoutOwnerFilter(),
    ];

    for (int i = 0; i < attempts.length; i++) {
      try {
        final rows = await attempts[i]();
        if (rows.isEmpty && i != attempts.length - 1) continue;

        return rows
            .where((row) => _orderStatusCountsAsPendingProfit(
                  _readString(row, ['status']),
                ))
            .fold<double>(
              0,
              (sum, row) => sum +
                  _readDouble(
                    row,
                    [
                      'profit_total',
                      'owner_profit',
                      'merchant_profit',
                      'app_profit',
                      'net_profit',
                    ],
                  ),
            );
      } catch (_) {
        continue;
      }
    }

    return 0;
  }

  Future<List<Map<String, dynamic>>> _loadPendingProfitOrdersByColumn(
    String column,
    String userId,
  ) async {
    final rows = await supabase
        .from('customer_orders')
        .select('status, profit_total')
        .eq(column, userId)
        .limit(1000);

    return (rows as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>>
      _loadPendingProfitOrdersWithoutOwnerFilter() async {
    final rows = await supabase
        .from('customer_orders')
        .select('status, profit_total')
        .limit(1000);

    return (rows as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  bool _orderStatusCountsAsPendingProfit(String status) {
    final normalized = status.trim().toLowerCase();
    if (normalized.isEmpty) return false;

    // الأرباح المعلقة لا تُحتسب من قيد المراجعة أو المعالجة أو التجهيز.
    // تبدأ فقط عندما يدخل الطلب مرحلة قيد التوصيل فعلياً.
    if (normalized == 'reviewing' ||
        normalized == 'new' ||
        normalized == 'created' ||
        normalized == 'pending' ||
        normalized == 'pending_review' ||
        normalized == 'under_review' ||
        normalized == 'review' ||
        normalized == 'processing' ||
        normalized == 'under_process' ||
        normalized == 'process' ||
        normalized == 'preparing' ||
        normalized == 'packing' ||
        normalized == 'prepared' ||
        normalized == 'ready' ||
        normalized == 'ready_for_courier' ||
        normalized == 'قيد المراجعة' ||
        normalized == 'بانتظار المراجعة' ||
        normalized == 'قيد المعالجة' ||
        normalized == 'معالجة' ||
        normalized == 'قيد التجهيز' ||
        normalized == 'تجهيز' ||
        normalized == 'جاهز') {
      return false;
    }

    if (normalized == 'delivered' ||
        normalized == 'completed' ||
        normalized == 'complete' ||
        normalized == 'done' ||
        normalized == 'paid' ||
        normalized == 'success' ||
        normalized == 'successful' ||
        normalized == 'received' ||
        normalized == 'rejected' ||
        normalized == 'reject' ||
        normalized == 'cancelled' ||
        normalized == 'canceled' ||
        normalized == 'cncl' ||
        normalized == 'failed' ||
        normalized == 'deleted' ||
        normalized == 'returned' ||
        normalized == 'return' ||
        normalized == 'refunded' ||
        normalized == 'refund' ||
        normalized == 'part_delivered' ||
        normalized == 'partial_delivered' ||
        normalized == 'delivered_change_price') {
      return false;
    }

    if (normalized.contains('delivered')) return false;
    if (normalized.contains('complete')) return false;
    if (normalized.contains('cancel')) return false;
    if (normalized.contains('return')) return false;
    if (normalized.contains('reject')) return false;
    if (normalized.contains('refund')) return false;

    return normalized == 'delivering' ||
        normalized == 'shipping' ||
        normalized == 'out_for_delivery' ||
        normalized == 'in_delivery' ||
        normalized == 'onway' ||
        normalized == 'on_way' ||
        normalized == 'on way' ||
        normalized == 'with_courier' ||
        normalized == 'courier_delivering' ||
        normalized == 'قيد التوصيل' ||
        normalized == 'بالتوصيل' ||
        normalized == 'توصيل' ||
        normalized.contains('out_for_delivery') ||
        normalized.contains('in_delivery') ||
        normalized.contains('onway');
  }

  Future<void> _lookupRecipient() async {
    final currentUser = supabase.auth.currentUser;
    final username = _usernameController.text.trim();

    if (currentUser == null || username.isEmpty) {
      if (!mounted) return;
      setState(() {
        _recipient = null;
        _lookupError = null;
        _isResolvingUser = false;
      });
      return;
    }

    if (_account.username.trim().isNotEmpty &&
        _account.username.trim().toLowerCase() == username.toLowerCase()) {
      if (!mounted) return;
      setState(() {
        _recipient = null;
        _lookupError = 'لا يمكنك التحويل إلى حسابك نفسه.';
        _isResolvingUser = false;
      });
      return;
    }

    setState(() {
      _isResolvingUser = true;
      _lookupError = null;
    });

    try {
      final row = await supabase
          .from('profiles')
          .select('id, username, full_name, phone')
          .ilike('username', username)
          .maybeSingle();

      if (!mounted) return;

      if (row == null) {
        setState(() {
          _recipient = null;
          _lookupError = 'لم يتم العثور على معرّف مطابق.';
          _isResolvingUser = false;
        });
        return;
      }

      final map = Map<String, dynamic>.from(row);

      if (_stringFromAny(map['id']) == _walletOwnerUserId) {
        setState(() {
          _recipient = null;
          _lookupError = 'لا يمكنك التحويل إلى حسابك نفسه.';
          _isResolvingUser = false;
        });
        return;
      }

      setState(() {
        _recipient = _WalletLookupUser.fromMap(map);
        _lookupError = null;
        _isResolvingUser = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _recipient = null;
        _lookupError = 'تعذر التحقق من حساب المستلم حالياً.';
        _isResolvingUser = false;
      });
    }
  }

  double get _transferAmountValue => _parseAmount(_transferAmountController.text);
  double get _withdrawAmountValue => _parseAmount(_withdrawAmountController.text);

  double get _transferFee {
    final amount = _transferAmountValue;
    if (amount <= 0) return 0;

    if (_settings.feeType == 'percent') {
      return amount * (_settings.feeValue / 100);
    }

    return _settings.feeValue;
  }

  double get _transferTotalDeduction => _transferAmountValue + _transferFee;

  Future<void> _submitTransfer() async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) return;

    if (_walletAccessBlocked) {
      _showSnack('الوصول إلى المحفظة غير مفعل لهذا الحساب.');
      return;
    }

    final walletUserId = _walletOwnerUserId;
    if (walletUserId.trim().isEmpty) return;

    final amount = _transferAmountValue;
    final recipient = _recipient;

    if (recipient == null) {
      _showSnack('حدد مستلماً صحيحاً قبل التحويل.');
      return;
    }

    if (amount <= 0) {
      _showSnack('اكتب مبلغ تحويل صحيح.');
      return;
    }

    if (_transferTotalDeduction > _account.availableBalance) {
      _showSnack('الرصيد المتاح لا يغطي قيمة التحويل.');
      return;
    }

    final confirmed = await _showTransferConfirmation(
      recipient: recipient,
      amount: amount,
      fee: _transferFee,
      total: _transferTotalDeduction,
    );

    if (!confirmed) return;

    setState(() {
      _isSubmittingTransfer = true;
    });

    try {
      await supabase.from('wallet_transactions').insert({
        'user_id': walletUserId,
        'sender_user_id': walletUserId,
        'receiver_user_id': recipient.id,
        'sender_name': _account.fullName,
        'receiver_name': recipient.fullName,
        'sender_username': _account.username,
        'receiver_username': recipient.username,
        'tx_type': 'transfer',
        'amount': amount,
        'fee': _transferFee,
        'total_deduction': _transferTotalDeduction,
        'currency': _settings.currency,
        'status': 'pending',
        'note': _transferNoteController.text.trim(),
      });

      _usernameController.clear();
      _transferAmountController.clear();
      _transferNoteController.clear();

      if (!mounted) return;
      setState(() {
        _recipient = null;
        _lookupError = null;
      });

      await _loadWalletData(silent: true);
      _showSnack('تم تسجيل طلب التحويل بنجاح.');
    } catch (_) {
      _showSnack('تعذر تسجيل طلب التحويل حالياً.');
    } finally {
      if (!mounted) return;
      setState(() {
        _isSubmittingTransfer = false;
      });
    }
  }

  _WalletWithdrawMethod get _selectedWithdrawMethod {
    return _walletWithdrawMethods.firstWhere(
      (method) => method.key == _withdrawMethod,
      orElse: () => _walletWithdrawMethods.first,
    );
  }

  TextInputType get _withdrawDestinationKeyboardType {
    return _selectedWithdrawMethod.key == 'master_card'
        ? TextInputType.number
        : TextInputType.phone;
  }

  int get _withdrawDestinationMaxLength {
    return _selectedWithdrawMethod.key == 'master_card' ? 19 : 11;
  }

  String _withdrawDestinationValidationMessage(String value) {
    final destination = value.trim();
    final method = _selectedWithdrawMethod;

    if (destination.isEmpty) {
      return method.key == 'master_card'
          ? 'أدخل رقم البطاقة قبل إرسال طلب السحب.'
          : 'أدخل رقم الهاتف قبل إرسال طلب السحب.';
    }

    final digits = destination.replaceAll(RegExp(r'[^0-9]'), '');

    if (method.key == 'master_card') {
      if (digits.length < 8) {
        return 'أدخل رقم بطاقة صحيح.';
      }
      return '';
    }

    if (digits.length < 10) {
      return 'أدخل رقم هاتف صحيح.';
    }

    return '';
  }

  Future<void> _submitWithdrawRequest() async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) return;

    if (_walletAccessBlocked) {
      _showSnack('الوصول إلى المحفظة غير مفعل لهذا الحساب.');
      return;
    }

    final walletUserId = _walletOwnerUserId;
    if (walletUserId.trim().isEmpty) return;

    if (walletUserId != currentUser.id) {
      _showSnack('طلب السحب متاح فقط لصاحب المحفظة.');
      return;
    }

    final amount = _withdrawAmountValue;
    if (amount <= 0) {
      _showSnack('اكتب مبلغ سحب صحيح.');
      return;
    }

    if (amount < _settings.minWithdrawAmount) {
      _showSnack(
        'الحد الأدنى للسحب هو ${_formatMoney(_settings.minWithdrawAmount)} ${_settings.currency}.',
      );
      return;
    }

    if (amount > _account.availableBalance) {
      _showSnack('الرصيد المتاح لا يغطي مبلغ السحب.');
      return;
    }

    final withdrawMethod = _selectedWithdrawMethod;
    final destination = _withdrawDestinationController.text.trim();
    final destinationError = _withdrawDestinationValidationMessage(destination);
    if (destinationError.isNotEmpty) {
      _showSnack(destinationError);
      return;
    }

    final accountHolderName = _withdrawCardHolderController.text.trim();
    final needsAccountHolderName =
        withdrawMethod.key == 'master_card' || withdrawMethod.key == 'super_key';

    if (needsAccountHolderName && accountHolderName.isEmpty) {
      _showSnack(
        withdrawMethod.key == 'super_key'
            ? 'أدخل اسم صاحب الحساب قبل إرسال طلب السحب.'
            : 'أدخل اسم حامل البطاقة قبل إرسال طلب السحب.',
      );
      return;
    }

    final userNote = _withdrawNoteController.text.trim();
    final noteParts = <String>[
      '${withdrawMethod.destinationLabel}: $destination',
    ];

    if (accountHolderName.isNotEmpty) {
      noteParts.add(
        withdrawMethod.key == 'super_key'
            ? 'اسم صاحب الحساب: $accountHolderName'
            : 'اسم حامل البطاقة: $accountHolderName',
      );
    }

    if (userNote.isNotEmpty) {
      noteParts.add(userNote);
    }

    setState(() {
      _isSubmittingWithdraw = true;
    });

    try {
      await supabase.rpc(
        'request_wallet_withdrawal',
        params: <String, dynamic>{
          'p_amount': amount,
          'p_withdraw_method': withdrawMethod.label,
          'p_withdraw_account': destination,
          'p_holder_name': accountHolderName.isEmpty ? null : accountHolderName,
          'p_user_note': noteParts.join(' | '),
        },
      );

      _withdrawAmountController.clear();
      _withdrawDestinationController.clear();
      _withdrawCardHolderController.clear();
      _withdrawNoteController.clear();

      await _loadWalletData(silent: true);
      _showSnack('تم تسجيل طلب السحب بنجاح وهو الآن قيد المراجعة.');
    } catch (error) {
      _showSnack(_withdrawRequestErrorMessage(error));
    } finally {
      if (!mounted) return;
      setState(() {
        _isSubmittingWithdraw = false;
      });
    }
  }

  Future<void> _sendChatMessage() async {
    final message = _chatMessageController.text.trim();
    if (message.isEmpty) return;
    await _sendWalletMessage(message: message);
  }

  Future<void> _sendWalletMessage({
    String message = '',
    String? imageUrl,
  }) async {
    final currentUser = supabase.auth.currentUser;
    final trimmedMessage = message.trim();
    final trimmedImage = (imageUrl ?? '').trim();

    if (currentUser == null) return;
    if (_walletAccessBlocked) {
      _showSnack('الوصول إلى المحفظة غير مفعل لهذا الحساب.');
      return;
    }
    if (trimmedMessage.isEmpty && trimmedImage.isEmpty) return;

    final walletUserId = _walletOwnerUserId;
    if (walletUserId.trim().isEmpty) return;

    setState(() {
      _isSendingChat = true;
    });

    try {
      await supabase.from('wallet_messages').insert({
        'user_id': walletUserId,
        'sender_type': 'user',
        'message': trimmedMessage,
        'image_url': trimmedImage,
      });

      _chatMessageController.clear();
      await _loadWalletData(silent: true);
      _showSnack(
        trimmedImage.isNotEmpty ? 'تم إرسال المرفق.' : 'تم إرسال الرسالة.',
      );
    } catch (_) {
      _showSnack('تعذر إرسال الرسالة حالياً.');
    } finally {
      if (!mounted) return;
      setState(() {
        _isSendingChat = false;
      });
    }
  }

  Future<void> _openImageMessageSheet() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      withData: true,
      allowMultiple: false,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    );

    if (picked == null || picked.files.isEmpty) return;

    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      _showSnack('تعذر قراءة الملف المحدد.');
      return;
    }

    final captionController = TextEditingController();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final mediaQuery = MediaQuery.of(context);
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              left: 12,
              right: 12,
              bottom: mediaQuery.viewInsets.bottom + 12,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
                boxShadow: AppTheme.softShadow,
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إرفاق صورة',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'الملف المحدد: ${file.name}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.black.withOpacity(0.58),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withOpacity(0.10),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.image_rounded,
                              color: AppTheme.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              file.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 9),
                    _InputShell(
                      label: 'ملاحظة المرفق',
                      hint: 'اختياري',
                      controller: captionController,
                      maxLines: 3,
                      minLines: 1,
                      prefixIcon: Icons.textsms_outlined,
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context, false),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              side: BorderSide(color: AppTheme.border),
                            ),
                            child: const Text('إلغاء'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => Navigator.pop(context, true),
                            icon: const Icon(Icons.cloud_upload_rounded),
                            label: const Text('إرسال المرفق'),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    final caption = captionController.text.trim();
    captionController.dispose();

    if (confirmed != true) return;

    await _uploadAndSendWalletImage(
      bytes: bytes,
      originalName: file.name,
      caption: caption,
    );
  }

  Future<void> _uploadAndSendWalletImage({
    required Uint8List bytes,
    required String originalName,
    String caption = '',
  }) async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) return;

    setState(() {
      _isSendingChat = true;
    });

    try {
      final extension = _extractFileExtension(originalName);
      final safeBase = _sanitizeFileName(originalName);
      final fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${currentUser.id.substring(0, 8)}_$safeBase.$extension';
      final path = '${currentUser.id}/$fileName';

      await supabase.storage.from(_walletChatBucketName).uploadBinary(
            path,
            bytes,
          );

      final imageUrl = supabase.storage
          .from(_walletChatBucketName)
          .getPublicUrl(path);

      await _sendWalletMessage(
        message: caption,
        imageUrl: imageUrl,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSendingChat = false;
      });
      _showSnack('تعذر إرسال المرفق حالياً.');
    }
  }

  String _extractFileExtension(String fileName) {
    final match = RegExp(r'\.([a-zA-Z0-9]+)$').firstMatch(fileName.trim());
    final ext = match?.group(1)?.toLowerCase() ?? 'jpg';
    const allowed = {'jpg', 'jpeg', 'png', 'webp'};
    return allowed.contains(ext) ? ext : 'jpg';
  }

  String _sanitizeFileName(String fileName) {
    final base = fileName
        .replaceAll(RegExp(r'\.[^.]+\$'), '')
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .trim();
    return base.isEmpty ? 'wallet_image' : base;
  }

  String _guessImageContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'jpeg':
      case 'jpg':
      default:
        return 'image/jpeg';
    }
  }

  Future<bool> _showTransferConfirmation({
    required _WalletLookupUser recipient,
    required double amount,
    required double fee,
    required double total,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
              boxShadow: AppTheme.softShadow,
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'مراجعة التحويل',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'تحقق من تفاصيل العملية قبل إرسال الطلب.',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.black.withOpacity(0.58),
                    ),
                  ),
                  const SizedBox(height: 11),
                  _detailRow('المستلم', recipient.fullName),
                  _detailRow('المعرّف', '@${recipient.username}'),
                  _detailRow(
                    'المبلغ',
                    '${_formatMoney(amount)} ${_settings.currency}',
                  ),
                  _detailRow(
                    'العمولة',
                    '${_formatMoney(fee)} ${_settings.currency}',
                  ),
                  _detailRow(
                    'الإجمالي المخصوم',
                    '${_formatMoney(total)} ${_settings.currency}',
                    emphasize: true,
                  ),
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context, false),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            side: BorderSide(color: AppTheme.border),
                          ),
                          child: const Text('إلغاء'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(context, true),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('تأكيد الإرسال'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    return result ?? false;
  }

  Widget _detailRow(
    String label,
    String value, {
    bool emphasize = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: Colors.black.withOpacity(0.58),
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: emphasize ? FontWeight.w800 : FontWeight.w700,
              color: emphasize ? AppTheme.primary : Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, textDirection: TextDirection.rtl),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String _withdrawRequestErrorMessage(Object error) {
    final raw = error.toString();

    if (raw.contains('الرصيد المتاح للسحب غير كافي') ||
        raw.contains('الرصيد المتاح لا يغطي')) {
      return 'الرصيد المتاح لا يغطي مبلغ السحب.';
    }

    if (raw.contains('مبلغ السحب أقل من الحد الأدنى')) {
      return 'مبلغ السحب أقل من الحد الأدنى المسموح.';
    }

    if (raw.contains('مبلغ السحب غير صحيح')) {
      return 'اكتب مبلغ سحب صحيح.';
    }

    if (raw.contains('يجب تسجيل الدخول')) {
      return 'يجب تسجيل الدخول أولاً.';
    }

    if (raw.contains('Could not find the function') ||
        raw.contains('request_wallet_withdrawal') &&
            raw.contains('not found')) {
      return 'دالة السحب غير موجودة في قاعدة البيانات. نفّذ تحديث قاعدة البيانات الخاص بالسحب أولاً.';
    }

    if (raw.contains('permission denied') ||
        raw.contains('row-level security') ||
        raw.contains('violates row-level security')) {
      return 'صلاحيات السحب غير مكتملة في قاعدة البيانات.';
    }

    return 'تعذر تسجيل طلب السحب حالياً.';
  }

  List<_WalletTransaction> get _filteredTransactions {
    final myId = _walletOwnerUserId;

    switch (_historyFilter) {
      case 'sent':
        return _transactions.where((e) => e.isSentBy(myId)).toList();
      case 'received':
        return _transactions.where((e) => e.isReceivedBy(myId)).toList();
      case 'withdrawal':
        return _transactions
            .where(
              (e) => e.type == 'withdrawal' || e.type == 'withdraw_request' || e.type == 'withdraw',
            )
            .toList();
      case 'pending':
        return _transactions.where((e) => e.status == 'pending').toList();
      default:
        return _transactions;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: AppTheme.background,
          scrolledUnderElevation: 0,
          centerTitle: true,
          toolbarHeight: 48,
          leading: IconButton(
            tooltip: 'رجوع',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
          ),
          title: const Text(
            'المحفظة',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _isRefreshing ? null : () => _loadWalletData(silent: true),
              icon: _isRefreshing
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.1,
                        color: AppTheme.primary,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _isLoading
            ? Center(
                child: CircularProgressIndicator(color: AppTheme.primary),
              )
            : _walletAccessBlocked
                ? _buildBlockedWalletView()
                : RefreshIndicator(
                    color: AppTheme.primary,
                    onRefresh: () => _loadWalletData(silent: true),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 96),
                      children: [
                        _buildHero(),
                        if (_softError != null) ...[
                          const SizedBox(height: 9),
                          _buildSoftError(),
                        ],
                        const SizedBox(height: 9),
                        _buildTabBar(),
                        const SizedBox(height: 9),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          child: KeyedSubtree(
                            key: ValueKey<int>(_tabIndex),
                            child: _buildTabBody(),
                          ),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  Widget _buildBlockedWalletView() {
    return SafeArea(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
              boxShadow: AppTheme.softShadow,
            ),
            child: Column(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF4E8),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.lock_outline_rounded,
                    size: 30,
                    color: Color(0xFFCC8B16),
                  ),
                ),
                const SizedBox(height: 11),
                const Text(
                  'الوصول إلى المحفظة غير مفعل لهذا الحساب',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _accessState.employeeName.trim().isEmpty
                      ? 'هذا الحساب لا يملك صلاحية الوصول إلى المحفظة.'
                      : 'صلاحية المحفظة غير مفعلة لحساب ${_accessState.employeeName}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.2,
                    height: 1.8,
                    color: Colors.black.withOpacity(0.60),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 11),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    children: const [
                      _BlockedInfoRow(
                        icon: Icons.shopping_bag_outlined,
                        label: 'الطلبات',
                        value: 'مفعل',
                      ),
                      SizedBox(height: 10),
                      _BlockedInfoRow(
                        icon: Icons.account_balance_wallet_outlined,
                        label: 'المحفظة',
                        value: 'غير مفعل',
                      ),
                      SizedBox(height: 10),
                      _BlockedInfoRow(
                        icon: Icons.bar_chart_rounded,
                        label: 'التقارير',
                        value: 'غير مفعل',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('رجوع'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHero() {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            AppTheme.primary,
            AppTheme.primary.withOpacity(0.76),
            const Color(0xFF101625),
          ],
        ),
        boxShadow: AppTheme.softShadow,
      ),
      child: Stack(
        children: [
          Positioned(
            top: -10,
            left: -5,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.08),
              ),
            ),
          ),
          Positioned(
            bottom: -28,
            right: -22,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.05),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.account_balance_wallet_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'الرصيد المتاح',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white70,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _account.fullName.isEmpty ? 'حساب المحفظة' : _account.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${_formatMoney(_account.availableBalance)} ${_settings.currency}',
                  style: const TextStyle(
                    fontSize: 28,
                    height: 1,
                    color: _walletAmountGreen,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.8,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'الرصيد المتاح للعمليات المالية داخل التطبيق',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white.withOpacity(0.82),
                ),
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: _HeroMetric(
                      label: 'الأرباح الكلية',
                      value: _formatMoney(_account.totalEarned),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeroMetric(
                      label: 'الأرباح المعلقة',
                      value: _formatMoney(_account.pendingBalance),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: _HeroActionButton(
                      icon: Icons.swap_horiz_rounded,
                      label: 'تحويل',
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeroActionButton(
                      icon: Icons.south_west_rounded,
                      label: 'طلب سحب',
                      onTap: () => setState(() => _tabIndex = 2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeroActionButton(
                      icon: Icons.receipt_long_rounded,
                      label: 'السجل',
                      onTap: () => setState(() => _tabIndex = 3),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSoftError() {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFD6AE)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: Color(0xFFBA6B00)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _softError ?? '',
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFF8A4F00),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    final items = <Map<String, dynamic>>[
      {
        'icon': Icons.grid_view_rounded,
        'label': 'نظرة عامة',
      },
      {
        'icon': Icons.send_rounded,
        'label': 'تحويل',
      },
      {
        'icon': Icons.chat_bubble_rounded,
        'label': 'السحب والدعم',
      },
      {
        'icon': Icons.history_rounded,
        'label': 'السجل',
      },
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        children: List.generate(items.length, (index) {
          final item = items[index];
          final selected = _tabIndex == index;

          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _tabIndex = index),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: selected ? AppTheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item['icon'] as IconData,
                      size: 16,
                      color: selected ? Colors.white : Colors.black54,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item['label'] as String,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : Colors.black87,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildTabBody() {
    switch (_tabIndex) {
      case 1:
        return _buildTransferSection();
      case 2:
        return _buildWithdrawAndChatSection();
      case 3:
        return _buildHistorySection();
      default:
        return _buildOverviewSection();
    }
  }

  Widget _buildOverviewSection() {
    final myId = _walletOwnerUserId;
    final recent = _transactions.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionShell(
          title: 'ملخص مالي',
          subtitle: 'قراءة مختصرة لأرصدة المحفظة',
          child: Row(
            children: [
              Expanded(
                child: _StatBlock(
                  icon: Icons.trending_up_rounded,
                  title: 'الأرباح الكلية',
                  value: _formatMoney(_account.totalEarned),
                  suffix: _settings.currency,
                  emphasize: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatBlock(
                  icon: Icons.timelapse_rounded,
                  title: 'الأرباح المعلقة',
                  value: _formatMoney(_account.pendingBalance),
                  suffix: _settings.currency,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 11),
        _SectionShell(
          title: 'أحدث الحركات',
          subtitle: 'أحدث الحركات المسجلة على حسابك',
          trailing: TextButton(
            onPressed: () => setState(() => _tabIndex = 3),
            child: const Text('عرض الكل'),
          ),
          child: recent.isEmpty
              ? const _EmptyPanel(
                  icon: Icons.receipt_long_rounded,
                  title: 'لا توجد حركات حالياً',
                  subtitle:
                      'تظهر هنا أحدث الحركات بعد إرسالها أو مراجعتها.',
                )
              : Column(
                  children: List.generate(recent.length, (index) {
                    final tx = recent[index];
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: index == recent.length - 1 ? 0 : 10,
                      ),
                      child: _TransactionTile(
                        transaction: tx,
                        currentUserId: myId,
                        currency: _settings.currency,
                      ),
                    );
                  }),
                ),
        ),
      ],
    );
  }

  Widget _buildTransferSection() {
    return _SectionShell(
      title: 'تحويل رصيد',
      subtitle: 'أدخل معرّف المستلم للتحقق من الحساب قبل التحويل.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InputShell(
            label: 'معرّف المستلم',
            hint: 'أدخل معرّف الحساب',
            controller: _usernameController,
            textInputAction: TextInputAction.next,
            prefixIcon: Icons.alternate_email_rounded,
          ),
          if (_isResolvingUser) ...[
            const SizedBox(height: 5),
            LinearProgressIndicator(
              minHeight: 4,
              color: AppTheme.primary,
              backgroundColor: AppTheme.primary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(999),
            ),
          ],
          if (_lookupError != null) ...[
            const SizedBox(height: 5),
            _StatusHint(
              icon: Icons.error_outline_rounded,
              text: _lookupError!,
              color: const Color(0xFFC44949),
              background: const Color(0xFFFFF1F1),
              border: const Color(0xFFFFD5D5),
            ),
          ],
          if (_recipient != null) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFF6FBFF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFD8ECFF)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppTheme.primary.withOpacity(0.12),
                    child: Text(
                      _recipient!.initials,
                      style: TextStyle(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _recipient!.fullName,
                          style: const TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '@${_recipient!.username}',
                          style: TextStyle(
                            fontSize: 10.8,
                            color: Colors.black.withOpacity(0.56),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.verified_rounded,
                    color: Color(0xFF21A067),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 11),
          _InputShell(
            label: 'مبلغ التحويل',
            hint: 'اكتب مبلغ التحويل',
            controller: _transferAmountController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            prefixIcon: Icons.payments_outlined,
          ),
          const SizedBox(height: 11),
          _InputShell(
            label: 'ملاحظة التحويل',
            hint: 'اكتب ملاحظة عند الحاجة',
            controller: _transferNoteController,
            maxLines: 3,
            prefixIcon: Icons.notes_rounded,
          ),
          const SizedBox(height: 11),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              children: [
                _summaryLine(
                  'المبلغ',
                  '${_formatMoney(_transferAmountValue)} ${_settings.currency}',
                ),
                const SizedBox(height: 5),
                _summaryLine(
                  _settings.feeType == 'percent'
                      ? 'العمولة (${_settings.feeValue.toStringAsFixed(2)}%)'
                      : 'العمولة الثابتة',
                  '${_formatMoney(_transferFee)} ${_settings.currency}',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1),
                ),
                _summaryLine(
                  'الإجمالي المخصوم',
                  '${_formatMoney(_transferTotalDeduction)} ${_settings.currency}',
                  emphasize: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isSubmittingTransfer ? null : _submitTransfer,
              icon: _isSubmittingTransfer
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(
                _isSubmittingTransfer
                    ? 'جارٍ إرسال الطلب...'
                    : 'إرسال طلب التحويل',
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWithdrawAndChatSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionShell(
          title: 'طلب سحب',
          subtitle: 'حدد المبلغ وأرسل طلب السحب للإدارة.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StatusHint(
                icon: Icons.bolt_rounded,
                text:
                    'الحد الأدنى للسحب: ${_formatMoney(_settings.minWithdrawAmount)} ${_settings.currency}',
                color: const Color(0xFF0057B8),
                background: const Color(0xFFEFF6FF),
                border: const Color(0xFFD8E9FF),
              ),
              const SizedBox(height: 11),
              _InputShell(
                label: 'مبلغ السحب',
                hint: 'اكتب مبلغ السحب المطلوب',
                controller: _withdrawAmountController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                prefixIcon: Icons.currency_exchange_rounded,
              ),
              const SizedBox(height: 11),
              _WithdrawMethodDropdown(
                value: _withdrawMethod,
                methods: _walletWithdrawMethods,
                onChanged: (value) {
                  if (value == null || value == _withdrawMethod) return;
                  setState(() {
                    _withdrawMethod = value;
                    _withdrawDestinationController.clear();
                    _withdrawCardHolderController.clear();
                  });
                },
              ),
              const SizedBox(height: 11),
              _InputShell(
                label: _selectedWithdrawMethod.destinationLabel,
                hint: _selectedWithdrawMethod.destinationHint,
                controller: _withdrawDestinationController,
                keyboardType: _withdrawDestinationKeyboardType,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(
                    _withdrawDestinationMaxLength,
                  ),
                ],
                prefixIcon: _selectedWithdrawMethod.key == 'master_card'
                    ? Icons.credit_card_rounded
                    : Icons.phone_android_rounded,
              ),
              if (_selectedWithdrawMethod.key == 'master_card' ||
                  _selectedWithdrawMethod.key == 'super_key') ...[
                const SizedBox(height: 11),
                _InputShell(
                  label: _selectedWithdrawMethod.key == 'super_key'
                      ? 'اسم صاحب الحساب'
                      : 'اسم حامل البطاقة',
                  hint: _selectedWithdrawMethod.key == 'super_key'
                      ? 'اكتب اسم صاحب حساب سوبر كي'
                      : 'اكتب الاسم كما يظهر على البطاقة',
                  controller: _withdrawCardHolderController,
                  keyboardType: TextInputType.name,
                  textInputAction: TextInputAction.next,
                  prefixIcon: Icons.person_outline_rounded,
                ),
              ],
              const SizedBox(height: 11),
              _InputShell(
                label: 'ملاحظة السحب',
                hint: 'اكتب ملاحظة إضافية عند الحاجة',
                controller: _withdrawNoteController,
                maxLines: 3,
                prefixIcon: Icons.chat_outlined,
              ),
              const SizedBox(height: 9),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed:
                      _isSubmittingWithdraw ? null : _submitWithdrawRequest,
                  icon: _isSubmittingWithdraw
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.south_west_rounded),
                  label: Text(
                    _isSubmittingWithdraw
                        ? 'جارٍ إرسال الطلب...'
                        : 'تقديم طلب السحب',
                  ),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 11),
        _SectionShell(
          title: 'الدعم المالي',
          subtitle: 'متابعة طلبات السحب والاستفسارات المالية.',
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E9F7)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'مركز المتابعة',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'تظهر هنا رسائل المتابعة بينك وبين الإدارة.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.black.withOpacity(0.56),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _MiniBadge(
                      label: '${_messages.length} رسالة',
                      color: AppTheme.primary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              Container(
                height: 280,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: _messages.isEmpty
                    ? const _EmptyPanel(
                        icon: Icons.forum_rounded,
                        title: 'لا توجد رسائل حالياً',
                        subtitle:
                            'يمكنك إرسال استفسار أو مرفق عند الحاجة إلى متابعة مالية.',
                      )
                    : ListView.separated(
                        itemCount: _messages.length,
                        reverse: false,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 5),
                        itemBuilder: (context, index) {
                          return _MessageBubble(message: _messages[index]);
                        },
                      ),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: _StatusHint(
                      icon: Icons.image_rounded,
                      text: 'يمكن إرفاق رسالة أو صورة لدعم طلبك.',
                      color: const Color(0xFF0B67C2),
                      background: const Color(0xFFF1F7FF),
                      border: const Color(0xFFDCEAFF),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _InputShell(
                      label: 'نص الرسالة',
                      hint: 'اكتب تفاصيل المتابعة هنا',
                      controller: _chatMessageController,
                      maxLines: 3,
                      minLines: 1,
                      prefixIcon: Icons.mode_comment_outlined,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 58,
                    width: 58,
                    child: OutlinedButton(
                      onPressed: _isSendingChat ? null : _openImageMessageSheet,
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppTheme.border),
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black87,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Icon(Icons.image_outlined),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 58,
                    width: 58,
                    child: ElevatedButton(
                      onPressed: _isSendingChat ? null : _sendChatMessage,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _isSendingChat
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistorySection() {
    final filters = <Map<String, String>>[
      {'key': 'all', 'label': 'الكل'},
      {'key': 'sent', 'label': 'صادر'},
      {'key': 'received', 'label': 'وارد'},
      {'key': 'withdrawal', 'label': 'سحب'},
      {'key': 'pending', 'label': 'معلّق'},
    ];

    final myId = _walletOwnerUserId;

    return _SectionShell(
      title: 'سجل الحركات المالية',
      subtitle: 'سجل الحركات المالية الخاصة بحسابك',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: filters.map((filter) {
              final selected = _historyFilter == filter['key'];

              return GestureDetector(
                onTap: () => setState(() => _historyFilter = filter['key']!),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? AppTheme.primary : AppTheme.surfaceSoft,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected ? AppTheme.primary : AppTheme.border,
                    ),
                  ),
                  child: Text(
                    filter['label']!,
                    style: TextStyle(
                      fontSize: 10.8,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : Colors.black87,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 11),
          if (_filteredTransactions.isEmpty)
            const _EmptyPanel(
              icon: Icons.history_rounded,
              title: 'لا توجد نتائج مطابقة',
              subtitle: 'لا توجد حركات مالية ضمن هذا التصنيف.',
            )
          else
            Column(
              children: List.generate(_filteredTransactions.length, (index) {
                final tx = _filteredTransactions[index];
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: index == _filteredTransactions.length - 1 ? 0 : 10,
                  ),
                  child: _TransactionTile(
                    transaction: tx,
                    currentUserId: myId,
                    currency: _settings.currency,
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }

  Widget _summaryLine(
    String label,
    String value, {
    bool emphasize = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Colors.black.withOpacity(0.58),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: emphasize ? FontWeight.w900 : FontWeight.w800,
            color: emphasize ? AppTheme.primary : Colors.black87,
          ),
        ),
      ],
    );
  }

  String _displayNameFromAuth() {
    final metadata =
        supabase.auth.currentUser?.userMetadata ?? <String, dynamic>{};

    return _firstNonEmpty([
          metadata['full_name'],
          metadata['name'],
          metadata['username'],
          metadata['phone'],
          supabase.auth.currentUser?.email,
        ]) ??
        'صاحب الحساب';
  }

  double _parseAmount(String value) {
    final normalized = value.replaceAll(',', '').trim();
    return double.tryParse(normalized) ?? 0;
  }

  String _formatMoney(num value) {
    final integer = value.round().toString();
    final buffer = StringBuffer();

    for (int i = 0; i < integer.length; i++) {
      final positionFromEnd = integer.length - i;
      buffer.write(integer[i]);
      if (positionFromEnd > 1 && positionFromEnd % 3 == 1) {
        buffer.write(',');
      }
    }

    return buffer.toString();
  }

  String? _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = _stringFromAny(value).trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  String _stringFromAny(dynamic value) {
    if (value == null) return '';
    return value.toString();
  }
}

class _SectionShell extends StatelessWidget {
  const _SectionShell({
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 13, 13, 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 10.8,
                        color: Colors.black.withOpacity(0.56),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 9),
          child,
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.10)),
      ),
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: Colors.white.withOpacity(0.76),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 15.5,
                height: 1.05,
                color: _walletAmountGreen,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Ink(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(height: 5),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({
    required this.icon,
    required this.title,
    required this.value,
    required this.suffix,
    this.emphasize = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final String suffix;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
      decoration: BoxDecoration(
        color: emphasize
            ? AppTheme.primary.withOpacity(0.08)
            : AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: emphasize
              ? AppTheme.primary.withOpacity(0.18)
              : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            color: emphasize ? AppTheme.primary : Colors.black87,
            size: 16,
          ),
          const SizedBox(height: 9),
          Text(
            title,
            style: TextStyle(
              fontSize: 10.8,
              color: Colors.black.withOpacity(0.6),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    color: emphasize ? AppTheme.primary : Colors.black87,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  suffix,
                  style: TextStyle(
                    fontSize: 10.8,
                    color: Colors.black.withOpacity(0.56),
                    fontWeight: FontWeight.w700,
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

class _WalletWithdrawMethod {
  const _WalletWithdrawMethod({
    required this.key,
    required this.label,
    required this.icon,
    required this.destinationLabel,
    required this.destinationHint,
  });

  final String key;
  final String label;
  final IconData icon;
  final String destinationLabel;
  final String destinationHint;
}

const List<_WalletWithdrawMethod> _walletWithdrawMethods =
    <_WalletWithdrawMethod>[
  _WalletWithdrawMethod(
    key: 'zain_cash',
    label: 'زين كاش',
    icon: Icons.account_balance_wallet_rounded,
    destinationLabel: 'رقم الهاتف',
    destinationHint: 'أدخل رقم هاتف زين كاش',
  ),
  _WalletWithdrawMethod(
    key: 'master_card',
    label: 'ماستر كارد',
    icon: Icons.credit_card_rounded,
    destinationLabel: 'رقم البطاقة',
    destinationHint: 'أدخل رقم بطاقة ماستر كارد',
  ),
  _WalletWithdrawMethod(
    key: 'super_key',
    label: 'سوبر كي',
    icon: Icons.phone_android_rounded,
    destinationLabel: 'رقم الهاتف',
    destinationHint: 'أدخل رقم هاتف سوبر كي',
  ),
];

class _WithdrawMethodDropdown extends StatelessWidget {
  const _WithdrawMethodDropdown({
    required this.value,
    required this.methods,
    required this.onChanged,
  });

  final String value;
  final List<_WalletWithdrawMethod> methods;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      dropdownColor: Colors.white,
      icon: const Icon(Icons.keyboard_arrow_down_rounded),
      decoration: InputDecoration(
        labelText: 'طريقة السحب',
        prefixIcon: const Icon(Icons.payments_rounded, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
        ),
        isDense: true,
        labelStyle: const TextStyle(fontSize: 12.5),
        filled: true,
        fillColor: AppTheme.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 13,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppTheme.primary, width: 1.15),
        ),
      ),
      items: methods.map((method) {
        return DropdownMenuItem<String>(
          value: method.key,
          child: Row(
            children: [
              Icon(
                method.icon,
                size: 18,
                color: Colors.black.withOpacity(0.64),
              ),
              const SizedBox(width: 8),
              Text(
                method.label,
                style: const TextStyle(
                  fontSize: 12.3,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      }).toList(),
      onChanged: onChanged,
    );
  }
}

class _InputShell extends StatelessWidget {
  const _InputShell({
    required this.label,
    required this.hint,
    required this.controller,
    required this.prefixIcon,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.maxLines = 1,
    this.minLines,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final IconData prefixIcon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final int? minLines;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      minLines: minLines,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(prefixIcon, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
        ),
        isDense: true,
        labelStyle: const TextStyle(fontSize: 12.5),
        hintStyle: TextStyle(
          fontSize: 12,
          color: Colors.black.withOpacity(0.38),
          fontWeight: FontWeight.w500,
        ),
        filled: true,
        fillColor: AppTheme.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 13,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppTheme.primary, width: 1.15),
        ),
      ),
    );
  }
}

class _StatusHint extends StatelessWidget {
  const _StatusHint({
    required this.icon,
    required this.text,
    required this.color,
    required this.background,
    required this.border,
  });

  final IconData icon;
  final String text;
  final Color color;
  final Color background;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 10.8,
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 28, color: Colors.black45),
          const SizedBox(height: 5),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.2,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.8,
              color: Colors.black.withOpacity(0.58),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    required this.transaction,
    required this.currentUserId,
    required this.currency,
  });

  final _WalletTransaction transaction;
  final String currentUserId;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final isOutgoing = transaction.senderUserId == currentUserId;

    final icon = transaction.type == 'withdrawal' ||
            transaction.type == 'withdraw_request' ||
            transaction.type == 'withdraw'
        ? Icons.south_west_rounded
        : (isOutgoing
            ? Icons.north_east_rounded
            : Icons.south_west_rounded);

    final accent = transaction.status == 'completed'
        ? const Color(0xFF169A5A)
        : transaction.status == 'rejected'
            ? const Color(0xFFC44949)
            : const Color(0xFFCC8B16);

    final title = transaction.displayTitle(currentUserId);
    final subtitle = transaction.displaySubtitle(currentUserId);

    final amountLabel = transaction.type == 'withdrawal' ||
            transaction.type == 'withdraw_request' ||
            transaction.type == 'withdraw'
        ? '- ${_format(transaction.totalDeduction)} $currency'
        : isOutgoing
            ? '- ${_format(transaction.totalDeduction)} $currency'
            : '+ ${_format(transaction.amount)} $currency';

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: accent.withOpacity(0.10),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: accent),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.black.withOpacity(0.56),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _MiniBadge(
                      label: transaction.statusLabel,
                      color: accent,
                    ),
                    Text(
                      transaction.formattedDate,
                      style: TextStyle(
                        fontSize: 10.8,
                        color: Colors.black.withOpacity(0.45),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amountLabel,
            textAlign: TextAlign.left,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: isOutgoing
                  ? Colors.black87
                  : const Color(0xFF169A5A),
            ),
          ),
        ],
      ),
    );
  }

  String _format(num value) {
    final integer = value.round().toString();
    final buffer = StringBuffer();

    for (int i = 0; i < integer.length; i++) {
      final positionFromEnd = integer.length - i;
      buffer.write(integer[i]);
      if (positionFromEnd > 1 && positionFromEnd % 3 == 1) {
        buffer.write(',');
      }
    }

    return buffer.toString();
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final _WalletMessage message;

  @override
  Widget build(BuildContext context) {
    final isUser = message.senderType == 'user';
    final alignment = isUser ? Alignment.centerRight : Alignment.centerLeft;
    final bubbleColor = isUser ? AppTheme.primary : Colors.white;
    final textColor = isUser ? Colors.white : Colors.black87;
    final borderColor = isUser ? AppTheme.primary : AppTheme.border;
    final hasText = message.message.trim().isNotEmpty;
    final hasImage = message.imageUrl.trim().isNotEmpty;

    return Align(
      alignment: alignment,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 255),
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: isUser ? null : AppTheme.softShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasImage) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 1.15,
                  child: Image.network(
                    message.imageUrl,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return Container(
                        color: isUser
                            ? Colors.white.withOpacity(0.14)
                            : AppTheme.surfaceSoft,
                        child: const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    },
                    errorBuilder: (_, __, ___) => Container(
                      color: isUser
                          ? Colors.white.withOpacity(0.14)
                          : AppTheme.surfaceSoft,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.broken_image_outlined,
                            color: isUser ? Colors.white70 : Colors.black45,
                            size: 26,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'تعذر عرض الصورة',
                            style: TextStyle(
                              fontSize: 11,
                              color: isUser ? Colors.white70 : Colors.black54,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (hasImage && hasText) const SizedBox(height: 5),
            if (hasText)
              Text(
                message.message,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.45,
                  color: textColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (hasImage || hasText) const SizedBox(height: 5),
            Text(
              message.formattedDate,
              style: TextStyle(
                fontSize: 10.5,
                color: isUser
                    ? Colors.white.withOpacity(0.78)
                    : Colors.black.withOpacity(0.45),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlockedInfoRow extends StatelessWidget {
  const _BlockedInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppTheme.primary.withOpacity(0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 16, color: AppTheme.primary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.2,
            fontWeight: FontWeight.w900,
            color: value == 'مفعل'
                ? const Color(0xFF169A5A)
                : const Color(0xFFC44949),
          ),
        ),
      ],
    );
  }
}

class _EmployeeWalletAccessState {
  const _EmployeeWalletAccessState({
    required this.isEmployee,
    required this.ownerUserId,
    required this.canViewWallet,
    required this.employeeName,
  });

  const _EmployeeWalletAccessState.owner()
      : isEmployee = false,
        ownerUserId = '',
        canViewWallet = true,
        employeeName = '';

  final bool isEmployee;
  final String ownerUserId;
  final bool canViewWallet;
  final String employeeName;
}

class _WalletAccount {
  const _WalletAccount({
    required this.fullName,
    required this.username,
    required this.balance,
    required this.availableBalance,
    required this.pendingBalance,
    required this.lockedBalance,
    required this.totalEarned,
  });

  final String fullName;
  final String username;
  final double balance;
  final double availableBalance;
  final double pendingBalance;
  final double lockedBalance;
  final double totalEarned;

  factory _WalletAccount.empty() {
    return const _WalletAccount(
      fullName: '',
      username: '',
      balance: 0,
      availableBalance: 0,
      pendingBalance: 0,
      lockedBalance: 0,
      totalEarned: 0,
    );
  }

  _WalletAccount copyWith({
    String? fullName,
    String? username,
    double? balance,
    double? availableBalance,
    double? pendingBalance,
    double? lockedBalance,
    double? totalEarned,
  }) {
    return _WalletAccount(
      fullName: fullName ?? this.fullName,
      username: username ?? this.username,
      balance: balance ?? this.balance,
      availableBalance: availableBalance ?? this.availableBalance,
      pendingBalance: pendingBalance ?? this.pendingBalance,
      lockedBalance: lockedBalance ?? this.lockedBalance,
      totalEarned: totalEarned ?? this.totalEarned,
    );
  }

  factory _WalletAccount.fromMap(
    Map<String, dynamic>? map, {
    String fallbackName = '',
    String fallbackUsername = '',
  }) {
    final data = map ?? <String, dynamic>{};

    return _WalletAccount(
      fullName: _readString(
        data,
        ['full_name', 'name'],
        fallback: fallbackName,
      ),
      username: _readString(
        data,
        ['username'],
        fallback: fallbackUsername,
      ),
      balance: _readDouble(data, ['balance']),
      availableBalance: _readDouble(
        data,
        ['available_balance', 'balance'],
      ),
      pendingBalance: _readDouble(data, ['pending_balance']),
      lockedBalance: _readDouble(data, ['locked_balance']),
      totalEarned: _readDouble(
        data,
        ['total_earned', 'earnings_total'],
      ),
    );
  }
}

class _WalletSettings {
  const _WalletSettings({
    required this.currency,
    required this.feeType,
    required this.feeValue,
    required this.minWithdrawAmount,
  });

  final String currency;
  final String feeType;
  final double feeValue;
  final double minWithdrawAmount;

  factory _WalletSettings.defaults() {
    return const _WalletSettings(
      currency: 'IQD',
      feeType: 'fixed',
      feeValue: 0,
      minWithdrawAmount: 0,
    );
  }

  factory _WalletSettings.fromMap(Map<String, dynamic>? map) {
    final data = map ?? <String, dynamic>{};

    return _WalletSettings(
      currency: _readString(data, ['currency'], fallback: 'IQD'),
      feeType: _readString(
        data,
        ['fee_type'],
        fallback: 'fixed',
      ).toLowerCase(),
      feeValue: _readDouble(data, ['fee_value', 'transfer_fee_value']),
      minWithdrawAmount: _readDouble(
        data,
        ['min_withdraw_amount', 'minimum_withdraw_amount'],
      ),
    );
  }
}

class _WalletLookupUser {
  const _WalletLookupUser({
    required this.id,
    required this.username,
    required this.fullName,
  });

  final String id;
  final String username;
  final String fullName;

  String get initials {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();

    if (parts.isEmpty) return '?';

    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }

    return '${parts[0].substring(0, 1)}${parts[1].substring(0, 1)}'
        .toUpperCase();
  }

  factory _WalletLookupUser.fromMap(Map<String, dynamic> map) {
    return _WalletLookupUser(
      id: _readString(map, ['id']),
      username: _readString(map, ['username']),
      fullName: _readString(
        map,
        ['full_name', 'name'],
        fallback: 'مستخدم',
      ),
    );
  }
}

class _WalletTransaction {
  const _WalletTransaction({
    required this.id,
    required this.userId,
    required this.senderUserId,
    required this.receiverUserId,
    required this.senderName,
    required this.receiverName,
    required this.senderUsername,
    required this.receiverUsername,
    required this.type,
    required this.amount,
    required this.fee,
    required this.totalDeduction,
    required this.status,
    required this.note,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String senderUserId;
  final String receiverUserId;
  final String senderName;
  final String receiverName;
  final String senderUsername;
  final String receiverUsername;
  final String type;
  final double amount;
  final double fee;
  final double totalDeduction;
  final String status;
  final String note;
  final DateTime? createdAt;

  bool isSentBy(String currentUserId) => senderUserId == currentUserId;
  bool isReceivedBy(String currentUserId) => receiverUserId == currentUserId;

  String get statusLabel {
    switch (status) {
      case 'completed':
        return 'معتمد';
      case 'rejected':
        return 'مرفوض';
      case 'processing':
        return 'قيد التنفيذ';
      default:
        return 'قيد المراجعة';
    }
  }

  String get formattedDate {
    final date = createdAt;
    if (date == null) return '--';

    return '${date.year}/${_two(date.month)}/${_two(date.day)} • ${_two(date.hour)}:${_two(date.minute)}';
  }

  String displayTitle(String currentUserId) {
    if (type == 'withdrawal' || type == 'withdraw_request' || type == 'withdraw') {
      return 'طلب سحب';
    }

    if (senderUserId == currentUserId) {
      return receiverName.isNotEmpty
          ? 'تحويل إلى $receiverName'
          : 'تحويل صادر';
    }

    if (receiverUserId == currentUserId) {
      return senderName.isNotEmpty
          ? 'تحويل من $senderName'
          : 'تحويل وارد';
    }

    return 'حركة مالية';
  }

  String displaySubtitle(String currentUserId) {
    if (type == 'withdrawal' || type == 'withdraw_request' || type == 'withdraw') {
      return note.trim().isNotEmpty
          ? note
          : 'تم تسجيل طلب السحب لدى الإدارة.';
    }

    if (senderUserId == currentUserId) {
      return receiverUsername.isNotEmpty
          ? '@$receiverUsername'
          : 'مستلم غير محدد';
    }

    if (receiverUserId == currentUserId) {
      return senderUsername.isNotEmpty
          ? '@$senderUsername'
          : 'مرسل غير محدد';
    }

    return note.trim().isNotEmpty ? note : 'لا توجد ملاحظة';
  }

  factory _WalletTransaction.fromMap(Map<String, dynamic> map) {
    return _WalletTransaction(
      id: _readString(map, ['id']),
      userId: _readString(map, ['user_id']),
      senderUserId: _readString(map, ['sender_user_id']),
      receiverUserId: _readString(map, ['receiver_user_id']),
      senderName: _readString(map, ['sender_name']),
      receiverName: _readString(map, ['receiver_name']),
      senderUsername: _readString(map, ['sender_username']),
      receiverUsername: _readString(map, ['receiver_username']),
      type: _readString(map, ['tx_type', 'type'], fallback: 'transfer'),
      amount: _readDouble(map, ['amount']),
      fee: _readDouble(map, ['fee']),
      totalDeduction: _readDouble(
        map,
        ['total_deduction', 'amount'],
      ),
      status: _readString(map, ['status'], fallback: 'pending'),
      note: _readString(map, ['note', 'message']),
      createdAt: _readDate(map['created_at']),
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}

class _WalletMessage {
  const _WalletMessage({
    required this.message,
    required this.senderType,
    required this.imageUrl,
    required this.createdAt,
  });

  final String message;
  final String senderType;
  final String imageUrl;
  final DateTime? createdAt;

  String get formattedDate {
    final date = createdAt;
    if (date == null) return '--';

    return '${date.year}/${_two(date.month)}/${_two(date.day)} ${_two(date.hour)}:${_two(date.minute)}';
  }

  factory _WalletMessage.fromMap(Map<String, dynamic> map) {
    return _WalletMessage(
      message: _readString(map, ['message']),
      senderType: _normalizeSenderType(_readString(map, ['sender_type'], fallback: 'user')),
      imageUrl: _readString(map, ['image_url', 'media_url', 'attachment_url']),
      createdAt: _readDate(map['created_at']),
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}


String _normalizeSenderType(String value) {
  final normalized = value.trim().toLowerCase();
  if (normalized == 'admin' || normalized == 'administrator') return 'admin';
  if (normalized == 'system') return 'system';
  return 'user';
}

bool _readBool(
  Map<String, dynamic> map,
  List<String> keys, {
  bool fallback = false,
}) {
  for (final key in keys) {
    final value = map[key];
    if (value == null) continue;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = value.toString().trim().toLowerCase();
    if (normalized == 'true' || normalized == '1' || normalized == 'yes') {
      return true;
    }
    if (normalized == 'false' || normalized == '0' || normalized == 'no') {
      return false;
    }
  }
  return fallback;
}

double _readDouble(
  Map<String, dynamic> map,
  List<String> keys, {
  double fallback = 0,
}) {
  for (final key in keys) {
    final value = map[key];
    if (value == null) continue;

    if (value is num) return value.toDouble();

    final parsed = double.tryParse(value.toString());
    if (parsed != null) return parsed;
  }

  return fallback;
}

String _readString(
  Map<String, dynamic> map,
  List<String> keys, {
  String fallback = '',
}) {
  for (final key in keys) {
    final value = map[key];
    if (value == null) continue;

    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }

  return fallback;
}

DateTime? _readDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}