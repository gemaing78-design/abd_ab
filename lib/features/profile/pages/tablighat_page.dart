import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';

const String _kNotificationsTable = 'user_notifications';
const String _kFontFamily = 'Tajawal';
const String _kWhatsAppGroupInviteUrl =
    'https://chat.whatsapp.com/DYNB1MXnUyNH7orH7jZN8P?mode=gi_t';
const MethodChannel _kRizqNotificationsChannel =
    MethodChannel('rizq/notifications');

class TablighatPage extends StatefulWidget {
  final String? effectiveAccountUserId;

  const TablighatPage({
    super.key,
    this.effectiveAccountUserId,
  });

  @override
  State<TablighatPage> createState() => _TablighatPageState();
}

class _TablighatPageState extends State<TablighatPage>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isMarkingAllRead = false;
  String? _error;

  List<_NotificationItem> _items = <_NotificationItem>[];
  RealtimeChannel? _notificationsChannel;
  String? _realtimeUserKey;
  bool _isRequestingPermission = false;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  String get _currentUserId => supabase.auth.currentUser?.id ?? '';

  String get _effectiveUserId {
    final forced = (widget.effectiveAccountUserId ?? '').trim();
    if (forced.isNotEmpty) return forced;
    return _currentUserId.trim();
  }

  int get _unreadCount => _items.where((e) => !e.isRead).length;

  List<_NotificationItem> get _visibleItems {
    final query = _normalizeNotificationSearch(_searchQuery);
    if (query.isEmpty) return _items;

    return _items.where((item) {
      return _notificationSearchText(item).contains(query);
    }).toList(growable: false);
  }

  String _notificationSearchText(_NotificationItem item) {
    final values = <String>[
      item.orderId,
      _shortOrderId(item.orderId),
      item.title,
      item.body,
      item.type,
      item.orderStatus,
      _arabicOrderStatus(item.orderStatus),
      ...item.data.values.map(_clean),
    ];

    return _normalizeNotificationSearch(values.join(' '));
  }

  void _handleNotificationSearchChanged(String value) {
    if (!mounted) return;
    setState(() => _searchQuery = value.trim());
  }

  void _clearNotificationSearch() {
    if (_searchQuery.isEmpty && _searchController.text.isEmpty) return;

    _searchController.clear();
    if (!mounted) return;
    setState(() => _searchQuery = '');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_ensureNotificationPermission());
      _setupRealtime();
      unawaited(_loadNotifications());
    });
  }

  @override
  void didUpdateWidget(covariant TablighatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.effectiveAccountUserId != widget.effectiveAccountUserId) {
      _setupRealtime(force: true);
      unawaited(_loadNotifications());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_ensureNotificationPermission());
    unawaited(_loadNotifications(silent: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeRealtime();
    _searchController.dispose();
    super.dispose();
  }

  void _disposeRealtime() {
    final channel = _notificationsChannel;
    if (channel != null) {
      try {
        supabase.removeChannel(channel);
      } catch (_) {}
    }

    _notificationsChannel = null;
    _realtimeUserKey = null;
  }

  void _setupRealtime({bool force = false}) {
    final userId = _effectiveUserId.trim();
    if (userId.isEmpty) return;

    if (!force &&
        _notificationsChannel != null &&
        _realtimeUserKey == userId) {
      return;
    }

    _disposeRealtime();
    _realtimeUserKey = userId;

    try {
      final channel = supabase.channel('rizq-notifications-${userId.hashCode}')
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: _kNotificationsTable,
          callback: (payload) {
            final row = Map<String, dynamic>.from(payload.newRecord);
            if (!_rowBelongsToCurrentUser(row)) return;

            final item = _NotificationItem.fromMap(row);
            if (!_isDeliveryCompanyNotification(item)) return;
            _insertOrReplaceLocal(item);
            unawaited(_showNativeNotification(item));
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: _kNotificationsTable,
          callback: (payload) {
            final row = Map<String, dynamic>.from(payload.newRecord);
            if (!_rowBelongsToCurrentUser(row)) return;

            final item = _NotificationItem.fromMap(row);
            _insertOrReplaceLocal(item);
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: _kNotificationsTable,
          callback: (_) {
            unawaited(_loadNotifications(silent: true));
          },
        );

      _notificationsChannel = channel;
      channel.subscribe();
    } catch (_) {}
  }

  bool _rowBelongsToCurrentUser(Map<String, dynamic> row) {
    final userId = _effectiveUserId.trim().toLowerCase();
    if (userId.isEmpty) return false;

    final candidates = <String>{
      _clean(row['user_id']).toLowerCase(),
      _clean(row['account_user_id']).toLowerCase(),
      _clean(row['created_by_user_id']).toLowerCase(),
      _clean(row['receiver_user_id']).toLowerCase(),
    }..removeWhere((e) => e.isEmpty);

    return candidates.contains(userId);
  }

  String _safeFilterValue(Object? value) {
    final raw = _clean(value);
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(',', '')
        .replaceAll('(', '')
        .replaceAll(')', '')
        .replaceAll('"', '')
        .replaceAll("'", '');
  }

  String _notificationOwnerFilter() {
    final userId = _safeFilterValue(_effectiveUserId);
    if (userId.isEmpty) return '';
    return 'user_id.eq.$userId,account_user_id.eq.$userId,receiver_user_id.eq.$userId';
  }

  String _orderOwnerFilter() {
    final userId = _safeFilterValue(_effectiveUserId);
    if (userId.isEmpty) return '';
    return 'account_user_id.eq.$userId,created_by_user_id.eq.$userId';
  }

  Future<List<Map<String, dynamic>>> _loadOrderItemsRows(String orderId) async {
    final cleanOrderId = _safeFilterValue(orderId);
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

        final rows = (response as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false);

        return rows;
      } catch (_) {}
    }

    return const <Map<String, dynamic>>[];
  }

  Future<String> _loadOrderCreatorName(Map<String, dynamic> order) async {
    final directName = _creatorNameFromOrder(order);
    if (directName.isNotEmpty) return directName;

    final creatorId = _firstNonEmpty(<Object?>[
      order['created_by_user_id'],
      order['account_user_id'],
      order['user_id'],
      order['owner_user_id'],
      order['employee_user_id'],
      order['created_by'],
    ]);

    if (creatorId.isEmpty) return '';

    final loadedName = await _loadCreatorNameById(creatorId);
    return loadedName.trim();
  }

  Future<String> _loadCreatorNameById(String userId) async {
    final safeUserId = _safeFilterValue(userId);
    if (safeUserId.isEmpty) return '';

    const sources = <_CreatorNameSource>[
      _CreatorNameSource(
        table: 'account_users',
        idColumns: <String>['id', 'user_id', 'auth_user_id', 'account_user_id'],
      ),
      _CreatorNameSource(
        table: 'user_profiles',
        idColumns: <String>['id', 'user_id', 'auth_user_id', 'account_user_id'],
      ),
      _CreatorNameSource(
        table: 'profiles',
        idColumns: <String>['id', 'user_id', 'auth_user_id', 'account_user_id'],
      ),
      _CreatorNameSource(
        table: 'account_employees',
        idColumns: <String>[
          'id',
          'user_id',
          'auth_user_id',
          'account_user_id',
          'employee_user_id',
        ],
      ),
      _CreatorNameSource(
        table: 'users',
        idColumns: <String>['id', 'user_id', 'auth_user_id'],
      ),
    ];

    for (final source in sources) {
      for (final column in source.idColumns) {
        try {
          final response = await supabase
              .from(source.table)
              .select()
              .eq(column, safeUserId)
              .limit(1);

          final rows = (response as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);

          if (rows.isEmpty) continue;

          final name = _creatorNameFromRow(rows.first);
          if (name.isNotEmpty) return name;
        } catch (_) {}
      }
    }

    return '';
  }

  Future<String> _loadOrderCreatorPhone(Map<String, dynamic> order) async {
    final directPhone = _creatorPhoneFromOrder(order);
    if (directPhone.isNotEmpty) return directPhone;

    final creatorId = _firstNonEmpty(<Object?>[
      order['created_by_user_id'],
      order['account_user_id'],
      order['user_id'],
      order['owner_user_id'],
      order['employee_user_id'],
      order['created_by'],
    ]);

    if (creatorId.isEmpty) return '';

    final loadedPhone = await _loadCreatorPhoneById(creatorId);
    return loadedPhone.trim();
  }

  Future<String> _loadCreatorPhoneById(String userId) async {
    final safeUserId = _safeFilterValue(userId);
    if (safeUserId.isEmpty) return '';

    const sources = <_CreatorNameSource>[
      _CreatorNameSource(
        table: 'account_users',
        idColumns: <String>['id', 'user_id', 'auth_user_id', 'account_user_id'],
      ),
      _CreatorNameSource(
        table: 'user_profiles',
        idColumns: <String>['id', 'user_id', 'auth_user_id', 'account_user_id'],
      ),
      _CreatorNameSource(
        table: 'profiles',
        idColumns: <String>['id', 'user_id', 'auth_user_id', 'account_user_id'],
      ),
      _CreatorNameSource(
        table: 'account_employees',
        idColumns: <String>[
          'id',
          'user_id',
          'auth_user_id',
          'account_user_id',
          'employee_user_id',
        ],
      ),
      _CreatorNameSource(
        table: 'users',
        idColumns: <String>['id', 'user_id', 'auth_user_id'],
      ),
    ];

    for (final source in sources) {
      for (final column in source.idColumns) {
        try {
          final response = await supabase
              .from(source.table)
              .select()
              .eq(column, safeUserId)
              .limit(1);

          final rows = (response as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);

          if (rows.isEmpty) continue;

          final phone = _creatorPhoneFromRow(rows.first);
          if (phone.isNotEmpty) return phone;
        } catch (_) {}
      }
    }

    return '';
  }

  Future<_OrderDetailsData?> _loadOrderDetails(String orderId) async {
    final cleanOrderId = _safeFilterValue(orderId);
    final ownerFilter = _orderOwnerFilter();
    if (cleanOrderId.isEmpty || ownerFilter.isEmpty) return null;

    try {
      final response = await supabase
          .from('customer_orders')
          .select()
          .eq('id', cleanOrderId)
          .or(ownerFilter)
          .limit(1);

      final rows = (response as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);

      if (rows.isEmpty) return null;

      final order = rows.first;
      final items = await _loadOrderItemsRows(cleanOrderId);
      final creatorName = await _loadOrderCreatorName(order);
      final creatorPhone = await _loadOrderCreatorPhone(order);

      return _OrderDetailsData(
        order: order,
        items: items,
        creatorName: creatorName,
        creatorPhone: creatorPhone,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _openNotificationDetailsDialog(_NotificationItem item) async {
    await _markOneAsRead(item);
    if (!mounted) return;

    final orderId = item.orderId.trim();
    final safeItem = item.copyWith(
      status: 'read',
      readAt: item.readAt ?? DateTime.now(),
    );

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _NotificationDetailsDialog(
        item: safeItem,
        orderFuture: orderId.isEmpty ? null : _loadOrderDetails(orderId),
      ),
    );

    if (mounted) {
      unawaited(_loadNotifications(silent: true));
    }
  }

  void _insertOrReplaceLocal(_NotificationItem item) {
    if (!mounted) return;

    setState(() {
      final current = List<_NotificationItem>.from(_items);
      final index = current.indexWhere((e) => e.id == item.id);

      if (!_isDeliveryCompanyNotification(item)) {
        if (index >= 0) {
          current.removeAt(index);
          _items = current;
        }
        return;
      }

      if (index >= 0) {
        current[index] = item;
      } else {
        current.insert(0, item);
      }

      current.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _items = current;
    });
  }

  Future<bool> _ensureNotificationPermission() async {
    if (_isRequestingPermission) return false;

    _isRequestingPermission = true;

    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isLimited) return true;

      if (status.isPermanentlyDenied || status.isRestricted) {
        return false;
      }

      final requested = await Permission.notification.request();
      return requested.isGranted || requested.isLimited;
    } catch (_) {
      return true;
    } finally {
      _isRequestingPermission = false;
    }
  }

  Future<void> _showNativeNotification(_NotificationItem item) async {
    final allowed = await _ensureNotificationPermission();
    if (!allowed) return;

    try {
      await _kRizqNotificationsChannel.invokeMethod<void>(
        'showNotification',
        <String, dynamic>{
          'title': item.title,
          'body': item.body,
          'badge': _unreadCount,
          'logoText': 'رزق',
        },
      );
    } catch (_) {}
  }

  Future<void> _loadNotifications({bool silent = false}) async {
    final userId = _effectiveUserId.trim();

    if (userId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
        _error = 'سجّل دخولك حتى تظهر تبليغاتك.';
        _items = <_NotificationItem>[];
      });
      return;
    }

    if (!silent) {
      if (!mounted) return;
      setState(() {
        _isLoading = true;
        _error = null;
      });
    } else {
      if (!mounted) return;
      setState(() => _isRefreshing = true);
    }

    try {
      final response = await supabase
          .from(_kNotificationsTable)
          .select()
          .or(_notificationOwnerFilter())
          .order('created_at', ascending: false)
          .limit(200);

      final rows = (response as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);

      final items = rows
          .map(_NotificationItem.fromMap)
          .where(_isDeliveryCompanyNotification)
          .toList(growable: false);

      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            'تعذر تحميل التبليغات حالياً. تأكد من تنفيذ SQL الخاص بجدول التبليغات.';
      });
    } finally {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Future<void> _markOneAsRead(_NotificationItem item) async {
    if (item.isRead) return;

    final now = DateTime.now().toIso8601String();

    _insertOrReplaceLocal(
      item.copyWith(
        status: 'read',
        readAt: DateTime.now(),
      ),
    );

    try {
      final ownerFilter = _notificationOwnerFilter();
      var query = supabase
          .from(_kNotificationsTable)
          .update(<String, dynamic>{
            'status': 'read',
            'read_at': now,
          })
          .eq('id', item.id);

      if (ownerFilter.isNotEmpty) {
        query = query.or(ownerFilter);
      }

      await query;
    } catch (_) {
      unawaited(_loadNotifications(silent: true));
    }
  }

  Future<void> _markAllAsRead() async {
    final userId = _effectiveUserId.trim();
    if (userId.isEmpty || _unreadCount == 0 || _isMarkingAllRead) return;

    setState(() => _isMarkingAllRead = true);

    try {
      final now = DateTime.now().toIso8601String();
      final unreadItems = _items.where((e) => !e.isRead).toList(growable: false);
      final ownerFilter = _notificationOwnerFilter();

      for (final item in unreadItems) {
        var query = supabase
            .from(_kNotificationsTable)
            .update(<String, dynamic>{
              'status': 'read',
              'read_at': now,
            })
            .eq('id', item.id);

        if (ownerFilter.isNotEmpty) {
          query = query.or(ownerFilter);
        }

        await query;
      }

      await _loadNotifications(silent: true);
    } catch (_) {
      if (!mounted) return;
      _showSnack('تعذر تعليم التبليغات كمقروءة حالياً.');
    } finally {
      if (!mounted) return;
      setState(() => _isMarkingAllRead = false);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            message,
            textDirection: TextDirection.rtl,
            style: const TextStyle(fontFamily: _kFontFamily),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _visibleItems;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Theme(
        data: Theme.of(context).copyWith(
          textTheme: Theme.of(context).textTheme.apply(
                fontFamily: _kFontFamily,
                bodyColor: AppTheme.textPrimary,
                displayColor: AppTheme.textPrimary,
              ),
        ),
        child: Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            elevation: 0,
            scrolledUnderElevation: 0,
            backgroundColor: AppTheme.background,
            centerTitle: true,
            toolbarHeight: 52,
            leading: IconButton(
              tooltip: 'رجوع',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
            ),
            title: const Text(
              'التبليغات',
              style: TextStyle(
                fontFamily: _kFontFamily,
                fontWeight: FontWeight.w900,
                fontSize: 16,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'تحديث',
                onPressed:
                    _isRefreshing ? null : () => _loadNotifications(silent: true),
                icon: _isRefreshing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.primary,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 22),
              ),
            ],
          ),
          body: _isLoading
              ? Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                )
              : RefreshIndicator(
                  color: AppTheme.primary,
                  onRefresh: () => _loadNotifications(silent: true),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 28),
                    children: [
                      _TopSummaryBar(
                        unreadCount: _unreadCount,
                        totalCount: _items.length,
                        isMarkingAllRead: _isMarkingAllRead,
                        onMarkAllRead: _unreadCount == 0 ? null : _markAllAsRead,
                      ),
                      const SizedBox(height: 10),
                      _NotificationsSearchBar(
                        controller: _searchController,
                        hasQuery: _searchQuery.trim().isNotEmpty,
                        onChanged: _handleNotificationSearchChanged,
                        onClear: _clearNotificationSearch,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        _ErrorPanel(
                          message: _error!,
                          onRetry: () => _loadNotifications(),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (_items.isEmpty && _error == null)
                        const _EmptyNotificationsPanel()
                      else if (visibleItems.isEmpty && _error == null)
                        _NoNotificationsSearchResultsPanel(query: _searchQuery)
                      else
                        ...List.generate(visibleItems.length, (index) {
                          final item = visibleItems[index];
                          return Padding(
                            padding: EdgeInsets.only(
                              bottom: index == visibleItems.length - 1 ? 0 : 9,
                            ),
                            child: _NotificationCard(
                              item: item,
                              onTap: () => _openNotificationDetailsDialog(item),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}


class _OrderDetailsData {
  final Map<String, dynamic> order;
  final List<Map<String, dynamic>> items;
  final String creatorName;
  final String creatorPhone;

  const _OrderDetailsData({
    required this.order,
    required this.items,
    required this.creatorName,
    required this.creatorPhone,
  });
}

class _CreatorNameSource {
  final String table;
  final List<String> idColumns;

  const _CreatorNameSource({
    required this.table,
    required this.idColumns,
  });
}

class _NotificationDetailsDialog extends StatelessWidget {
  final _NotificationItem item;
  final Future<_OrderDetailsData?>? orderFuture;

  const _NotificationDetailsDialog({
    required this.item,
    required this.orderFuture,
  });

  Future<void> _openWhatsApp(BuildContext context) async {
    _OrderDetailsData? details;

    final future = orderFuture;
    if (future != null) {
      try {
        details = await future;
      } catch (_) {
        details = null;
      }
    }

    final message = _buildNotificationWhatsAppMessage(item, details);
    final encodedMessage = Uri.encodeComponent(message);

    final whatsappUris = <Uri>[
      Uri.parse('whatsapp://send?text=$encodedMessage'),
      Uri.parse('https://wa.me/?text=$encodedMessage'),
      Uri.parse('https://api.whatsapp.com/send?text=$encodedMessage'),
    ];

    try {
      await Clipboard.setData(ClipboardData(text: message));

      var launched = false;
      for (final uri in whatsappUris) {
        try {
          launched = await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
          );
          if (launched) break;
        } catch (_) {}
      }

      if (!launched) {
        try {
          launched = await launchUrl(
            Uri.parse(_kWhatsAppGroupInviteUrl),
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          launched = false;
        }
      }

      if (!launched && context.mounted) {
        _showDialogSnack(context, 'تعذر فتح واتساب على هذا الجهاز');
        return;
      }

      if (context.mounted) {
        _showDialogSnack(
          context,
          'ظهرت الرسالة داخل واتساب. اختار كروب رزق وأرسلها.',
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      _showDialogSnack(context, 'تعذر فتح واتساب على هذا الجهاز');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.border),
              boxShadow: AppTheme.softShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DialogHeader(item: item),
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: orderFuture == null
                          ? _NotificationOnlyDetails(item: item)
                          : FutureBuilder<_OrderDetailsData?>(
                              future: orderFuture,
                              builder: (context, snapshot) {
                                if (snapshot.connectionState ==
                                        ConnectionState.waiting ||
                                    snapshot.connectionState ==
                                        ConnectionState.active) {
                                  return const _OrderDetailsLoadingPanel();
                                }

                                final data = snapshot.data;
                                if (snapshot.hasError || data == null) {
                                  return _OrderDetailsMissingPanel(item: item);
                                }

                                return _OrderDetailsContent(
                                  item: item,
                                  details: data,
                                );
                              },
                            ),
                    ),
                  ),
                  const Divider(height: 1, color: AppTheme.border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: item.orderId.trim().isEmpty
                                    ? null
                                    : () async {
                                        await Clipboard.setData(
                                          ClipboardData(text: item.orderId.trim()),
                                        );
                                        if (!context.mounted) return;
                                        _showDialogSnack(
                                          context,
                                          'تم نسخ رقم الطلب',
                                        );
                                      },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.primary,
                                  side: BorderSide(
                                    color: AppTheme.primary.withOpacity(0.22),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                                icon: const Icon(Icons.copy_rounded, size: 17),
                                label: const Text(
                                  'نسخ رقم الطلب',
                                  style: TextStyle(
                                    fontFamily: _kFontFamily,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _openWhatsApp(context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF22C55E),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                                icon: const Icon(Icons.chat_rounded, size: 17),
                                label: const Text(
                                  'واتساب',
                                  style: TextStyle(
                                    fontFamily: _kFontFamily,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            child: const Text(
                              'إغلاق',
                              style: TextStyle(
                                fontFamily: _kFontFamily,
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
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
        ),
      ),
    );
  }
}

void _showDialogSnack(BuildContext context, String message) {
  if (!context.mounted) return;

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          message,
          textDirection: TextDirection.rtl,
          style: const TextStyle(fontFamily: _kFontFamily),
        ),
      ),
    );
}

String _notificationWhatsAppItemTitle(Map<String, dynamic> row, int index) {
  final snapshot = row['product_snapshot'];
  final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
  return _firstNonEmpty(<Object?>[
    row['product_title'],
    row['title'],
    row['name'],
    snapshotMap?['title'],
    snapshotMap?['name'],
    'منتج $index',
  ]);
}

String _notificationWhatsAppItemCode(Map<String, dynamic> row) {
  final snapshot = row['product_snapshot'];
  final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
  return _firstNonEmpty(<Object?>[
    row['selected_media_code'],
    row['product_code'],
    row['code'],
    snapshotMap?['product_code'],
    snapshotMap?['code'],
  ]);
}

String _notificationWhatsAppItemSize(Map<String, dynamic> row) {
  final snapshot = row['product_snapshot'];
  final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
  return _firstNonEmpty(<Object?>[
    row['selected_size_label'],
    row['selected_size_value'],
    row['size_label'],
    row['size'],
    snapshotMap?['selected_size_label'],
    snapshotMap?['size'],
  ]);
}

String _notificationWhatsAppItemColor(Map<String, dynamic> row) {
  final snapshot = row['product_snapshot'];
  final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
  return _firstNonEmpty(<Object?>[
    row['selected_color_label'],
    row['color_label'],
    row['color'],
    snapshotMap?['selected_color_label'],
    snapshotMap?['color_label'],
  ]);
}

String _compactPersonName(String value) {
  final text = value
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('null', '')
      .trim();

  if (text.isEmpty || text.toLowerCase() == 'null') return '';
  return text;
}

String _creatorNameFromRow(Map<String, dynamic> row) {
  final directName = _firstNonEmpty(<Object?>[
    row['full_name'],
    row['fullName'],
    row['triple_name'],
    row['tripleName'],
    row['display_name'],
    row['displayName'],
    row['name'],
    row['username'],
    row['user_name'],
    row['owner_full_name'],
    row['owner_name'],
    row['account_user_full_name'],
    row['account_user_name'],
    row['employee_full_name'],
    row['employee_name'],
    row['created_by_full_name'],
    row['created_by_name'],
  ]);

  if (directName.isNotEmpty) return _compactPersonName(directName);

  final first = _firstNonEmpty(<Object?>[
    row['first_name'],
    row['firstName'],
    row['given_name'],
  ]);
  final second = _firstNonEmpty(<Object?>[
    row['father_name'],
    row['fatherName'],
    row['middle_name'],
    row['middleName'],
  ]);
  final third = _firstNonEmpty(<Object?>[
    row['grandfather_name'],
    row['grandFatherName'],
    row['grand_father_name'],
    row['third_name'],
    row['thirdName'],
    row['last_name'],
    row['lastName'],
    row['family_name'],
    row['familyName'],
    row['surname'],
  ]);

  return _compactPersonName(<String>[
    first,
    second,
    third,
  ].where((e) => e.trim().isNotEmpty).join(' '));
}

String _creatorNameFromOrder(Map<String, dynamic> order) {
  return _creatorNameFromRow(order);
}

String _creatorNameFromNotificationData(Map<String, dynamic> data) {
  return _creatorNameFromRow(data);
}

String _compactPhoneNumber(String value) {
  final text = value
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('null', '')
      .trim();

  if (text.isEmpty || text.toLowerCase() == 'null') return '';
  return text;
}

String _creatorPhoneFromRow(Map<String, dynamic> row) {
  return _compactPhoneNumber(_firstNonEmpty(<Object?>[
    row['phone'],
    row['phone_number'],
    row['phoneNumber'],
    row['mobile'],
    row['mobile_number'],
    row['mobileNumber'],
    row['whatsapp_phone'],
    row['whatsappPhone'],
    row['whatsapp'],
    row['contact_phone'],
    row['contactPhone'],
    row['user_phone'],
    row['userPhone'],
    row['account_phone'],
    row['accountPhone'],
    row['account_user_phone'],
    row['accountUserPhone'],
    row['employee_phone'],
    row['employeePhone'],
    row['owner_phone'],
    row['ownerPhone'],
    row['created_by_phone'],
    row['createdByPhone'],
    row['phone1'],
    row['phone_1'],
  ]));
}

String _creatorPhoneFromOrder(Map<String, dynamic> order) {
  return _compactPhoneNumber(_firstNonEmpty(<Object?>[
    order['created_by_phone'],
    order['createdByPhone'],
    order['created_by_user_phone'],
    order['createdByUserPhone'],
    order['creator_phone'],
    order['creatorPhone'],
    order['creator_mobile'],
    order['creatorMobile'],
    order['user_phone'],
    order['userPhone'],
    order['owner_phone'],
    order['ownerPhone'],
    order['owner_user_phone'],
    order['ownerUserPhone'],
    order['account_user_phone'],
    order['accountUserPhone'],
    order['employee_phone'],
    order['employeePhone'],
    order['employee_mobile'],
    order['employeeMobile'],
    order['profile_phone'],
    order['profilePhone'],
  ]));
}

String _creatorPhoneFromNotificationData(Map<String, dynamic> data) {
  return _compactPhoneNumber(_firstNonEmpty(<Object?>[
    data['created_by_phone'],
    data['createdByPhone'],
    data['created_by_user_phone'],
    data['createdByUserPhone'],
    data['creator_phone'],
    data['creatorPhone'],
    data['creator_mobile'],
    data['creatorMobile'],
    data['user_phone'],
    data['userPhone'],
    data['owner_phone'],
    data['ownerPhone'],
    data['owner_user_phone'],
    data['ownerUserPhone'],
    data['account_user_phone'],
    data['accountUserPhone'],
    data['employee_phone'],
    data['employeePhone'],
    data['employee_mobile'],
    data['employeeMobile'],
    data['profile_phone'],
    data['profilePhone'],
  ]));
}

String _buildNotificationWhatsAppMessage(
  _NotificationItem item,
  _OrderDetailsData? details,
) {
  final order = details?.order ?? <String, dynamic>{};
  final data = item.data;

  final creatorName = details == null
      ? _creatorNameFromNotificationData(data)
      : _firstNonEmpty(<Object?>[
          details.creatorName,
          _creatorNameFromOrder(order),
          _creatorNameFromNotificationData(data),
        ]);

  final creatorPhone = details == null
      ? _creatorPhoneFromNotificationData(data)
      : _firstNonEmpty(<Object?>[
          details.creatorPhone,
          _creatorPhoneFromOrder(order),
          _creatorPhoneFromNotificationData(data),
        ]);

  final pageName = details == null
      ? _firstNonEmpty(<Object?>[
          data['source_page_name'],
          data['page_name'],
          data['store_name'],
          data['stors_page_name'],
        ])
      : _orderValue(
          order,
          const [
            'source_page_name',
            'page_name',
            'store_name',
            'stors_page_name',
          ],
        );

  final receiptNumber = details == null
      ? _firstNonEmpty(<Object?>[
          data['custReceiptNoOri'],
          data['cust_receipt_no_ori'],
          data['cust_receipt_no'],
          data['receipt_no'],
          data['receipt_number'],
          data['receipt_id'],
          data['receipt_code'],
          data['daily_sequence'],
          data['daily_order_number'],
          data['order_sequence'],
          data['order_no'],
          item.orderId,
        ])
      : _orderValue(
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

  final pageNumber = details == null
      ? _firstNonEmpty(<Object?>[
          data['processing_number'],
          data['source_page_phone'],
          data['page_phone'],
          data['store_phone'],
          data['page_number'],
          data['source_page_number'],
          data['store_number'],
          data['account_phone'],
        ])
      : _orderValue(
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

  final customerPhone = details == null
      ? _firstNonEmpty(<Object?>[
          data['phone'],
          data['customer_phone'],
          data['receiver_phone'],
          data['receiverPh1'],
          data['receiver_ph1'],
          data['mobile'],
        ])
      : _orderValue(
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

  final trackingNumber = details == null
      ? _firstNonEmpty(<Object?>[
          data['courier_tracking_number'],
          data['courier_tracking_no'],
          data['tracking_number'],
          data['tracking_no'],
          data['shipment_number'],
          data['shipment_no'],
          data['shipment_id'],
          data['caseid'],
          data['case_id'],
          data['logisty_caseid'],
          data['logisty_case_id'],
        ])
      : _orderValue(
          order,
          const [
            'courier_tracking_number',
            'courier_tracking_no',
            'tracking_number',
            'tracking_no',
            'shipment_number',
            'shipment_no',
            'shipment_id',
            'caseid',
            'case_id',
            'logisty_caseid',
            'logisty_case_id',
          ],
        );

  final totalAmount = details == null
      ? _moneyFromDynamic(
          _firstNonEmpty(<Object?>[
            data['total_final'],
            data['final_total'],
            data['total_amount'],
            data['sale_price'],
          ]),
        )
      : _orderMoney(
          order,
          const ['total_final', 'final_total', 'total_amount', 'sale_price'],
        );

  String clean(String value) {
    final text = value.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '—';
    return text;
  }

  return <String>[
    'السلام عليكم فريق رزق، أحتاج متابعة هذا الطلب:',
    '',
    'اسم المستخدم: ${clean(creatorName)}',
    'رقم هاتف المستخدم: ${clean(creatorPhone)}',
    'اسم البيج: ${clean(pageName)}',
    'رقم الوصل: ${clean(receiptNumber)}',
    'رقم الشحنة: ${clean(trackingNumber)}',
    'رقم البيج: ${clean(pageNumber)}',
    'هاتف الزبون: ${clean(customerPhone)}',
    'المبلغ الكلي: ${clean(totalAmount)}',
  ].join('\n');
}

class _DialogHeader extends StatelessWidget {
  final _NotificationItem item;

  const _DialogHeader({required this.item});

  @override
  Widget build(BuildContext context) {
    final palette = _paletteForItem(item);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
      decoration: BoxDecoration(
        color: palette.softColor,
        border: Border(
          bottom: BorderSide(color: palette.borderColor),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IconBubble(
            icon: palette.icon,
            color: palette.color,
            softColor: palette.iconBackground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _kFontFamily,
                    fontSize: 14.5,
                    height: 1.35,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  item.body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _kFontFamily,
                    fontSize: 11.8,
                    height: 1.5,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  children: [
                    _TinyDialogChip(
                      icon: Icons.access_time_rounded,
                      label: _relativeTime(item.createdAt),
                      color: Colors.black.withOpacity(0.48),
                      background: Colors.white.withOpacity(0.72),
                    ),
                    if (item.orderId.trim().isNotEmpty)
                      _TinyDialogChip(
                        icon: Icons.receipt_long_rounded,
                        label: 'طلب #${_shortOrderId(item.orderId)}',
                        color: palette.color,
                        background: Colors.white,
                      ),
                    if (item.orderStatus.trim().isNotEmpty)
                      _TinyDialogChip(
                        icon: Icons.info_rounded,
                        label: _arabicOrderStatus(item.orderStatus),
                        color: palette.color,
                        background: Colors.white,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TinyDialogChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color background;

  const _TinyDialogChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.background,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.13)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 10.7,
              color: color,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderDetailsLoadingPanel extends StatelessWidget {
  const _OrderDetailsLoadingPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'جاري تحميل تفاصيل الطلب...',
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 12.5,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderDetailsMissingPanel extends StatelessWidget {
  final _NotificationItem item;

  const _OrderDetailsMissingPanel({required this.item});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NotificationOnlyDetails(item: item),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7ED),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFDAB5)),
          ),
          child: const Text(
            'ما كدرنا نجيب تفاصيل الطلب من قاعدة البيانات حالياً. قد يكون الطلب غير تابع لهذا الحساب أو الاتصال غير مستقر.',
            textAlign: TextAlign.start,
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 11.7,
              height: 1.55,
              color: Color(0xFF9A4A10),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationOnlyDetails extends StatelessWidget {
  final _NotificationItem item;

  const _NotificationOnlyDetails({required this.item});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _DialogSectionTitle(
          icon: Icons.notifications_rounded,
          title: 'تفاصيل التبليغ',
        ),
        const SizedBox(height: 8),
        _DialogInfoBox(
          children: [
            _DialogInfoRow(label: 'العنوان', value: item.title),
            _DialogInfoRow(label: 'النص', value: item.body),
            _DialogInfoRow(label: 'نوع التبليغ', value: item.type),
            _DialogInfoRow(
              label: 'وقت التبليغ',
              value: _formatDateTime(item.createdAt),
            ),
            if (item.orderId.trim().isNotEmpty)
              _DialogInfoRow(label: 'رقم الطلب', value: item.orderId),
            if (item.orderStatus.trim().isNotEmpty)
              _DialogInfoRow(
                label: 'حالة الطلب',
                value: _arabicOrderStatus(item.orderStatus),
              ),
          ],
        ),
      ],
    );
  }
}

class _OrderDetailsContent extends StatelessWidget {
  final _NotificationItem item;
  final _OrderDetailsData details;

  const _OrderDetailsContent({
    required this.item,
    required this.details,
  });

  @override
  Widget build(BuildContext context) {
    final order = details.order;
    final status = _firstNonEmpty(<Object?>[
      order['status'],
      order['order_status'],
      item.orderStatus,
    ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _DialogSectionTitle(
          icon: Icons.receipt_long_rounded,
          title: 'تفاصيل الطلب',
        ),
        const SizedBox(height: 8),
        _DialogInfoBox(
          children: [
            _DialogInfoRow(
              label: 'رقم الطلب',
              value: _firstNonEmpty(<Object?>[order['id'], item.orderId]),
            ),
            _DialogInfoRow(
              label: 'الحالة',
              value: _arabicOrderStatus(status),
              highlight: true,
            ),
            _DialogInfoRow(
              label: 'اسم الزبون',
              value: _orderValue(order, const [
                'customer_name',
                'customerName',
                'client_name',
                'name',
              ]),
            ),
            _DialogInfoRow(
              label: 'رقم الهاتف',
              value: _orderValue(order, const ['phone', 'customer_phone']),
            ),
            _DialogInfoRow(
              label: 'هاتف احتياطي',
              value: _orderValue(order, const [
                'alternate_phone',
                'alt_phone',
                'second_phone',
              ]),
            ),
            _DialogInfoRow(
              label: 'المحافظة',
              value: _orderValue(order, const ['governorate', 'state']),
            ),
            _DialogInfoRow(
              label: 'المنطقة / القضاء',
              value: _orderValue(order, const ['city', 'district', 'area']),
            ),
            _DialogInfoRow(
              label: 'نقطة دالة',
              value: _orderValue(order, const ['landmark', 'address']),
            ),
            _DialogInfoRow(
              label: 'اسم الصفحة',
              value: _orderValue(order, const [
                'source_page_name',
                'page_name',
                'store_name',
              ]),
            ),
            _DialogInfoRow(
              label: 'شركة التوصيل',
              value: _orderValue(order, const [
                'courier_company_name',
                'delivery_company',
              ]),
            ),
            _DialogInfoRow(
              label: 'رقم الشحنة',
              value: _orderValue(order, const [
                'courier_tracking_number',
                'courier_tracking_no',
                'tracking_number',
                'caseid',
              ]),
            ),
            _DialogInfoRow(
              label: 'تاريخ الطلب',
              value: _formatDateTimeFromDynamic(order['created_at']),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const _DialogSectionTitle(
          icon: Icons.payments_rounded,
          title: 'المبالغ',
        ),
        const SizedBox(height: 8),
        _DialogInfoBox(
          children: [
            _DialogInfoRow(
              label: 'المبلغ الكلي',
              value: _orderMoney(order, const [
                'total_final',
                'final_total',
                'total_amount',
                'sale_price',
              ]),
            ),
            _DialogInfoRow(
              label: 'سعر المنتجات',
              value: _orderMoney(order, const ['subtotal', 'sale_price']),
            ),
            _DialogInfoRow(
              label: 'التوصيل',
              value: _orderMoney(order, const ['delivery_fee']),
            ),
            _DialogInfoRow(
              label: 'الخصم',
              value: _orderMoney(order, const ['discount']),
            ),
            _DialogInfoRow(
              label: 'الربح',
              value: _orderMoney(order, const ['profit_total']),
              highlight: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const _DialogSectionTitle(
          icon: Icons.inventory_2_rounded,
          title: 'المنتجات',
        ),
        const SizedBox(height: 8),
        if (details.items.isEmpty)
          const _EmptyOrderItemsBox()
        else
          _OrderItemsBox(items: details.items),
        const SizedBox(height: 12),
        const _DialogSectionTitle(
          icon: Icons.notes_rounded,
          title: 'الملاحظات',
        ),
        const SizedBox(height: 8),
        _DialogInfoBox(
          children: [
            _DialogInfoRow(
              label: 'ملاحظات الطلب',
              value: _orderValue(order, const ['notes', 'note']),
            ),
            _DialogInfoRow(
              label: 'ملاحظات التوصيل',
              value: _orderValue(order, const ['courier_notes', 'delivery_notes']),
            ),
          ],
        ),
      ],
    );
  }
}

class _DialogSectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _DialogSectionTitle({
    required this.icon,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: AppTheme.primary),
        const SizedBox(width: 6),
        Text(
          title,
          style: const TextStyle(
            fontFamily: _kFontFamily,
            fontSize: 13,
            color: AppTheme.textPrimary,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}

class _DialogInfoBox extends StatelessWidget {
  final List<Widget> children;

  const _DialogInfoBox({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft.withOpacity(0.55),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              const Divider(height: 13, color: AppTheme.border),
          ],
        ],
      ),
    );
  }
}

class _DialogInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _DialogInfoRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final safeValue = value.trim().isEmpty ? '—' : value.trim();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 11.2,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w800,
              height: 1.45,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            safeValue,
            textAlign: TextAlign.start,
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 11.8,
              color: highlight ? AppTheme.primary : AppTheme.textPrimary,
              fontWeight: highlight ? FontWeight.w900 : FontWeight.w800,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyOrderItemsBox extends StatelessWidget {
  const _EmptyOrderItemsBox();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft.withOpacity(0.55),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppTheme.border),
      ),
      child: const Text(
        'ماكو تفاصيل منتجات محفوظة لهذا الطلب.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: _kFontFamily,
          fontSize: 11.8,
          color: AppTheme.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _OrderItemsBox extends StatelessWidget {
  final List<Map<String, dynamic>> items;

  const _OrderItemsBox({required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft.withOpacity(0.55),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          for (int index = 0; index < items.length; index++) ...[
            _OrderItemTile(
              row: items[index],
              index: index + 1,
            ),
            if (index != items.length - 1)
              const Divider(height: 1, color: AppTheme.border),
          ],
        ],
      ),
    );
  }
}

class _OrderItemTile extends StatelessWidget {
  final Map<String, dynamic> row;
  final int index;

  const _OrderItemTile({
    required this.row,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    final snapshot = row['product_snapshot'];
    final snapshotMap = snapshot is Map ? Map<String, dynamic>.from(snapshot) : null;
    final title = _firstNonEmpty(<Object?>[
      row['product_title'],
      row['title'],
      row['name'],
      snapshotMap?['title'],
      snapshotMap?['name'],
      'منتج $index',
    ]);
    final code = _firstNonEmpty(<Object?>[
      row['selected_media_code'],
      row['product_code'],
      row['code'],
      snapshotMap?['product_code'],
      snapshotMap?['code'],
    ]);
    final qty = _firstNonEmpty(<Object?>[row['quantity'], '1']);
    final color = _firstNonEmpty(<Object?>[
      row['selected_color_label'],
      row['color_label'],
      snapshotMap?['selected_color_label'],
    ]);
    final size = _firstNonEmpty(<Object?>[
      row['selected_size_label'],
      row['selected_size_value'],
      row['size_label'],
      snapshotMap?['selected_size_label'],
    ]);
    final lineTotal = _moneyFromDynamic(
      _firstNonEmpty(<Object?>[
        row['line_total'],
        row['total'],
        row['sale_price'],
        row['unit_price'],
      ]),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: Text(
              '$index',
              style: const TextStyle(
                fontFamily: _kFontFamily,
                fontSize: 11,
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _kFontFamily,
                    fontSize: 12.2,
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w900,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    _TinyDialogChip(
                      icon: Icons.numbers_rounded,
                      label: 'الكمية: $qty',
                      color: AppTheme.textSecondary,
                      background: Colors.white,
                    ),
                    if (code.isNotEmpty)
                      _TinyDialogChip(
                        icon: Icons.qr_code_rounded,
                        label: code,
                        color: AppTheme.primary,
                        background: Colors.white,
                      ),
                    if (size.isNotEmpty)
                      _TinyDialogChip(
                        icon: Icons.straighten_rounded,
                        label: size,
                        color: AppTheme.textSecondary,
                        background: Colors.white,
                      ),
                    if (color.isNotEmpty)
                      _TinyDialogChip(
                        icon: Icons.palette_rounded,
                        label: color,
                        color: AppTheme.textSecondary,
                        background: Colors.white,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            lineTotal,
            style: const TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 11.5,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationItem {
  final String id;
  final String title;
  final String body;
  final String type;
  final String status;
  final String orderId;
  final String orderStatus;
  final DateTime createdAt;
  final DateTime? readAt;
  final Map<String, dynamic> data;

  const _NotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.status,
    required this.orderId,
    required this.orderStatus,
    required this.createdAt,
    required this.readAt,
    required this.data,
  });

  bool get isRead =>
      readAt != null || status.trim().toLowerCase() == 'read';

  _NotificationItem copyWith({
    String? status,
    DateTime? readAt,
  }) {
    return _NotificationItem(
      id: id,
      title: title,
      body: body,
      type: type,
      status: status ?? this.status,
      orderId: orderId,
      orderStatus: orderStatus,
      createdAt: createdAt,
      readAt: readAt ?? this.readAt,
      data: data,
    );
  }

  factory _NotificationItem.fromMap(Map<String, dynamic> map) {
    final rawData = map['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};

    return _NotificationItem(
      id: _clean(map['id']),
      title: _firstNonEmpty(<Object?>[
        map['title'],
        data['title'],
        'تبليغ جديد',
      ]),
      body: _firstNonEmpty(<Object?>[
        map['body'],
        map['message'],
        data['body'],
        data['message'],
        'لديك تحديث جديد داخل رزق.',
      ]),
      type: _firstNonEmpty(<Object?>[
        map['type'],
        data['type'],
        'order_update',
      ]),
      status: _firstNonEmpty(<Object?>[
        map['status'],
        'unread',
      ]),
      orderId: _firstNonEmpty(<Object?>[
        map['order_id'],
        data['order_id'],
      ]),
      orderStatus: _firstNonEmpty(<Object?>[
        map['order_status'],
        data['order_status'],
        data['status'],
      ]),
      createdAt: DateTime.tryParse(_clean(map['created_at']))?.toLocal() ??
          DateTime.now(),
      readAt: DateTime.tryParse(_clean(map['read_at']))?.toLocal(),
      data: data,
    );
  }
}

class _TopSummaryBar extends StatelessWidget {
  final int unreadCount;
  final int totalCount;
  final bool isMarkingAllRead;
  final VoidCallback? onMarkAllRead;

  const _TopSummaryBar({
    required this.unreadCount,
    required this.totalCount,
    required this.isMarkingAllRead,
    required this.onMarkAllRead,
  });

  @override
  Widget build(BuildContext context) {
    final hasUnread = unreadCount > 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hasUnread
                  ? AppTheme.primary.withOpacity(0.10)
                  : const Color(0xFFEFFAF4),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              hasUnread
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_none_rounded,
              color: hasUnread ? AppTheme.primary : const Color(0xFF239A64),
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasUnread
                  ? '$unreadCount تبليغ غير مقروء'
                  : totalCount == 0
                      ? 'ماكو تبليغات حالياً'
                      : 'كل التبليغات مقروءة',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: _kFontFamily,
                fontSize: 13,
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onMarkAllRead,
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: isMarkingAllRead
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.primary,
                    ),
                  )
                : const Text(
                    'تحديد كمقروء',
                    style: TextStyle(
                      fontFamily: _kFontFamily,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}


class _NotificationsSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _NotificationsSearchBar({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: TextField(
        controller: controller,
        textDirection: TextDirection.rtl,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
        style: const TextStyle(
          fontFamily: _kFontFamily,
          fontSize: 12.5,
          color: AppTheme.textPrimary,
          fontWeight: FontWeight.w800,
        ),
        decoration: InputDecoration(
          hintText: 'ابحث برقم الطلب أو رقم الشحنة',
          hintStyle: TextStyle(
            fontFamily: _kFontFamily,
            fontSize: 12.2,
            color: Colors.black.withOpacity(0.38),
            fontWeight: FontWeight.w700,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: AppTheme.primary.withOpacity(0.78),
          ),
          suffixIcon: hasQuery
              ? IconButton(
                  tooltip: 'مسح البحث',
                  onPressed: onClear,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: Colors.black.withOpacity(0.45),
                  ),
                )
              : null,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}

class _NoNotificationsSearchResultsPanel extends StatelessWidget {
  final String query;

  const _NoNotificationsSearchResultsPanel({required this.query});

  @override
  Widget build(BuildContext context) {
    final safeQuery = query.trim();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppTheme.surfaceSoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.manage_search_rounded,
              color: Colors.black.withOpacity(0.45),
              size: 27,
            ),
          ),
          const SizedBox(height: 11),
          const Text(
            'ماكو تبليغ مطابق',
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 14.2,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            safeQuery.isEmpty
                ? 'جرّب تبحث برقم الطلب أو رقم الشحنة.'
                : 'ما لقينا تبليغ مرتبط بـ "$safeQuery" ضمن تبليغات شركة التوصيل.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 11.8,
              height: 1.55,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final _NotificationItem item;
  final VoidCallback onTap;
  const _NotificationCard({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _paletteForItem(item);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
          decoration: BoxDecoration(
            color: item.isRead ? Colors.white : palette.softColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: item.isRead ? AppTheme.border : palette.borderColor,
            ),
            boxShadow: AppTheme.softShadow,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IconBubble(
                icon: palette.icon,
                color: palette.color,
                softColor: palette.iconBackground,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: _kFontFamily,
                                fontSize: 13,
                                height: 1.25,
                                color: AppTheme.textPrimary,
                                fontWeight:
                                    item.isRead ? FontWeight.w800 : FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (!item.isRead)
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(top: 5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.primary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: _kFontFamily,
                          fontSize: 11.7,
                          height: 1.55,
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.access_time_rounded,
                            size: 13,
                            color: Colors.black.withOpacity(0.36),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _relativeTime(item.createdAt),
                            style: TextStyle(
                              fontFamily: _kFontFamily,
                              fontSize: 10.5,
                              color: Colors.black.withOpacity(0.45),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (item.orderId.trim().isNotEmpty) ...[
                            const SizedBox(width: 9),
                            Container(
                              width: 3,
                              height: 3,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withOpacity(0.25),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'طلب #${_shortOrderId(item.orderId)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: _kFontFamily,
                                  fontSize: 10.5,
                                  color: palette.color,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),

                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconBubble extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color softColor;

  const _IconBubble({
    required this.icon,
    required this.color,
    required this.softColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: softColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, size: 19, color: color),
    );
  }
}

class _EmptyNotificationsPanel extends StatelessWidget {
  const _EmptyNotificationsPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 34, 16, 34),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: AppTheme.surfaceSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(
              Icons.notifications_none_rounded,
              color: Colors.black.withOpacity(0.45),
              size: 28,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'ماكو تبليغات بعد',
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 15,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'تحديثات شركة التوصيل المهمة فقط راح تظهر هنا بشكل واضح.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: _kFontFamily,
              fontSize: 12,
              height: 1.55,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorPanel({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF2F2),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFFD7D7)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: Color(0xFFC94141)),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontFamily: _kFontFamily,
                fontSize: 11.5,
                color: Color(0xFF9B2828),
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: const Text(
              'إعادة',
              style: TextStyle(
                fontFamily: _kFontFamily,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationPalette {
  final IconData icon;
  final Color color;
  final Color softColor;
  final Color iconBackground;
  final Color borderColor;

  const _NotificationPalette({
    required this.icon,
    required this.color,
    required this.softColor,
    required this.iconBackground,
    required this.borderColor,
  });
}

_NotificationPalette _paletteForItem(_NotificationItem item) {
  final type = item.type.trim().toLowerCase();
  final status = item.orderStatus.trim().toLowerCase();

  if (type.contains('tracking') || type.contains('shipment')) {
    return const _NotificationPalette(
      icon: Icons.local_shipping_rounded,
      color: Color(0xFF2563EB),
      softColor: Color(0xFFF3F7FF),
      iconBackground: Color(0xFFE6EFFF),
      borderColor: Color(0xFFD5E4FF),
    );
  }

  if (status == 'delivered' || type.contains('delivered')) {
    return const _NotificationPalette(
      icon: Icons.task_alt_rounded,
      color: Color(0xFF168957),
      softColor: Color(0xFFF1FFF7),
      iconBackground: Color(0xFFE0F8EA),
      borderColor: Color(0xFFCBEEDB),
    );
  }

  if (status == 'returned' ||
      status == 'partial_returned' ||
      type.contains('return')) {
    return const _NotificationPalette(
      icon: Icons.assignment_return_rounded,
      color: Color(0xFFD45A12),
      softColor: Color(0xFFFFF7ED),
      iconBackground: Color(0xFFFFECD7),
      borderColor: Color(0xFFFFDAB5),
    );
  }

  if (status == 'rejected' ||
      status == 'cancelled' ||
      status == 'canceled' ||
      status == 'cncl' ||
      status == 'deleted' ||
      type.contains('rejected') ||
      type.contains('cancel')) {
    return const _NotificationPalette(
      icon: Icons.cancel_rounded,
      color: Color(0xFFD13E52),
      softColor: Color(0xFFFFF3F5),
      iconBackground: Color(0xFFFFE1E6),
      borderColor: Color(0xFFFFCCD6),
    );
  }

  if (status == 'delayed' ||
      status == 'postponed' ||
      status == 'deferred' ||
      status == 'rescheduled' ||
      status == 'hold' ||
      type.contains('delay') ||
      type.contains('postpone')) {
    return const _NotificationPalette(
      icon: Icons.schedule_rounded,
      color: Color(0xFF7C3AED),
      softColor: Color(0xFFF6F1FF),
      iconBackground: Color(0xFFEDE2FF),
      borderColor: Color(0xFFE2D4FF),
    );
  }

  return _NotificationPalette(
    icon: Icons.notifications_rounded,
    color: AppTheme.primary,
    softColor: const Color(0xFFF7F8FF),
    iconBackground: AppTheme.primary.withOpacity(0.10),
    borderColor: AppTheme.primary.withOpacity(0.18),
  );
}

String _clean(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String _firstNonEmpty(Iterable<Object?> values) {
  for (final value in values) {
    final text = _clean(value);
    if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
  }
  return '';
}

String _normalizeNotificationKeyword(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'\s+'), ' ');
}

String _normalizeNotificationSearch(String value) {
  return _normalizeNotificationKeyword(value)
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), '');
}

bool _containsAnyDeliveryKeyword(String text) {
  final value = _normalizeNotificationKeyword(text);
  if (value.isEmpty) return false;

  const keywords = <String>[
    'قيد التوصيل',
    'تم التوصيل',
    'راجع جزئي',
    'راجع',
    'رواجع',
    'ملغي',
    'ملغى',
    'الغاء',
    'الغيت',
    'تم الالغاء',
    'مؤجل',
    'موجل',
    'تاجيل',
    'تم التاجيل',
    'delivery',
    'delivering',
    'onway',
    'on way',
    'delivered',
    'returned',
    'return',
    'partial returned',
    'partial_returned',
    'partialreturned',
    'part returned',
    'cancelled',
    'canceled',
    'cancel',
    'cncl',
    'deleted',
    'delayed',
    'delay',
    'postponed',
    'postpone',
    'deferred',
    'rescheduled',
    'shipment delayed',
  ];

  for (final keyword in keywords) {
    if (value.contains(_normalizeNotificationKeyword(keyword))) return true;
  }

  return false;
}

bool _isAllowedDeliveryStatus(String status) {
  final value = _normalizeNotificationKeyword(status)
      .replaceAll('-', '_')
      .replaceAll(' ', '_');
  if (value.isEmpty) return false;

  const statuses = <String>{
    'delivering',
    'onway',
    'on_way',
    'out_for_delivery',
    'outfordelivery',
    'in_delivery',
    'indelivery',
    'delivered',
    'delivered_change_price',
    'returned',
    'return',
    'rtn',
    'partial_returned',
    'partialreturned',
    'part_returned',
    'partial_delivered',
    'part_delivered',
    'cancelled',
    'canceled',
    'cancel',
    'cncl',
    'deleted',
    'rejected',
    'delayed',
    'delay',
    'postponed',
    'postpone',
    'deferred',
    'rescheduled',
    'hold',
  };

  return statuses.contains(value);
}

bool _isDeliveryCompanyNotification(_NotificationItem item) {
  final statusCandidates = <String>{
    item.orderStatus,
    _clean(item.data['order_status']),
    _clean(item.data['status']),
    _clean(item.data['shipment_status']),
    _clean(item.data['shipmentStatus']),
    _clean(item.data['courier_status']),
    _clean(item.data['delivery_status']),
    _clean(item.data['logisty_status']),
    _clean(item.data['mapped_status']),
    _clean(item.data['mappedStatus']),
  }..removeWhere((e) => e.trim().isEmpty);

  if (statusCandidates.any(_isAllowedDeliveryStatus)) return true;

  final type = _normalizeNotificationKeyword(item.type);
  final isDeliveryTyped = type.contains('shipment') ||
      type.contains('tracking') ||
      type.contains('courier') ||
      type.contains('delivery') ||
      type.contains('logisty');

  final textCandidates = <String>[
    item.title,
    item.body,
    item.type,
    ...item.data.values.map(_clean),
  ].join(' ');

  if (_containsAnyDeliveryKeyword(textCandidates)) return true;

  return isDeliveryTyped && statusCandidates.any(_isAllowedDeliveryStatus);
}

String _orderValue(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final text = _clean(row[key]);
    if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
  }
  return '—';
}

String _orderMoney(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key];
    if (value == null) continue;
    final text = _clean(value);
    if (text.isEmpty || text.toLowerCase() == 'null') continue;
    return _moneyFromDynamic(value);
  }
  return '—';
}

String _moneyFromDynamic(dynamic value) {
  final raw = _clean(value).replaceAll(',', '');
  if (raw.isEmpty || raw.toLowerCase() == 'null') return '—';

  final parsed = num.tryParse(raw);
  if (parsed == null) return _clean(value);

  final fixed = parsed.round().toString();
  final chars = fixed.split('').reversed.toList();
  final buffer = StringBuffer();

  for (int i = 0; i < chars.length; i++) {
    if (i != 0 && i % 3 == 0) buffer.write(',');
    buffer.write(chars[i]);
  }

  return '${buffer.toString().split('').reversed.join()} د.ع';
}

String _formatDateTimeFromDynamic(dynamic value) {
  final parsed = DateTime.tryParse(_clean(value));
  if (parsed == null) return '—';
  return _formatDateTime(parsed.toLocal());
}

String _formatDateTime(DateTime time) {
  final day = time.day.toString().padLeft(2, '0');
  final month = time.month.toString().padLeft(2, '0');
  final year = time.year.toString();
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$year/$month/$day - $hour:$minute';
}

String _arabicOrderStatus(String status) {
  final value = status.trim().toLowerCase();
  switch (value) {
    case 'reviewing':
    case 'new':
      return 'قيد المراجعة';
    case 'preparing':
      return 'قيد التجهيز';
    case 'ready_for_courier':
    case 'readyforcourier':
    case 'ready':
      return 'جاهز للتسليم';
    case 'delivering':
    case 'onway':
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
    case 'cncl':
    case 'deleted':
      return 'ملغي';
    case 'delayed':
    case 'delay':
    case 'postponed':
    case 'deferred':
    case 'rescheduled':
    case 'hold':
      return 'مؤجل';
    default:
      return status.trim().isEmpty ? '—' : status.trim();
  }
}

String _relativeTime(DateTime time) {
  final now = DateTime.now();
  final diff = now.difference(time);

  if (diff.inSeconds < 45) return 'الآن';
  if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} دقيقة';
  if (diff.inHours < 24) return 'قبل ${diff.inHours} ساعة';
  if (diff.inDays == 1) return 'أمس';
  if (diff.inDays < 7) return 'قبل ${diff.inDays} أيام';

  final day = time.day.toString().padLeft(2, '0');
  final month = time.month.toString().padLeft(2, '0');
  final year = time.year.toString();
  return '$year/$month/$day';
}

String _shortOrderId(String orderId) {
  final value = orderId.trim();
  if (value.length <= 8) return value;
  return value.substring(value.length - 8);
}
