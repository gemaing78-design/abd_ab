import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';

const List<BoxShadow> _kCardShadow = [
  BoxShadow(
    color: Color(0x12000000),
    blurRadius: 16,
    offset: Offset(0, 8),
  ),
];

const String _kSupportWhatsappNumber = '9647776997902';

Color _supportPageBackground() {
  return Color.alphaBlend(
    AppTheme.primary.withOpacity(0.055),
    AppTheme.surface,
  );
}

Color _supportPanelColor({double opacity = 0.025}) {
  return Color.alphaBlend(
    AppTheme.primary.withOpacity(opacity),
    AppTheme.surface,
  );
}

Color _supportActionTint({double opacity = 0.085}) {
  return Color.alphaBlend(
    AppTheme.primary.withOpacity(opacity),
    AppTheme.surface,
  );
}

enum _SupportEntryView {
  chooser,
  rizqSupport,
}

class SupportFab extends StatelessWidget {
  final VoidCallback onTap;

  const SupportFab({
    super.key,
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
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border),
            boxShadow: _kCardShadow,
          ),
          child: const Icon(
            Icons.support_agent_rounded,
            size: 22,
            color: AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}

class SupportPage extends StatefulWidget {
  final String? initialOrderId;
  final String? effectiveAccountUserId;
  final bool autoOpenTicket;

  const SupportPage({
    super.key,
    this.initialOrderId,
    this.effectiveAccountUserId,
    this.autoOpenTicket = false,
  });

  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  final TextEditingController _messageController = TextEditingController();

  bool _isLoading = true;
  bool _isSending = false;
  String? _loadError;

  String? _selectedConversationId;
  String _selectedIssueType = 'مشكلة عامة';

  List<String> _selectedOrderIds = [];
  List<_SupportConversationModel> _conversations = [];
  List<_OrderOptionModel> _orders = [];

  _SupportEntryView _entryView = _SupportEntryView.chooser;
  bool _didApplyInitialTicket = false;

  static const List<String> _issueTypes = [
    'مشكلة عامة',
    'تأخير بالطلب',
    'مشكلة بالتجهيز',
    'مشكلة بالتوصيل',
    'مشكلة بالمنتج',
    'مشكلة بالدفع',
  ];

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  String? get _currentUserId => supabase.auth.currentUser?.id;

  String get _accountScopeUserId {
    final forced = (widget.effectiveAccountUserId ?? '').trim();
    if (forced.isNotEmpty) return forced;
    return (_currentUserId ?? '').trim();
  }

  String get _currentUserName {
    final user = supabase.auth.currentUser;
    final meta = user?.userMetadata ?? const <String, dynamic>{};

    final candidates = [
      meta['full_name'],
      meta['fullName'],
      meta['name'],
      meta['username'],
      user?.phone,
      user?.email,
    ];

    for (final value in candidates) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return 'المستخدم';
  }

  String get _currentUserPhone {
    final user = supabase.auth.currentUser;
    final meta = user?.userMetadata ?? const <String, dynamic>{};

    final candidates = [
      user?.phone,
      meta['phone'],
      meta['phone_number'],
      meta['mobile'],
    ];

    for (final value in candidates) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  String get _currentUserEmail {
    final user = supabase.auth.currentUser;
    final meta = user?.userMetadata ?? const <String, dynamic>{};

    final candidates = [
      user?.email,
      meta['email'],
    ];

    for (final value in candidates) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  List<_OrderOptionModel> get _selectedOrders {
    final ids = _selectedOrderIds.toSet();
    final list = _orders.where((e) => ids.contains(e.id)).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  _OrderOptionModel? get _primarySelectedOrder {
    final selected = _selectedOrders;
    return selected.isEmpty ? null : selected.first;
  }

  String get _selectedOrdersSummary {
    final selected = _selectedOrders;
    if (selected.isEmpty) return 'ماكو طلب محدد حاليا';
    if (selected.length == 1) return selected.first.displayTitle;
    if (selected.length == 2) return 'تم تحديد طلبين';
    return 'تم تحديد ${selected.length} طلبات';
  }

  String get _selectedOrdersDetailsText {
    final selected = _selectedOrders;
    if (selected.isEmpty) return '';
    return selected.map((e) => '• ${e.displayTitle}').join('\n');
  }

  Future<void> _bootstrap() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      await Future.wait([
        _loadConversations(),
        _loadMyOrders(),
      ]);

      await _applyInitialTicketIfNeeded();

      if (!mounted) return;

      setState(() {
        if (_selectedConversationId == null &&
            _conversations.isNotEmpty &&
            !widget.autoOpenTicket) {
          _selectedConversationId = _conversations.first.id;
          if ((_conversations.first.relatedOrderId ?? '').trim().isNotEmpty) {
            _selectedOrderIds = [_conversations.first.relatedOrderId!];
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'تعذر تحميل بيانات الدعم: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _applyInitialTicketIfNeeded() async {
    if (_didApplyInitialTicket) return;
    _didApplyInitialTicket = true;

    final initialOrderId = (widget.initialOrderId ?? '').trim();
    if (initialOrderId.isEmpty) {
      if (widget.autoOpenTicket) {
        _entryView = _SupportEntryView.rizqSupport;
      }
      return;
    }

    _OrderOptionModel? targetOrder;
    for (final order in _orders) {
      if (order.id.trim() == initialOrderId) {
        targetOrder = order;
        break;
      }
    }

    if (targetOrder == null) {
      _loadError = 'تعذر فتح تذكرة لهذا الطلب لأنه غير تابع لهذا الحساب.';
      return;
    }

    _selectedOrderIds = <String>[targetOrder.id];
    _selectedIssueType = _issueTypes.first;

    final existing = _findReusableConversation(targetOrder.id);
    if (existing != null) {
      await _ensureConversationBelongsToCurrentUser(existing.id);
      _selectedConversationId = existing.id;
    }

    if (!widget.autoOpenTicket) return;

    _entryView = _SupportEntryView.rizqSupport;

    if (existing != null) return;

    final conversationId = await _createSupportConversationForOrder(targetOrder);
    _selectedConversationId = conversationId;
    await _loadConversations();
  }

  Future<void> _loadConversations() async {
    final userId = _accountScopeUserId;
    if (userId.trim().isEmpty) {
      _conversations = [];
      return;
    }

    try {
      final response = await supabase
          .from('support_conversations')
          .select()
          .eq('account_user_id', userId)
          .order('updated_at', ascending: false);

      final rows = (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      _conversations = rows
          .map(_SupportConversationModel.fromMap)
          .toList(growable: false);
    } catch (_) {
      _conversations = [];
    }
  }

  String _postgrestSafeValue(Object? value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(',', '')
        .replaceAll('(', '')
        .replaceAll(')', '')
        .replaceAll('"', '')
        .replaceAll("'", '');
  }

  bool _orderRowBelongsToCurrentUser(Map<String, dynamic> row) {
    final userId = _accountScopeUserId.trim();
    if (userId.isEmpty) return false;

    const idKeys = [
      'account_user_id',
      'created_by_user_id',
      'user_id',
      'auth_user_id',
      'owner_user_id',
      'sender_user_id',
    ];

    for (final key in idKeys) {
      final value = (row[key] ?? '').toString().trim();
      if (value.isNotEmpty && value == userId) return true;
    }

    return false;
  }

  List<Map<String, dynamic>> _dedupeOrderRows(
    Iterable<Map<String, dynamic>> rows,
  ) {
    final unique = <String, Map<String, dynamic>>{};
    var index = 0;

    for (final row in rows) {
      final id = (row['id'] ?? '').toString().trim();
      final key = id.isNotEmpty ? id : 'row_${index++}';
      unique[key] = row;
    }

    final list = unique.values.toList(growable: false);
    list.sort((a, b) {
      final aDate = DateTime.tryParse((a['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = DateTime.tryParse((b['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return list;
  }

  Future<List<Map<String, dynamic>>> _loadMyOrdersByColumn({
    required String column,
    required String userId,
  }) async {
    final safeUserId = _postgrestSafeValue(userId);
    if (safeUserId.isEmpty) return const <Map<String, dynamic>>[];

    try {
      final response = await supabase
          .from('customer_orders')
          .select()
          .eq(column, safeUserId)
          .order('created_at', ascending: false);

      return (response as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where(_orderRowBelongsToCurrentUser)
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  Future<void> _loadMyOrders() async {
    final userId = _accountScopeUserId.trim();

    if (userId.isEmpty) {
      _orders = [];
      return;
    }

    try {
      final rows = <Map<String, dynamic>>[];

      for (final column in const [
        'account_user_id',
        'created_by_user_id',
        'user_id',
        'owner_user_id',
      ]) {
        rows.addAll(
          await _loadMyOrdersByColumn(
            column: column,
            userId: userId,
          ),
        );
      }

      final matched = _dedupeOrderRows(rows);

      _orders = matched
          .map(_OrderOptionModel.fromMap)
          .where((e) => e.id.trim().isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      _orders = [];
    }
  }

  Future<void> _ensureConversationBelongsToCurrentUser(
    String conversationId,
  ) async {
    final userId = _accountScopeUserId.trim();
    final cleanConversationId = conversationId.trim();

    if (userId.isEmpty) {
      throw Exception('لا يوجد مستخدم مسجل دخول حاليا');
    }

    if (cleanConversationId.isEmpty) {
      throw Exception('تعذر تحديد محادثة الدعم');
    }

    final response = await supabase
        .from('support_conversations')
        .select('id')
        .eq('id', cleanConversationId)
        .eq('account_user_id', userId)
        .limit(1);

    final rows = (response as List).whereType<Map>().toList(growable: false);
    if (rows.isEmpty) {
      throw Exception('هذه المحادثة غير تابعة لهذا الحساب');
    }
  }

  Future<String> _createSupportConversationForOrder(
    _OrderOptionModel order,
  ) async {
    final authUserId = _currentUserId;
    final accountUserId = _accountScopeUserId;
    if (authUserId == null || authUserId.trim().isEmpty || accountUserId.isEmpty) {
      throw Exception('لا يوجد مستخدم مسجل دخول حاليا');
    }

    final orderId = order.id.trim();
    final orderIsVisibleForUser = _orders.any((item) => item.id == orderId);
    if (orderId.isEmpty || !orderIsVisibleForUser) {
      throw Exception('هذا الطلب غير تابع لهذا الحساب');
    }

    final existing = _findReusableConversation(orderId);
    if (existing != null) {
      await _ensureConversationBelongsToCurrentUser(existing.id);
      return existing.id;
    }

    final now = DateTime.now().toIso8601String();
    await supabase.from('support_conversations').insert({
      'account_user_id': accountUserId,
      'account_name': _currentUserName,
      'account_phone': _currentUserPhone.isEmpty ? null : _currentUserPhone,
      'account_email': _currentUserEmail.isEmpty ? null : _currentUserEmail,
      'related_order_id': orderId,
      'related_order_label': order.displayTitle,
      'status': 'open',
      'created_at': now,
      'updated_at': now,
    });

    await _loadConversations();

    final created = _findReusableConversation(orderId);
    if (created == null) {
      throw Exception('تعذر إنشاء المحادثة');
    }

    await _ensureConversationBelongsToCurrentUser(created.id);
    return created.id;
  }

  _SupportConversationModel? _findReusableConversation(String? relatedOrderId) {
    for (final item in _conversations) {
      if (item.status.toLowerCase() == 'closed') continue;

      if ((relatedOrderId ?? '').trim().isEmpty &&
          (item.relatedOrderId ?? '').trim().isEmpty) {
        return item;
      }

      if ((relatedOrderId ?? '').trim().isNotEmpty &&
          item.relatedOrderId == relatedOrderId) {
        return item;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _loadOrderRowForWhatsApp(String orderId) async {
    final cleanOrderId = _postgrestSafeValue(orderId);
    if (cleanOrderId.isEmpty) return null;

    try {
      final response = await supabase
          .from('customer_orders')
          .select()
          .eq('id', cleanOrderId)
          .limit(1);

      final rows = (response as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where(_orderRowBelongsToCurrentUser)
          .toList(growable: false);

      if (rows.isEmpty) return null;
      return rows.first;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> _loadOrderItemsRowsForWhatsApp(
    String orderId,
  ) async {
    final cleanOrderId = _postgrestSafeValue(orderId);
    if (cleanOrderId.isEmpty) return const <Map<String, dynamic>>[];

    const orderColumnCandidates = <String>[
      'order_id',
      'customer_order_id',
      'parent_order_id',
    ];

    for (final column in orderColumnCandidates) {
      try {
        final response = await supabase
            .from('customer_order_items')
            .select()
            .eq(column, cleanOrderId)
            .order('created_at', ascending: true);

        return (response as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false);
      } catch (_) {
        try {
          final response = await supabase
              .from('customer_order_items')
              .select()
              .eq(column, cleanOrderId);

          return (response as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);
        } catch (_) {}
      }
    }

    return const <Map<String, dynamic>>[];
  }

  String _whatsappFirstNonEmpty(Iterable<Object?> values) {
    for (final value in values) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
    return '';
  }

  String _whatsappOrderValue(
    Map<String, dynamic> row,
    Iterable<String> keys, {
    String fallback = '—',
  }) {
    for (final key in keys) {
      final text = (row[key] ?? '').toString().trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
    return fallback;
  }

  num? _whatsappNumber(dynamic value) {
    if (value == null) return null;
    if (value is num) return value;
    final text = value.toString().replaceAll(',', '').trim();
    if (text.isEmpty) return null;
    return num.tryParse(text);
  }

  String _whatsappFormatNumber(num value) {
    final text = value.toStringAsFixed(0);
    final chars = text.split('').reversed.toList();
    final buffer = StringBuffer();

    for (int i = 0; i < chars.length; i++) {
      if (i != 0 && i % 3 == 0) buffer.write(',');
      buffer.write(chars[i]);
    }

    return buffer.toString().split('').reversed.join();
  }

  String _whatsappMoney(
    Map<String, dynamic> row,
    Iterable<String> keys, {
    String fallback = '—',
  }) {
    for (final key in keys) {
      final value = _whatsappNumber(row[key]);
      if (value != null) return '${_whatsappFormatNumber(value)} د.ع';
    }
    return fallback;
  }

  String _whatsappDateTime(dynamic value) {
    final date = DateTime.tryParse((value ?? '').toString().trim());
    if (date == null) return '—';
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final year = local.year.toString();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$year/$month/$day - $hour:$minute';
  }

  String _whatsappArabicStatus(String status) {
    switch (status.trim().toLowerCase()) {
      case 'reviewing':
        return 'قيد المراجعة';
      case 'preparing':
        return 'قيد التجهيز';
      case 'ready_for_courier':
      case 'readyforcourier':
        return 'جاهز للتسليم لشركة التوصيل';
      case 'delivering':
        return 'قيد التوصيل';
      case 'delivered':
        return 'تم التوصيل';
      case 'returned':
        return 'راجع';
      case 'partial_returned':
      case 'partialreturned':
        return 'راجع جزئي';
      case 'rejected':
        return 'مرفوض';
      case 'cancelled':
      case 'canceled':
        return 'ملغي';
      default:
        return status.trim().isEmpty ? '—' : status.trim();
    }
  }

  String _whatsappItemTitle(Map<String, dynamic> row, int index) {
    final snapshot = row['product_snapshot'];
    final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
    return _whatsappFirstNonEmpty([
      row['product_title'],
      row['title'],
      row['name'],
      snapshotMap?['title'],
      snapshotMap?['name'],
      'منتج $index',
    ]);
  }

  String _whatsappItemCode(Map<String, dynamic> row) {
    final snapshot = row['product_snapshot'];
    final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
    return _whatsappFirstNonEmpty([
      row['selected_media_code'],
      row['product_code'],
      row['code'],
      snapshotMap?['product_code'],
      snapshotMap?['code'],
    ]);
  }

  String _whatsappItemSize(Map<String, dynamic> row) {
    final snapshot = row['product_snapshot'];
    final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
    return _whatsappFirstNonEmpty([
      row['selected_size_label'],
      row['selected_size_value'],
      row['size_label'],
      row['size'],
      snapshotMap?['selected_size_label'],
      snapshotMap?['size'],
    ]);
  }

  String _buildWhatsAppOrderDetailsMessage(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> items,
  ) {
    final pageName = _whatsappOrderValue(
      order,
      const [
        'source_page_name',
        'page_name',
        'store_name',
        'stors_page_name',
      ],
    );

    final receiptNumber = _whatsappOrderValue(
      order,
      const [
        'custReceiptNoOri',
        'cust_receipt_no_ori',
        'cust_receipt_no',
        'receipt_no',
        'receipt_number',
        'receipt_id',
        'receipt_code',
        'daily_sequence',
        'daily_order_number',
        'order_sequence',
        'order_no',
        'id',
      ],
    );

    final pageNumber = _whatsappOrderValue(
      order,
      const [
        'processing_number',
        'source_page_phone',
        'page_phone',
        'store_phone',
        'page_number',
        'source_page_number',
        'store_number',
        'account_phone',
      ],
    );

    final customerPhone = _whatsappOrderValue(
      order,
      const [
        'phone',
        'customer_phone',
        'receiver_phone',
        'receiverPh1',
        'receiver_ph1',
        'mobile',
      ],
    );

    final totalAmount = _whatsappMoney(
      order,
      const ['total_final', 'final_total', 'total_amount', 'sale_price'],
    );

    return <String>[
      'السلام عليكم فريق رزق، أحتاج متابعة هذا الطلب:',
      '',
      'اسم البيج: $pageName',
      'رقم الوصل: $receiptNumber',
      'رقم البيج: $pageNumber',
      'هاتف الزبون: $customerPhone',
      'المبلغ الكلي: $totalAmount',
    ].join('\n');
  }

  Future<void> _openWhatsApp() async {
    final primaryOrder = _primarySelectedOrder;
    final orderId = primaryOrder?.id.trim() ?? '';

    String message = 'السلام عليكم فريق رزق، أحتاج مساعدة.';

    if (orderId.isNotEmpty) {
      final orderRow = await _loadOrderRowForWhatsApp(orderId);
      if (orderRow == null) {
        if (!mounted) return;
        _showSnack('تعذر تجهيز تفاصيل الطلب للواتساب. حاول مرة ثانية.');
        return;
      }

      final items = await _loadOrderItemsRowsForWhatsApp(orderId);
      message = _buildWhatsAppOrderDetailsMessage(orderRow, items);
    }

    final uri = Uri.parse(
      'https://wa.me/$_kSupportWhatsappNumber?text=${Uri.encodeComponent(message)}',
    );

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        _showSnack('تعذر فتح واتساب على هذا الجهاز');
      }
    } catch (_) {
      if (!mounted) return;
      _showSnack('تعذر فتح واتساب على هذا الجهاز');
    }
  }

  void _openRizqSupport() {
    setState(() {
      _entryView = _SupportEntryView.rizqSupport;
    });
  }

  Future<void> _startNewTicket() async {
    setState(() {
      _selectedConversationId = null;
      _selectedOrderIds = [];
      _selectedIssueType = _issueTypes.first;
      _messageController.clear();
    });

    await _showOrdersPicker();
  }

  Future<void> _sendMessage() async {
    if (_isSending) return;

    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final userId = _currentUserId;
    final accountUserId = _accountScopeUserId;
    if (userId == null || userId.trim().isEmpty || accountUserId.isEmpty) {
      _showSnack('لا يوجد مستخدم مسجل دخول حاليا');
      return;
    }

    setState(() => _isSending = true);

    try {
      final primaryOrder = _primarySelectedOrder;

      String conversationId = _selectedConversationId ?? '';

      if (conversationId.isEmpty) {
        final existing = _findReusableConversation(primaryOrder?.id);

        if (existing != null) {
          conversationId = existing.id;
        } else {
          await supabase.from('support_conversations').insert({
            'account_user_id': accountUserId,
            'account_name': _currentUserName,
            'account_phone':
                _currentUserPhone.isEmpty ? null : _currentUserPhone,
            'account_email':
                _currentUserEmail.isEmpty ? null : _currentUserEmail,
            'related_order_id': primaryOrder?.id,
            'related_order_label': _selectedOrdersSummary,
            'status': 'open',
            'created_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          });

          await _loadConversations();

          final created = _findReusableConversation(primaryOrder?.id);
          if (created == null) {
            throw Exception('تعذر إنشاء المحادثة');
          }
          conversationId = created.id;
        }
      }

      await _ensureConversationBelongsToCurrentUser(conversationId);

      final issuePrefix =
          _selectedIssueType == 'مشكلة عامة' ? '' : '[${_selectedIssueType}]\n';

      final selectedOrdersBlock = _selectedOrders.isEmpty
          ? ''
          : 'الطلبات المحددة:\n$_selectedOrdersDetailsText\n\n';

      final preparedMessage = '$issuePrefix$selectedOrdersBlock$text'.trim();

      await supabase.from('support_messages').insert({
        'conversation_id': conversationId,
        'sender_type': 'user',
        'sender_user_id': userId,
        'sender_name': _currentUserName,
        'message_text': preparedMessage,
        'related_order_id': primaryOrder?.id,
        'related_order_label': _selectedOrdersSummary,
        'created_at': DateTime.now().toIso8601String(),
      });

      await supabase
          .from('support_conversations')
          .update({
            'updated_at': DateTime.now().toIso8601String(),
            'related_order_id': primaryOrder?.id,
            'related_order_label': _selectedOrdersSummary,
          })
          .eq('id', conversationId);

      _messageController.clear();
      await _loadConversations();

      if (!mounted) return;
      setState(() {
        _selectedConversationId = conversationId;
      });

      _showSnack('تم إرسال الرسالة بنجاح');
    } catch (e) {
      _showSnack('فشل إرسال الرسالة: $e');
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _showOrdersPicker() async {
    final result = await showModalBottomSheet<_OrdersPickerResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _OrdersPickerSheet(
          orders: _orders,
          initialSelectedOrderIds: _selectedOrderIds,
        );
      },
    );

    if (result == null || !mounted) return;

    final selectedIds = result.selectedOrderIds;
    final selectedOrders = _orders
        .where((e) => selectedIds.contains(e.id))
        .toList()
      ..sort(
        (a, b) => b.createdAt.compareTo(a.createdAt),
      );

    final primaryOrderId = selectedOrders.isEmpty ? null : selectedOrders.first.id;
    final existingConversation = _findReusableConversation(primaryOrderId);

    setState(() {
      _selectedOrderIds = selectedIds;
      _selectedConversationId = existingConversation?.id;
    });
  }


  void _clearSelectedOrders() {
    setState(() {
      _selectedOrderIds = [];
      _selectedConversationId = null;
    });
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(text),
      ),
    );
  }

  String _conversationTitle(_SupportConversationModel item) {
    if ((item.relatedOrderLabel ?? '').trim().isNotEmpty) {
      return item.relatedOrderLabel!.trim();
    }
    return 'دعم عام';
  }

  void _onConversationTap(_SupportConversationModel item) {
    setState(() {
      _selectedConversationId = item.id;
      if ((item.relatedOrderId ?? '').trim().isNotEmpty) {
        _selectedOrderIds = [item.relatedOrderId!];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final canSend = _messageController.text.trim().isNotEmpty && !_isSending;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: _entryView == _SupportEntryView.chooser
          ? _buildChooserScaffold()
          : _buildRizqSupportScaffold(canSend),
    );
  }

  Widget _buildChooserScaffold() {
    return Scaffold(
      backgroundColor: _supportPageBackground(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: AppTheme.primary,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primary.withOpacity(0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.support_agent_rounded,
                  size: 28,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'الدعم والمساعدة',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'اختر طريقة التواصل المناسبة حتى نوصلك بأسرع شكل',
                style: TextStyle(
                  fontSize: 14.2,
                  height: 1.7,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              _SupportGatewayCard(
                icon: Icons.phone_in_talk_rounded,
                title: 'تواصل معنا واتساب',
                subtitle: 'يفتح محادثة مباشرة مع رقم الدعم',
                accentColor: const Color(0xFF22C55E),
                onTap: _openWhatsApp,
              ),
              const SizedBox(height: 14),
              _SupportGatewayCard(
                icon: Icons.mark_chat_unread_rounded,
                title: 'تواصل مع فريق دعم رزق',
                subtitle: 'افتح تذكرة جديدة أو اختر طلب وتابع المحادثة',
                accentColor: AppTheme.primary,
                onTap: _openRizqSupport,
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _supportActionTint(opacity: 0.060),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppTheme.primary.withOpacity(0.12)),
                  boxShadow: _kCardShadow,
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: AppTheme.textSecondary,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'إذا كان استفسارك يخص طلب محدد فاختيار دعم رزق راح يكون أنسب حتى يرتبط الطلب مباشرة بالمحادثة.',
                        style: TextStyle(
                          fontSize: 13.2,
                          height: 1.7,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRizqSupportScaffold(bool canSend) {
    return Scaffold(
      backgroundColor: _supportPageBackground(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: NestedScrollView(
                    headerSliverBuilder: (context, innerBoxIsScrolled) {
                      return [
                        SliverAppBar(
                          automaticallyImplyLeading: false,
                          pinned: false,
                          floating: true,
                          snap: true,
                          elevation: 0,
                          surfaceTintColor: Colors.transparent,
                          backgroundColor: _supportPageBackground(),
                          toolbarHeight: 64,
                          titleSpacing: 8,
                          leadingWidth: 52,
                          leading: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: IconButton(
                              onPressed: () {
                                setState(() {
                                  _entryView = _SupportEntryView.chooser;
                                });
                              },
                              style: IconButton.styleFrom(
                                backgroundColor: _supportActionTint(opacity: 0.070),
                                side: BorderSide(
                                  color: AppTheme.primary.withOpacity(0.14),
                                ),
                              ),
                              icon: const Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 18,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          title: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: AppTheme.primary,
                                  borderRadius: BorderRadius.circular(13),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppTheme.primary.withOpacity(0.18),
                                      blurRadius: 12,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.support_agent_rounded,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'دعم رزق',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Column(
                            children: [
                              if ((_loadError ?? '').trim().isNotEmpty)
                                Container(
                                  width: double.infinity,
                                  margin:
                                      const EdgeInsets.fromLTRB(14, 6, 14, 0),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.red.withOpacity(0.18),
                                    ),
                                  ),
                                  child: Text(
                                    _loadError!,
                                    style: const TextStyle(
                                      color: Colors.red,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              _buildCompactHeaderPanel(),
                            ],
                          ),
                        ),
                      ];
                    },
                    body: _selectedConversationId == null
                        ? _buildEmptyChatHint()
                        : _buildMessagesStream(_selectedConversationId!),
                  ),
                ),
                _buildComposer(canSend: canSend),
              ],
            ),
    );
  }

  Widget _buildCompactHeaderPanel() {
    final selectedOrders = _selectedOrders;
    final hasSelectedConversation =
        (_selectedConversationId ?? '').trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.primary.withOpacity(0.10)),
        boxShadow: _kCardShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _startNewTicket,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.add_comment_rounded, size: 18),
                    label: const Text(
                      'فتح تذكرة',
                      style: TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: OutlinedButton.icon(
                    onPressed: _showOrdersPicker,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      backgroundColor: _supportActionTint(opacity: 0.070),
                      side: BorderSide(color: AppTheme.primary.withOpacity(0.22)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 18),
                    label: const Text(
                      'اختيار طلب',
                      style: TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: selectedOrders.isEmpty
                  ? _supportActionTint(opacity: 0.065)
                  : _supportActionTint(opacity: 0.105),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selectedOrders.isEmpty
                    ? AppTheme.primary.withOpacity(0.12)
                    : AppTheme.primary.withOpacity(0.24),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selectedOrders.isEmpty
                          ? AppTheme.border
                          : AppTheme.primary.withOpacity(0.18),
                    ),
                  ),
                  child: Icon(
                    selectedOrders.isEmpty
                        ? Icons.assignment_outlined
                        : Icons.check_circle_rounded,
                    color: selectedOrders.isEmpty
                        ? AppTheme.textSecondary
                        : AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedOrders.isEmpty
                            ? 'ماكو طلب محدد'
                            : _selectedOrdersSummary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.8,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hasSelectedConversation
                            ? 'المحادثة الحالية مرتبطة بهذا الطلب'
                            : 'تقدر تبدي محادثة جديدة أو ترسل مباشرة',
                        style: const TextStyle(
                          fontSize: 12.2,
                          height: 1.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selectedOrders.isNotEmpty)
                  IconButton(
                    onPressed: _clearSelectedOrders,
                    tooltip: 'إلغاء الطلب المحدد',
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppTheme.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChatHint() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: AppTheme.primary.withOpacity(0.10)),
            boxShadow: _kCardShadow,
          ),
          child: const Column(
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 56,
                color: AppTheme.primary,
              ),
              SizedBox(height: 14),
              Text(
                'ابدأ محادثة جديدة',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textPrimary,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'اضغط على فتح تذكرة أو اختر طلب حتى تبدأ المحادثة مع فريق الدعم.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.7,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (_conversations.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'آخر المحادثات',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ..._conversations.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _onConversationTap(item),
                child: Ink(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _supportPanelColor(opacity: 0.035),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.primary.withOpacity(0.10)),
                    boxShadow: _kCardShadow,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.forum_rounded,
                          color: AppTheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _conversationTitle(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.8,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${item.statusLabel} • ${_formatDate(item.updatedAt)}',
                              style: TextStyle(
                                fontSize: 12.2,
                                color: item.statusColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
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
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMessagesStream(String conversationId) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: supabase
          .from('support_messages')
          .stream(primaryKey: ['id'])
          .eq('conversation_id', conversationId)
          .order('created_at', ascending: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'تعذر تحميل الرسائل: ${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ],
          );
        }

        final rows = snapshot.data ?? const [];
        final messages = rows
            .map(
              (e) => _SupportMessageModel.fromMap(
                Map<String, dynamic>.from(e),
              ),
            )
            .toList();

        if (messages.isEmpty) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: const [
              SizedBox(height: 40),
              Center(
                child: Text(
                  'لا توجد رسائل بعد، اكتب أول رسالة الآن.',
                  style: TextStyle(color: AppTheme.textSecondary),
                ),
              ),
            ],
          );
        }

        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final item = messages[messages.length - 1 - index];
            final isMine = item.senderType == 'user';

            return Align(
              alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                constraints: const BoxConstraints(maxWidth: 315),
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 9),
                decoration: BoxDecoration(
                  color: isMine
                      ? _supportActionTint(opacity: 0.145)
                      : _supportPanelColor(opacity: 0.055),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isMine
                        ? AppTheme.primary.withOpacity(0.24)
                        : AppTheme.primary.withOpacity(0.10),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((item.relatedOrderLabel ?? '').trim().isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Text(
                          item.relatedOrderLabel!,
                          style: const TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    Text(
                      item.messageText,
                      style: const TextStyle(
                        fontSize: 14.2,
                        height: 1.7,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTime(item.createdAt),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        if (isMine) ...[
                          const SizedBox(width: 5),
                          const Icon(
                            Icons.done_all_rounded,
                            size: 15,
                            color: AppTheme.primary,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildComposer({required bool canSend}) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border(top: BorderSide(color: AppTheme.primary.withOpacity(0.10))),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0D000000),
              blurRadius: 10,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'اكتب رسالتك هنا...',
                  filled: true,
                  fillColor: _supportActionTint(opacity: 0.075),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: AppTheme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: AppTheme.border),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(18)),
                    borderSide: BorderSide(color: AppTheme.primary, width: 1.2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 56,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade400,
                  disabledForegroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                onPressed: canSend ? _sendMessage : null,
                child: _isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.1,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _OrdersPickerResult {
  final List<String> selectedOrderIds;

  const _OrdersPickerResult(this.selectedOrderIds);
}

class _OrdersPickerSheet extends StatefulWidget {
  final List<_OrderOptionModel> orders;
  final List<String> initialSelectedOrderIds;

  const _OrdersPickerSheet({
    required this.orders,
    required this.initialSelectedOrderIds,
  });

  @override
  State<_OrdersPickerSheet> createState() => _OrdersPickerSheetState();
}

class _OrdersPickerSheetState extends State<_OrdersPickerSheet> {
  late final TextEditingController _searchController;
  late final Set<String> _tempSelected;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _tempSelected = widget.initialSelectedOrderIds.toSet();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_OrderOptionModel> get _visibleOrders {
    final normalizedSearch = _normalize(_searchQuery);
    if (normalizedSearch.isEmpty) return widget.orders;

    return widget.orders.where((order) {
      final searchableText = _normalize(
        <String>[
          order.id,
          order.customerName,
          order.city ?? '',
          order.status ?? '',
          order.sourcePageName ?? '',
          order.displayTitle,
          _formatDate(order.createdAt),
        ].join(' '),
      );
      return searchableText.contains(normalizedSearch);
    }).toList(growable: false);
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  void _toggleOrder(String orderId) {
    setState(() {
      if (_tempSelected.contains(orderId)) {
        _tempSelected.remove(orderId);
      } else {
        _tempSelected.add(orderId);
      }
    });
  }

  void _submit() {
    Navigator.pop(
      context,
      _OrdersPickerResult(_tempSelected.toList()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleOrders = _visibleOrders;

    return Container(
      height: MediaQuery.of(context).size.height * 0.82,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(30),
        ),
        boxShadow: _kCardShadow,
      ),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 5,
            margin: const EdgeInsets.only(top: 12, bottom: 14),
            decoration: BoxDecoration(
              color: Colors.black12,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'اختيار طلب',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _tempSelected.clear();
                    });
                  },
                  child: const Text('مسح'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: (value) {
                setState(() => _searchQuery = value.trim());
              },
              decoration: InputDecoration(
                hintText: 'ابحث برقم الطلب، اسم الزبون، المدينة، أو الحالة',
                hintStyle: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                filled: true,
                fillColor: _supportActionTint(opacity: 0.070),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: AppTheme.textSecondary,
                  size: 21,
                ),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        onPressed: _clearSearch,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppTheme.textSecondary,
                          size: 20,
                        ),
                      ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(
                    color: AppTheme.primary.withOpacity(0.12),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(
                    color: AppTheme.primary.withOpacity(0.12),
                  ),
                ),
                focusedBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                  borderSide: BorderSide(
                    color: AppTheme.primary,
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: widget.orders.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'لا توجد طلبات مرتبطة بهذا الحساب حاليا',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                : visibleOrders.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: _supportActionTint(
                                    opacity: 0.090,
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: const Icon(
                                  Icons.search_off_rounded,
                                  color: AppTheme.primary,
                                  size: 27,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'ماكو طلب مطابق للبحث',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'جرّب رقم الطلب أو اسم الزبون أو المدينة.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppTheme.textSecondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        itemCount: visibleOrders.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final order = visibleOrders[index];
                          final selected = _tempSelected.contains(order.id);

                          return InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _toggleOrder(order.id),
                            child: Ink(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: selected
                                    ? AppTheme.primary.withOpacity(0.08)
                                    : AppTheme.primary.withOpacity(0.035),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: selected
                                      ? AppTheme.primary
                                      : AppTheme.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? AppTheme.primary
                                          : Colors.white,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: selected
                                            ? AppTheme.primary
                                            : AppTheme.border,
                                      ),
                                    ),
                                    child: selected
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 16,
                                            color: Colors.white,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          order.displayTitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          'تاريخ الطلب: ${_formatDate(order.createdAt)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _submit,
                    child: Text(
                      _tempSelected.isEmpty
                          ? 'متابعة بدون طلب'
                          : 'اعتماد (${_tempSelected.length})',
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
}

class _SupportGatewayCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;

  const _SupportGatewayCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: onTap,
      child: Ink(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accentColor.withOpacity(0.050),
            AppTheme.surface,
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: accentColor.withOpacity(0.18)),
          boxShadow: _kCardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: accentColor.withOpacity(0.22),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(
                icon,
                color: Colors.white,
                size: 28,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13.2,
                      height: 1.6,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 18,
              color: AppTheme.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _SupportConversationModel {
  final String id;
  final String? relatedOrderId;
  final String? relatedOrderLabel;
  final String status;
  final DateTime updatedAt;

  const _SupportConversationModel({
    required this.id,
    required this.relatedOrderId,
    required this.relatedOrderLabel,
    required this.status,
    required this.updatedAt,
  });

  factory _SupportConversationModel.fromMap(Map<String, dynamic> map) {
    return _SupportConversationModel(
      id: _asString(map['id']),
      relatedOrderId: _asNullableString(map['related_order_id']),
      relatedOrderLabel: _asNullableString(map['related_order_label']),
      status: _asString(map['status'], fallback: 'open'),
      updatedAt:
          DateTime.tryParse(_asString(map['updated_at'])) ?? DateTime.now(),
    );
  }

  String get statusLabel {
    switch (status.toLowerCase()) {
      case 'closed':
        return 'مغلقة';
      case 'pending':
        return 'بانتظار الرد';
      case 'resolved':
        return 'تم الحل';
      default:
        return 'مفتوحة';
    }
  }

  Color get statusColor {
    switch (status.toLowerCase()) {
      case 'closed':
        return Colors.red;
      case 'resolved':
        return Colors.green;
      case 'pending':
        return Colors.orange;
      default:
        return AppTheme.primary;
    }
  }
}

class _SupportMessageModel {
  final String id;
  final String senderType;
  final String messageText;
  final String? relatedOrderLabel;
  final DateTime createdAt;

  const _SupportMessageModel({
    required this.id,
    required this.senderType,
    required this.messageText,
    required this.relatedOrderLabel,
    required this.createdAt,
  });

  factory _SupportMessageModel.fromMap(Map<String, dynamic> map) {
    return _SupportMessageModel(
      id: _asString(map['id']),
      senderType: _asString(map['sender_type'], fallback: 'user'),
      messageText: _asString(map['message_text']),
      relatedOrderLabel: _asNullableString(map['related_order_label']),
      createdAt:
          DateTime.tryParse(_asString(map['created_at'])) ?? DateTime.now(),
    );
  }
}

class _OrderOptionModel {
  final String id;
  final String customerName;
  final String? city;
  final String? status;
  final String? sourcePageName;
  final DateTime createdAt;

  const _OrderOptionModel({
    required this.id,
    required this.customerName,
    required this.city,
    required this.status,
    required this.sourcePageName,
    required this.createdAt,
  });

  factory _OrderOptionModel.fromMap(Map<String, dynamic> map) {
    return _OrderOptionModel(
      id: _asString(map['id']),
      customerName: _asString(map['customer_name'], fallback: 'زبون'),
      city: _asNullableString(map['city']),
      status: _asNullableString(map['status']),
      sourcePageName: _asNullableString(map['source_page_name']),
      createdAt:
          DateTime.tryParse(_asString(map['created_at'])) ?? DateTime.now(),
    );
  }

  String get displayTitle {
    final parts = <String>[
      '#$id',
      customerName,
      if ((city ?? '').trim().isNotEmpty) city!.trim(),
      if ((status ?? '').trim().isNotEmpty) status!.trim(),
    ];
    return parts.join(' • ');
  }

  String get shortLabel {
    if (customerName.trim().isNotEmpty) return customerName.trim();
    return '#$id';
  }
}

String _asString(dynamic value, {String fallback = ''}) {
  final text = (value ?? '').toString().trim();
  return text.isEmpty ? fallback : text;
}

String? _asNullableString(dynamic value) {
  final text = (value ?? '').toString().trim();
  return text.isEmpty ? null : text;
}

String _normalize(dynamic value) {
  return (value ?? '').toString().trim().toLowerCase().replaceAll(' ', '');
}

String _formatTime(DateTime dateTime) {
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _formatDate(DateTime dateTime) {
  final year = dateTime.year.toString().padLeft(4, '0');
  final month = dateTime.month.toString().padLeft(2, '0');
  final day = dateTime.day.toString().padLeft(2, '0');
  return '$year/$month/$day';
}