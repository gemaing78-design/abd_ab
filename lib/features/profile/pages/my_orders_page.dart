
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';

const MethodChannel _kRizqOrderNotificationChannel =
    MethodChannel('rizq/notifications');

class MyOrdersPage extends StatefulWidget {
  static const String _fontFamily = 'Tajawal';

  final String? effectiveAccountUserId;
  final String? effectiveAccountPhone;
  final String? effectiveAccountFullName;
  final String? effectiveAccountEmail;

  const MyOrdersPage({
    super.key,
    this.effectiveAccountUserId,
    this.effectiveAccountPhone,
    this.effectiveAccountFullName,
    this.effectiveAccountEmail,
  });

  static Widget withTajawalTheme(BuildContext context, Widget child) {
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
        style: const TextStyle(fontFamily: _fontFamily),
        child: child,
      ),
    );
  }

  @override
  State<MyOrdersPage> createState() => _MyOrdersPageState();
}

enum _OrdersFilter {
  all,
  reviewing,
  needsReview,
  preparing,
  readyForCourier,
  delivering,
  delivered,
  returned,
  partialReturned,
  rejected,
}

class _OwnedPageInfo {
  final String id;
  final String title;
  final String usernameKey;
  final String phoneKey;

  const _OwnedPageInfo({
    required this.id,
    required this.title,
    required this.usernameKey,
    required this.phoneKey,
  });
}

class _OrdersFetchResult {
  final List<Map<String, dynamic>> rows;
  final bool hasMore;

  const _OrdersFetchResult({
    required this.rows,
    required this.hasMore,
  });
}

class _UserLookupKeys {
  final Set<String> ids;
  final Set<String> usernames;
  final Set<String> phones;
  final Set<String> texts;

  const _UserLookupKeys({
    required this.ids,
    required this.usernames,
    required this.phones,
    required this.texts,
  });

  bool matchesAny(dynamic value) {
    if (_normalizeIdKey(value).isNotEmpty && ids.contains(_normalizeIdKey(value))) {
      return true;
    }
    if (_normalizeUsernameKey(value).isNotEmpty &&
        usernames.contains(_normalizeUsernameKey(value))) {
      return true;
    }
    if (_normalizePhoneKey(value).isNotEmpty &&
        phones.contains(_normalizePhoneKey(value))) {
      return true;
    }
    if (_normalizeTextKey(value).isNotEmpty &&
        texts.contains(_normalizeTextKey(value))) {
      return true;
    }
    return false;
  }

  bool get isEmpty =>
      ids.isEmpty && usernames.isEmpty && phones.isEmpty && texts.isEmpty;
}

class _MyOrdersPageState extends State<MyOrdersPage> {
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _error;
  DateTime? _lastLoadedAt;

  _OrdersFilter _selectedFilter = _OrdersFilter.all;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';
  List<_OrderViewModel> _orders = <_OrderViewModel>[];

  int _ordersDataVersion = 0;
  int? _filterCountsVersion;
  int? _statusFilteredVersion;
  int? _filteredOrdersVersion;
  int? _visibleTotalVersion;
  _OrdersFilter? _statusFilteredFilter;
  _OrdersFilter? _filteredOrdersFilter;
  String? _filteredOrdersQuery;
  double? _visibleTotalMemoValue;
  final Map<_OrdersFilter, int> _filterCountsMemo = <_OrdersFilter, int>{};
  final Map<String, String> _orderSearchTextMemo = <String, String>{};
  final Map<String, String> _orderSearchDigitsMemo = <String, String>{};
  List<_OrderViewModel>? _statusFilteredOrdersMemo;
  List<_OrderViewModel>? _filteredOrdersMemo;

  RealtimeChannel? _ordersNotificationChannel;
  Timer? _realtimeReloadDebounce;
  final Map<String, String> _knownOrderNotificationStates = <String, String>{};
  bool _ordersNotificationsPrimed = false;
  bool _didAskNotificationPermission = false;
  final Set<String> _deletingOrderIds = <String>{};
  final Set<String> _deletingShipmentIds = <String>{};

  static const int _ordersInitialLimit = 45;
  static const int _ordersLoadMoreStep = 45;

  int _loadedOrdersLimit = _ordersInitialLimit;
  bool _hasMoreOrders = false;
  bool _isLoadingMoreOrders = false;

  bool get _usesForcedOwnerContext {
    final currentId = (supabase.auth.currentUser?.id ?? '').trim();
    final forcedId = (widget.effectiveAccountUserId ?? '').trim();
    if (forcedId.isNotEmpty && forcedId != currentId) {
      return true;
    }
    return (widget.effectiveAccountPhone ?? '').trim().isNotEmpty ||
        (widget.effectiveAccountFullName ?? '').trim().isNotEmpty ||
        (widget.effectiveAccountEmail ?? '').trim().isNotEmpty;
  }

  void _invalidateOrdersDerivedMemo() {
    _filterCountsVersion = null;
    _statusFilteredVersion = null;
    _filteredOrdersVersion = null;
    _visibleTotalVersion = null;
    _statusFilteredFilter = null;
    _filteredOrdersFilter = null;
    _filteredOrdersQuery = null;
    _visibleTotalMemoValue = null;
    _filterCountsMemo.clear();
    _orderSearchTextMemo.clear();
    _orderSearchDigitsMemo.clear();
    _statusFilteredOrdersMemo = null;
    _filteredOrdersMemo = null;
  }

  void _setOrders(List<_OrderViewModel> orders) {
    _orders = orders;
    _ordersDataVersion++;
    _invalidateOrdersDerivedMemo();
  }

  int _removeOrderFromLocalState(_OrderViewModel order) {
    final orderId = order.id.trim();
    if (orderId.isEmpty) return -1;

    final index = _orders.indexWhere((item) => item.id.trim() == orderId);
    if (index < 0) return -1;

    setState(() {
      final nextOrders = List<_OrderViewModel>.from(_orders)..removeAt(index);
      _setOrders(nextOrders);
    });

    return index;
  }

  void _restoreOrderToLocalState(_OrderViewModel order, int originalIndex) {
    final orderId = order.id.trim();
    if (orderId.isEmpty) return;
    if (_orders.any((item) => item.id.trim() == orderId)) return;

    setState(() {
      final nextOrders = List<_OrderViewModel>.from(_orders);
      final safeIndex = originalIndex < 0 || originalIndex > nextOrders.length
          ? nextOrders.length
          : originalIndex;
      nextOrders.insert(safeIndex, order);
      _setOrders(nextOrders);
    });
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_handleSearchChanged);
    _loadOrders();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        _setupOrdersNotificationChannel();
        unawaited(_requestNotificationPermissionOnce());
      });
    });
  }

  @override
  void dispose() {
    _disposeOrdersNotificationChannel();
    _realtimeReloadDebounce?.cancel();
    _searchDebounce?.cancel();
    _searchController.removeListener(_handleSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _handleSearchChanged() {
    final value = _searchController.text.trim();
    if (value == _searchQuery) return;

    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;

      final latestValue = _searchController.text.trim();
      if (latestValue == _searchQuery) return;

      setState(() {
        _searchQuery = latestValue;
        _filteredOrdersVersion = null;
        _visibleTotalVersion = null;
        _filteredOrdersMemo = null;
        _visibleTotalMemoValue = null;
      });
    });
  }

  void _setupOrdersNotificationChannel() {
    if (_ordersNotificationChannel != null) return;

    try {
      final currentUserId = (supabase.auth.currentUser?.id ?? '').trim();
      final forcedUserId = (widget.effectiveAccountUserId ?? '').trim();
      final forcedPhone = _normalizePhoneKey(widget.effectiveAccountPhone);
      final channelKey = <String>[
        currentUserId,
        forcedUserId,
        forcedPhone,
        (widget.effectiveAccountFullName ?? '').trim().toLowerCase(),
        (widget.effectiveAccountEmail ?? '').trim().toLowerCase(),
      ].where((e) => e.trim().isNotEmpty).join('_');

      final channel = supabase.channel(
        'rizq-my-orders-notifications-${channelKey.hashCode}',
      )
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'customer_orders',
          callback: (_) => _handleOrdersRealtimeChange(),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'customer_orders',
          callback: (_) => _handleOrdersRealtimeChange(),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'customer_orders',
          callback: (_) => _handleOrdersRealtimeChange(),
        );

      _ordersNotificationChannel = channel;
      channel.subscribe();
    } catch (_) {}
  }

  void _disposeOrdersNotificationChannel() {
    final channel = _ordersNotificationChannel;
    if (channel == null) return;

    try {
      supabase.removeChannel(channel);
    } catch (_) {}

    _ordersNotificationChannel = null;
  }

  void _handleOrdersRealtimeChange() {
    if (!mounted) return;

    _realtimeReloadDebounce?.cancel();
    _realtimeReloadDebounce = Timer(const Duration(milliseconds: 900), () {
      if (!mounted || _isLoading || _isRefreshing || _isLoadingMoreOrders) {
        return;
      }
      unawaited(_loadOrders(refresh: true));
    });
  }

  Future<void> _requestNotificationPermissionOnce() async {
    if (_didAskNotificationPermission) return;
    _didAskNotificationPermission = true;
    await _ensureNotificationPermission();
  }

  Future<bool> _ensureNotificationPermission() async {
    try {
      final status = await Permission.notification.status;
      if (status.isGranted || status.isLimited) return true;
      if (status.isPermanentlyDenied || status.isRestricted) return false;

      final requested = await Permission.notification.request();
      return requested.isGranted || requested.isLimited;
    } catch (_) {
      return true;
    }
  }

  void _handleOrdersLoadedForNotifications(List<_OrderViewModel> orders) {
    if (orders.isEmpty) {
      if (!_ordersNotificationsPrimed) {
        _ordersNotificationsPrimed = true;
      }
      return;
    }

    if (!_ordersNotificationsPrimed) {
      _knownOrderNotificationStates
        ..clear()
        ..addEntries(
          orders.map(
            (order) => MapEntry(order.id, _notificationStateKeyForOrder(order)),
          ),
        );
      _ordersNotificationsPrimed = true;
      return;
    }

    final currentIds = orders.map((order) => order.id).toSet();
    _knownOrderNotificationStates.removeWhere(
      (orderId, _) => !currentIds.contains(orderId),
    );

    for (final order in orders) {
      final orderId = order.id.trim();
      if (orderId.isEmpty) continue;

      final currentStateKey = _notificationStateKeyForOrder(order);
      final previousStateKey = _knownOrderNotificationStates[orderId];
      _knownOrderNotificationStates[orderId] = currentStateKey;

      if (previousStateKey == null) {
        _showOrderNotification(
          title: 'طلب جديد',
          body: _newOrderNotificationBody(order),
        );
        continue;
      }

      final previousStatus = previousStateKey.split('|').first;
      if (previousStatus != order.normalizedStatus) {
        final copy = _statusNotificationCopy(order);
        _showOrderNotification(title: copy.title, body: copy.body);
        continue;
      }

      final previousTracking = _stateKeyPart(previousStateKey, 1);
      final currentTracking = order.courierTrackingNumber.trim();
      if (previousTracking != currentTracking && currentTracking.isNotEmpty) {
        _showOrderNotification(
          title: 'تحديث الشحنة',
          body: 'تم ربط طلب #${order.shortId} بشحنة رقم $currentTracking.',
        );
      }
    }
  }

  String _notificationStateKeyForOrder(_OrderViewModel order) {
    return <String>[
      order.normalizedStatus.trim().toLowerCase(),
      order.courierTrackingNumber.trim(),
      order.totalAmount.toStringAsFixed(0),
      order.itemsCount.toString(),
    ].join('|');
  }

  String _stateKeyPart(String value, int index) {
    final parts = value.split('|');
    if (index < 0 || index >= parts.length) return '';
    return parts[index];
  }

  String _newOrderNotificationBody(_OrderViewModel order) {
    final customer = order.customerName.trim();
    if (customer.isNotEmpty) {
      return 'تمت إضافة طلب $customer إلى قائمة طلباتك. يمكنك مراجعة التفاصيل الآن.';
    }
    return 'تمت إضافة طلب جديد إلى قائمة طلباتك. يمكنك مراجعة التفاصيل الآن.';
  }

  _OrderNotificationCopy _statusNotificationCopy(_OrderViewModel order) {
    final id = order.shortId.trim().isEmpty ? 'الطلب' : '#${order.shortId}';
    switch (order.normalizedStatus.trim().toLowerCase()) {
      case 'reviewing':
        return _OrderNotificationCopy(
          title: 'الطلب قيد المراجعة',
          body: 'تم استلام $id وهو الآن ضمن مرحلة المراجعة.',
        );
      case 'needs_review':
        return _OrderNotificationCopy(
          title: 'الطلب بحاجة لمراجعة',
          body: '$id يحتاج مراجعة قبل إكمال الإجراءات.',
        );
      case 'preparing':
        return _OrderNotificationCopy(
          title: 'الطلب قيد التجهيز',
          body: 'بدأ تجهيز $id وسيتم تحديث الحالة عند الانتقال للمرحلة التالية.',
        );
      case 'ready_for_courier':
        return _OrderNotificationCopy(
          title: 'الطلب جاهز للتسليم',
          body: '$id جاهز للتسليم إلى شركة التوصيل.',
        );
      case 'delivering':
        return _OrderNotificationCopy(
          title: 'الطلب قيد التوصيل',
          body: '$id أصبح قيد التوصيل ويمكن متابعة حالته من هذه الصفحة.',
        );
      case 'delivered':
        return _OrderNotificationCopy(
          title: 'تم توصيل الطلب',
          body: 'تم توصيل $id بنجاح وتحديث الحالة في النظام.',
        );
      case 'returned':
        return _OrderNotificationCopy(
          title: 'تم إرجاع الطلب',
          body: 'تم إرجاع $id من شركة التوصيل. اطّلع على التفاصيل لمتابعة الحالة.',
        );
      case 'partial_returned':
        return _OrderNotificationCopy(
          title: 'تحديث على الطلب',
          body: '$id تم إرجاعه جزئياً. اطّلع على التفاصيل لمتابعة الحالة.',
        );
      case 'rejected':
        return _OrderNotificationCopy(
          title: 'الطلب مرفوض',
          body: 'تم رفض $id. التفاصيل متاحة داخل الطلب.',
        );
      default:
        return _OrderNotificationCopy(
          title: 'تحديث على طلبك',
          body: 'تم تحديث $id إلى حالة: ${order.statusLabel}.',
        );
    }
  }

  void _showOrderNotification({
    required String title,
    required String body,
  }) {
    unawaited(_showOrderNotificationAsync(title: title, body: body));
  }

  Future<void> _showOrderNotificationAsync({
    required String title,
    required String body,
  }) async {
    final allowed = await _ensureNotificationPermission();
    if (!allowed) return;

    try {
      await _kRizqOrderNotificationChannel.invokeMethod<void>(
        'showNotification',
        <String, dynamic>{
          'title': title,
          'body': body,
          'badge': 0,
          'logoText': 'رزق',
        },
      );
    } catch (_) {}
  }

  Future<void> _loadOrders({
    bool refresh = false,
    bool loadMore = false,
  }) async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) {
      if (!mounted) return;
      setState(() {
        _error = 'انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.';
        _isLoading = false;
        _isRefreshing = false;
        _isLoadingMoreOrders = false;
      });
      return;
    }

    if (_isLoadingMoreOrders && !loadMore) return;

    final requestedLimit = loadMore
        ? (_loadedOrdersLimit + _ordersLoadMoreStep)
        : (refresh ? _loadedOrdersLimit : _ordersInitialLimit);

    if (loadMore) {
      if (!_hasMoreOrders || _isLoading || _isRefreshing) return;
      if (mounted) setState(() => _isLoadingMoreOrders = true);
    } else if (refresh) {
      if (mounted) setState(() => _isRefreshing = true);
    } else {
      if (mounted) {
        setState(() {
          _isLoading = true;
          _error = null;
          _loadedOrdersLimit = _ordersInitialLimit;
          _hasMoreOrders = false;
        });
      }
    }

    String? lastError;
    _OrdersFetchResult fetchResult = const _OrdersFetchResult(
      rows: <Map<String, dynamic>>[],
      hasMore: false,
    );

    try {
      fetchResult = await _loadOrdersFastScope(limit: requestedLimit);
    } on PostgrestException catch (e) {
      lastError = e.message;
      try {
        final fallbackRows = await _loadOrdersFromFallback(limit: requestedLimit + 1);
        final sortedFallback = fallbackRows
          ..sort((a, b) => _safeDate(b['created_at']).compareTo(_safeDate(a['created_at'])));
        fetchResult = _OrdersFetchResult(
          rows: sortedFallback.take(requestedLimit).toList(growable: false),
          hasMore: sortedFallback.length > requestedLimit,
        );
      } catch (fallbackError) {
        lastError = fallbackError.toString();
      }
    } catch (e) {
      lastError = e.toString();
      try {
        final fallbackRows = await _loadOrdersFromFallback(limit: requestedLimit + 1);
        final sortedFallback = fallbackRows
          ..sort((a, b) => _safeDate(b['created_at']).compareTo(_safeDate(a['created_at'])));
        fetchResult = _OrdersFetchResult(
          rows: sortedFallback.take(requestedLimit).toList(growable: false),
          hasMore: sortedFallback.length > requestedLimit,
        );
      } catch (fallbackError) {
        lastError = fallbackError.toString();
      }
    }

    final deduped = <String, Map<String, dynamic>>{};
    for (final row in fetchResult.rows) {
      final id = _safeString(row['id']);
      final key = id.isNotEmpty
          ? id
          : '${_safeString(row['customer_name'])}_${_safeString(row['created_at'])}_${_safeString(row['total_amount'])}';

      if (deduped.containsKey(key)) {
        deduped[key] = _mergePreferExisting(deduped[key]!, row);
      } else {
        deduped[key] = Map<String, dynamic>.from(row);
      }
    }

    List<Map<String, dynamic>> preparedRows = deduped.values.toList(growable: false);
    try {
      preparedRows = await _prepareOrdersForDisplay(preparedRows);
    } catch (e) {
      lastError ??= e.toString();
    }

    final orders = preparedRows
        .map(_OrderViewModel.fromMap)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    _handleOrdersLoadedForNotifications(orders);

    if (!mounted) return;

    setState(() {
      _setOrders(orders);
      _loadedOrdersLimit = requestedLimit;
      _hasMoreOrders = fetchResult.hasMore;
      _lastLoadedAt = DateTime.now();
      _error = orders.isEmpty ? lastError : null;
      _isLoading = false;
      _isRefreshing = false;
      _isLoadingMoreOrders = false;
    });
  }

  Future<void> _loadMoreOrders() async {
    if (!_hasMoreOrders || _isLoading || _isRefreshing || _isLoadingMoreOrders) {
      return;
    }
    await _loadOrders(loadMore: true);
  }

  Future<_OrdersFetchResult> _loadOrdersFastScope({required int limit}) async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) {
      return const _OrdersFetchResult(rows: <Map<String, dynamic>>[], hasMore: false);
    }

    final userKeys = _buildCurrentUserKeys(currentUser);
    final ownedPages = await _loadOwnedPages(userKeys);
    final ownedPageIds = ownedPages
        .map((e) => _normalizeIdKey(e.id))
        .where((e) => e.isNotEmpty)
        .toSet();

    final ownerFilter = _ownerOrderOrFilter(ownedPageIds: ownedPageIds);
    if (ownerFilter.trim().isEmpty) {
      return const _OrdersFetchResult(rows: <Map<String, dynamic>>[], hasMore: false);
    }

    final requested = limit < 1 ? _ordersInitialLimit : limit;
    final response = await supabase
        .from('customer_orders')
        .select()
        .or(ownerFilter)
        .order('created_at', ascending: false)
        .limit(requested + 1);

    final rows = (response as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((row) => _orderBelongsToSecurityScope(row, ownedPageIds: ownedPageIds))
        .map(_normalizeFallbackOrderRow)
        .toList(growable: false);

    return _OrdersFetchResult(
      rows: rows.take(requested).toList(growable: false),
      hasMore: rows.length > requested,
    );
  }

  String get _securityOwnerUserId {
    final forcedId = (widget.effectiveAccountUserId ?? '').trim();
    if (forcedId.isNotEmpty) return forcedId;
    return (supabase.auth.currentUser?.id ?? '').trim();
  }

  String _postgrestSafeValue(Object? value) {
    final raw = _safeString(value).trim();
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(',', '')
        .replaceAll('(', '')
        .replaceAll(')', '')
        .replaceAll('"', '')
        .replaceAll("'", '');
  }

  Iterable<List<String>> _chunkStringList(
    Iterable<String> values, {
    int size = 40,
  }) sync* {
    final cleanValues = values
        .map((e) => _postgrestSafeValue(e))
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);

    for (var i = 0; i < cleanValues.length; i += size) {
      final end = (i + size) > cleanValues.length ? cleanValues.length : i + size;
      yield cleanValues.sublist(i, end);
    }
  }

  List<Map<String, dynamic>> _dedupeRowsById(
    Iterable<Map<String, dynamic>> rows,
  ) {
    final unique = <String, Map<String, dynamic>>{};
    var index = 0;

    for (final row in rows) {
      final id = _safeString(row['id']);
      final key = id.isNotEmpty ? id : 'row_${index++}';
      unique[key] = row;
    }

    return unique.values.toList(growable: false);
  }

  bool _orderBelongsToSecurityScope(
    Map<String, dynamic> row, {
    Set<String> ownedPageIds = const <String>{},
  }) {
    final ownerId = _normalizeIdKey(_securityOwnerUserId);
    if (ownerId.isEmpty) return false;

    final ownerCandidates = <Object?>[
      row['account_user_id'],
      row['accountUserId'],
      row['created_by_user_id'],
      row['createdByUserId'],
      row['owner_user_id'],
      row['ownerUserId'],
      row['user_id'],
      row['userId'],
    ];

    for (final candidate in ownerCandidates) {
      if (_normalizeIdKey(candidate) == ownerId) return true;
    }

    final sourcePageId = _normalizeIdKey(row['source_page_id']);
    return sourcePageId.isNotEmpty && ownedPageIds.contains(sourcePageId);
  }

  String _ownerOrderOrFilter({Set<String> ownedPageIds = const <String>{}}) {
    final ownerId = _postgrestSafeValue(_securityOwnerUserId);
    final filters = <String>[];

    if (ownerId.isNotEmpty) {
      filters.add('account_user_id.eq.$ownerId');
      filters.add('created_by_user_id.eq.$ownerId');
    }

    final pageIds = ownedPageIds
        .map(_postgrestSafeValue)
        .where((e) => e.isNotEmpty)
        .toSet();
    if (pageIds.isNotEmpty) {
      filters.add('source_page_id.in.(${pageIds.join(',')})');
    }

    return filters.join(',');
  }

  Future<String> _ownerOrderOrFilterForCurrentScope() async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) return '';

    final userKeys = _buildCurrentUserKeys(currentUser);
    final ownedPages = await _loadOwnedPages(userKeys);
    final ownedPageIds = ownedPages
        .map((e) => _normalizeIdKey(e.id))
        .where((e) => e.isNotEmpty)
        .toSet();

    return _ownerOrderOrFilter(ownedPageIds: ownedPageIds);
  }

  Future<void> _ensureOrderStillBelongsToCurrentUser(String orderId) async {
    final cleanOrderId = _safeString(orderId).trim();
    if (cleanOrderId.isEmpty) {
      throw Exception('تعذّر تحديد الطلب.');
    }

    final ownerFilter = await _ownerOrderOrFilterForCurrentScope();
    if (ownerFilter.isEmpty) {
      throw Exception('انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.');
    }

    final response = await supabase
        .from('customer_orders')
        .select('id')
        .eq('id', cleanOrderId)
        .or(ownerFilter)
        .limit(1);

    final rows = (response as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .toList(growable: false);

    if (rows.isEmpty) {
      throw Exception('هذا الطلب غير مرتبط بهذا الحساب.');
    }
  }

  Future<List<Map<String, dynamic>>> _loadRowsByColumn({
    required String table,
    required String column,
    required String value,
    String? orderColumn,
    int? limit,
  }) async {
    final safeValue = _postgrestSafeValue(value);
    if (safeValue.isEmpty) return const <Map<String, dynamic>>[];

    try {
      dynamic query = supabase.from(table).select().eq(column, safeValue);
      if (orderColumn != null) {
        query = query.order(orderColumn, ascending: false);
      }
      if (limit != null && limit > 0) {
        query = query.limit(limit);
      }
      final response = await query;

      return (response as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  Future<List<Map<String, dynamic>>> _loadRowsByIdChunks({
    required String table,
    required String column,
    required Iterable<String> values,
    String? orderColumn,
    int? limit,
  }) async {
    final rows = <Map<String, dynamic>>[];

    for (final chunk in _chunkStringList(values)) {
      if (chunk.isEmpty) continue;
      try {
        dynamic query = supabase.from(table).select().inFilter(column, chunk);
        if (orderColumn != null) {
          query = query.order(orderColumn, ascending: false);
        }
        if (limit != null && limit > 0) {
          query = query.limit(limit);
        }
        final response = await query;

        rows.addAll(
          (response as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
      } catch (_) {}
    }

    return _dedupeRowsById(rows);
  }

  Future<List<Map<String, dynamic>>> _loadOrdersFromRpc() async {
    if (_usesForcedOwnerContext) {
      return const <Map<String, dynamic>>[];
    }

    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) return const <Map<String, dynamic>>[];

    final userKeys = _buildCurrentUserKeys(currentUser);
    final ownedPages = await _loadOwnedPages(userKeys);
    final ownedPageIds = ownedPages
        .map((e) => _normalizeIdKey(e.id))
        .where((e) => e.isNotEmpty)
        .toSet();

    final response = await supabase.rpc('get_my_mobile_orders');

    final rows = (response as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((row) => _orderBelongsToSecurityScope(row, ownedPageIds: ownedPageIds))
        .map(_normalizeFallbackOrderRow)
        .toList(growable: false);

    return _dedupeRowsById(rows);
  }

  Future<List<Map<String, dynamic>>> _loadOrdersFromFallback({int? limit}) async {
    final currentUser = supabase.auth.currentUser;
    if (currentUser == null) return const <Map<String, dynamic>>[];

    final ownerId = _securityOwnerUserId;
    if (ownerId.trim().isEmpty) return const <Map<String, dynamic>>[];

    final userKeys = _buildCurrentUserKeys(currentUser);
    final ownedPages = await _loadOwnedPages(userKeys);
    final ownedPageIds = ownedPages
        .map((e) => _normalizeIdKey(e.id))
        .where((e) => e.isNotEmpty)
        .toSet();

    final fallbackLookups = <Future<List<Map<String, dynamic>>>>[
      _loadRowsByColumn(
        table: 'customer_orders',
        column: 'account_user_id',
        value: ownerId,
        orderColumn: 'created_at',
        limit: limit,
      ),
      _loadRowsByColumn(
        table: 'customer_orders',
        column: 'created_by_user_id',
        value: ownerId,
        orderColumn: 'created_at',
        limit: limit,
      ),
      if (ownedPageIds.isNotEmpty)
        _loadRowsByIdChunks(
          table: 'customer_orders',
          column: 'source_page_id',
          values: ownedPageIds,
          orderColumn: 'created_at',
          limit: limit,
        ),
    ];

    final lookupResults = await Future.wait<List<Map<String, dynamic>>>(
      fallbackLookups,
    );
    final rows = lookupResults.expand((e) => e).toList(growable: false);

    return _dedupeRowsById(rows)
        .where((row) => _orderBelongsToSecurityScope(row, ownedPageIds: ownedPageIds))
        .map(_normalizeFallbackOrderRow)
        .toList(growable: false)
      ..sort((a, b) => _safeDate(b['created_at']).compareTo(_safeDate(a['created_at'])));
  }

  Future<List<_OwnedPageInfo>> _loadOwnedPages(_UserLookupKeys userKeys) async {
    final ownerId = _securityOwnerUserId;
    if (ownerId.trim().isEmpty) return const <_OwnedPageInfo>[];

    final pageLookups = await Future.wait<List<Map<String, dynamic>>>(
      const <String>[
        'owner_profile_id',
        'owner_user_id',
        'account_user_id',
        'user_id',
        'profile_id',
        'created_by_user_id',
      ].map(
        (column) => _loadRowsByColumn(
          table: 'stors_pages',
          column: column,
          value: ownerId,
          orderColumn: 'created_at',
        ),
      ),
    );

    final rows = pageLookups.expand((e) => e).toList(growable: false);
    final pages = <_OwnedPageInfo>[];

    for (final row in _dedupeRowsById(rows)) {
      if (!_pageBelongsToCurrentUser(row, userKeys)) continue;

      final id = _firstNonEmptyValue([
        row['id'],
        row['page_id'],
        row['store_page_id'],
      ]);

      final title = _firstNonEmptyValue([
        row['page_name'],
        row['pageName'],
        row['title'],
        row['name'],
        row['store_name'],
        row['storeName'],
        row['username_or_link'],
        row['usernameOrLink'],
      ]);

      if (id.isEmpty || title.isEmpty) continue;

      final usernameKey = _normalizeUsernameKey(
        _firstNonEmptyValue([
          row['username_or_link'],
          row['usernameOrLink'],
          row['page_handle'],
          row['pageHandle'],
          row['username'],
          row['link'],
          row['url'],
        ]),
      );

      final phoneKey = _normalizePhoneKey(
        _firstNonEmptyValue([
          row['phone'],
          row['owner_phone'],
          row['ownerPhone'],
          row['account_phone'],
          row['mobile'],
          row['username_or_link'],
          row['usernameOrLink'],
        ]),
      );

      pages.add(
        _OwnedPageInfo(
          id: id,
          title: title,
          usernameKey: usernameKey,
          phoneKey: phoneKey,
        ),
      );
    }

    final unique = <String, _OwnedPageInfo>{};
    for (final page in pages) {
      final key = _normalizeIdKey(page.id);
      if (key.isNotEmpty) unique[key] = page;
    }

    return unique.values.toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _loadPagesForOrderRows(
    List<Map<String, dynamic>> rawRows,
  ) async {
    final pageIds = rawRows
        .map((e) => _normalizeIdKey(e['source_page_id']))
        .where((e) => e.isNotEmpty)
        .toSet();

    if (pageIds.isEmpty) return const <Map<String, dynamic>>[];

    return _loadRowsByIdChunks(
      table: 'stors_pages',
      column: 'id',
      values: pageIds,
    );
  }

  Future<List<Map<String, dynamic>>> _loadProfilesForOrderRows(
    List<Map<String, dynamic>> rawRows,
    List<Map<String, dynamic>> pageRows,
  ) async {
    final profileIds = <String>{};

    void addId(Object? value) {
      final id = _normalizeIdKey(value);
      if (id.isNotEmpty) profileIds.add(id);
    }

    for (final row in rawRows) {
      addId(row['account_user_id']);
      addId(row['accountUserId']);
      addId(row['created_by_user_id']);
      addId(row['createdByUserId']);
      addId(row['owner_profile_id']);
      addId(row['ownerProfileId']);
      addId(row['profile_id']);
      addId(row['profileId']);
      addId(row['user_id']);
      addId(row['userId']);
    }

    for (final row in pageRows) {
      addId(row['owner_profile_id']);
      addId(row['ownerProfileId']);
      addId(row['profile_id']);
      addId(row['profileId']);
      addId(row['account_user_id']);
      addId(row['accountUserId']);
      addId(row['user_id']);
      addId(row['userId']);
    }

    if (profileIds.isEmpty) return const <Map<String, dynamic>>[];

    final profileLookups = await Future.wait<List<Map<String, dynamic>>>(
      const <String>[
        'id',
        'user_id',
        'auth_user_id',
        'auth_uid',
        'account_user_id',
        'profile_id',
      ].map(
        (column) => _loadRowsByIdChunks(
          table: 'profiles',
          column: column,
          values: profileIds,
        ),
      ),
    );

    final rows = profileLookups.expand((e) => e).toList(growable: false);
    return _dedupeRowsById(rows);
  }

  Future<Map<String, int>> _loadItemsCountByOrderIds(
    List<String> orderIds,
  ) async {
    final result = <String, int>{};
    if (orderIds.isEmpty) return result;

    try {
      final itemsResponse = await supabase
          .from('customer_order_items')
          .select('order_id, quantity')
          .inFilter('order_id', orderIds);

      final itemRows = (itemsResponse as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);

      for (final item in itemRows) {
        final orderId = _safeString(item['order_id']);
        if (orderId.isEmpty) continue;
        result[orderId] = (result[orderId] ?? 0) + _safeInt(item['quantity']);
      }
    } catch (_) {}

    return result;
  }

  Future<List<Map<String, dynamic>>> _prepareOrdersForDisplay(
    List<Map<String, dynamic>> rawRows,
  ) async {
    if (rawRows.isEmpty) return const <Map<String, dynamic>>[];

    final orderIds = rawRows
        .map((e) => _safeString(e['id']))
        .where((e) => e.isNotEmpty)
        .toList(growable: false);

    final itemsCountFuture = _loadItemsCountByOrderIds(orderIds);
    final pageRows = await _loadPagesForOrderRows(rawRows);
    final profileRowsFuture = _loadProfilesForOrderRows(rawRows, pageRows);
    final itemsCountByOrderId = await itemsCountFuture;
    final profileRows = await profileRowsFuture;

    final storePageById = <String, Map<String, dynamic>>{};
    final storePageByAnyOwnerId = <String, Map<String, dynamic>>{};
    final storePageByName = <String, Map<String, dynamic>>{};
    final storePageByUsername = <String, Map<String, dynamic>>{};
    final storePageByPhone = <String, Map<String, dynamic>>{};

    for (final map in pageRows) {
      final pageIdKey = _normalizeIdKey(map['id']);
      final pageOwnerIdKeys = <String>{
        _normalizeIdKey(map['user_id']),
        _normalizeIdKey(map['userId']),
        _normalizeIdKey(map['owner_profile_id']),
        _normalizeIdKey(map['ownerProfileId']),
        _normalizeIdKey(map['profile_id']),
        _normalizeIdKey(map['profileId']),
        _normalizeIdKey(map['account_user_id']),
        _normalizeIdKey(map['accountUserId']),
      }..remove('');

      final pageNameKey = _normalizeTextKey(
        _firstNonEmptyValue([
          map['page_name'],
          map['pageName'],
          map['title'],
          map['name'],
          map['store_name'],
          map['storeName'],
        ]),
      );

      final usernameKey = _normalizeUsernameKey(
        _firstNonEmptyValue([
          map['username_or_link'],
          map['usernameOrLink'],
          map['page_handle'],
          map['pageHandle'],
          map['username'],
          map['link'],
          map['url'],
        ]),
      );

      final phoneKey = _normalizePhoneKey(
        _firstNonEmptyValue([
          map['phone'],
          map['owner_phone'],
          map['ownerPhone'],
          map['account_phone'],
          map['mobile'],
          map['username_or_link'],
          map['usernameOrLink'],
        ]),
      );

      if (pageIdKey.isNotEmpty) {
        storePageById[pageIdKey] = map;
      }
      for (final ownerIdKey in pageOwnerIdKeys) {
        if (ownerIdKey.isNotEmpty) {
          storePageByAnyOwnerId[ownerIdKey] = map;
        }
      }
      if (pageNameKey.isNotEmpty) {
        storePageByName[pageNameKey] = map;
      }
      if (usernameKey.isNotEmpty) {
        storePageByUsername[usernameKey] = map;
      }
      if (phoneKey.isNotEmpty) {
        storePageByPhone[phoneKey] = map;
      }
    }

    final ownerNameByProfileId = <String, String>{};
    final ownerNameByAnyId = <String, String>{};
    final ownerNameByUsername = <String, String>{};
    final ownerNameByPhone = <String, String>{};

    final ownerPhoneByProfileId = <String, String>{};
    final ownerPhoneByAnyId = <String, String>{};
    final ownerPhoneByUsername = <String, String>{};
    final ownerPhoneByPhone = <String, String>{};

    for (final map in profileRows) {
      final displayName = _profileDisplayName(map);
      if (displayName.isEmpty) continue;

      final profileIdKeys = <String>{
        _normalizeIdKey(map['id']),
        _normalizeIdKey(map['user_id']),
        _normalizeIdKey(map['userId']),
        _normalizeIdKey(map['auth_user_id']),
        _normalizeIdKey(map['authUserId']),
        _normalizeIdKey(map['auth_uid']),
        _normalizeIdKey(map['authUid']),
        _normalizeIdKey(map['profile_id']),
        _normalizeIdKey(map['profileId']),
        _normalizeIdKey(map['account_user_id']),
        _normalizeIdKey(map['accountUserId']),
      }..remove('');

      final usernameKey = _normalizeUsernameKey(
        _firstNonEmptyValue([
          map['username'],
          map['user_name'],
          map['userName'],
        ]),
      );

      final phoneKey = _normalizePhoneKey(
        _firstNonEmptyValue([
          map['phone'],
          map['mobile'],
          map['owner_phone'],
          map['account_phone'],
        ]),
      );

      final profilePhone = _firstNonEmptyValue([
        map['phone'],
        map['mobile'],
        map['owner_phone'],
        map['account_phone'],
      ]);

      for (final profileIdKey in profileIdKeys) {
        ownerNameByAnyId[profileIdKey] = displayName;
        if (profilePhone.isNotEmpty) {
          ownerPhoneByAnyId[profileIdKey] = profilePhone;
        }
      }

      final primaryProfileIdKey = _normalizeIdKey(map['id']);
      if (primaryProfileIdKey.isNotEmpty) {
        ownerNameByProfileId[primaryProfileIdKey] = displayName;
        if (profilePhone.isNotEmpty) {
          ownerPhoneByProfileId[primaryProfileIdKey] = profilePhone;
        }
      }

      if (usernameKey.isNotEmpty) {
        ownerNameByUsername[usernameKey] = displayName;
        if (profilePhone.isNotEmpty) {
          ownerPhoneByUsername[usernameKey] = profilePhone;
        }
      }

      if (phoneKey.isNotEmpty) {
        ownerNameByPhone[phoneKey] = displayName;
        ownerPhoneByPhone[phoneKey] =
            profilePhone.isEmpty ? _safeString(map['phone']) : profilePhone;
      }
    }

    final resolvedPageOwnerNameByPageId = <String, String>{};
    final resolvedPageOwnerPhoneByPageId = <String, String>{};

    for (final map in pageRows) {
      final pageIdKey = _normalizeIdKey(map['id']);
      final pageCandidateIdKeys = <String>{
        _normalizeIdKey(map['owner_profile_id']),
        _normalizeIdKey(map['ownerProfileId']),
        _normalizeIdKey(map['profile_id']),
        _normalizeIdKey(map['profileId']),
        _normalizeIdKey(map['user_id']),
        _normalizeIdKey(map['userId']),
        _normalizeIdKey(map['account_user_id']),
        _normalizeIdKey(map['accountUserId']),
      }..remove('');

      final resolvedPageOwnerName = _firstNonEmptyValue([
        _firstResolvedValueByKeys(
          pageCandidateIdKeys,
          <Map<String, String>>[
            ownerNameByAnyId,
            ownerNameByProfileId,
          ],
        ),
        map['owner_full_name'],
        map['owner_name'],
        map['full_name'],
        map['account_full_name'],
        map['account_name'],
      ]);

      final resolvedPageOwnerPhone = _firstNonEmptyValue([
        _firstResolvedValueByKeys(
          pageCandidateIdKeys,
          <Map<String, String>>[
            ownerPhoneByAnyId,
            ownerPhoneByProfileId,
          ],
        ),
        map['phone'],
        map['owner_phone'],
        map['ownerPhone'],
        map['account_phone'],
        map['mobile'],
      ]);

      if (pageIdKey.isNotEmpty && resolvedPageOwnerName.isNotEmpty) {
        resolvedPageOwnerNameByPageId[pageIdKey] = resolvedPageOwnerName;
      }
      if (pageIdKey.isNotEmpty && resolvedPageOwnerPhone.isNotEmpty) {
        resolvedPageOwnerPhoneByPageId[pageIdKey] = resolvedPageOwnerPhone;
      }
    }

    final preparedOrders = rawRows.map((e) {
      final patched = Map<String, dynamic>.from(e);

      final sourcePageIdKey = _normalizeIdKey(patched['source_page_id']);
      final sourcePageNameRaw = _firstNonEmptyValue([
        patched['source_page_name'],
        patched['source_page_title'],
        patched['source_page_handle'],
        patched['store_name'],
        patched['page_name'],
      ]).trim();

      final sourcePageHandleRaw = _firstNonEmptyValue([
        patched['source_page_handle'],
        patched['source_page_name'],
        patched['page_handle'],
        patched['username_or_link'],
      ]).trim();

      final sourcePageNameKey = _normalizeTextKey(sourcePageNameRaw);
      final sourcePageUsernameKey = _normalizeUsernameKey(sourcePageNameRaw);
      final sourcePagePhoneKey = _normalizePhoneKey(sourcePageNameRaw);
      final sourcePageHandleUsernameKey =
          _normalizeUsernameKey(sourcePageHandleRaw);
      final sourcePageHandlePhoneKey = _normalizePhoneKey(sourcePageHandleRaw);

      final orderAccountUserIdKey = _normalizeIdKey(
        _firstNonEmptyValue([
          patched['account_user_id'],
          patched['accountUserId'],
          patched['user_id'],
          patched['userId'],
          patched['owner_profile_id'],
          patched['ownerProfileId'],
          patched['profile_id'],
          patched['profileId'],
          patched['created_by_user_id'],
          patched['createdByUserId'],
        ]),
      );

      final existingOwnerName = _firstNonEmptyValue([
        patched['owner_full_name'],
        patched['owner_name'],
        patched['account_full_name'],
        patched['account_name'],
        patched['full_name'],
      ]).trim();

      final pageMap = storePageById[sourcePageIdKey] ??
          storePageByName[sourcePageNameKey] ??
          storePageByUsername[sourcePageUsernameKey] ??
          storePageByUsername[sourcePageHandleUsernameKey] ??
          storePageByPhone[sourcePagePhoneKey] ??
          storePageByPhone[sourcePageHandlePhoneKey] ??
          storePageByAnyOwnerId[orderAccountUserIdKey] ??
          storePageByAnyOwnerId[_normalizeIdKey(patched['owner_profile_id'])] ??
          storePageByAnyOwnerId[_normalizeIdKey(patched['ownerProfileId'])] ??
          storePageByAnyOwnerId[_normalizeIdKey(patched['user_id'])] ??
          storePageByAnyOwnerId[_normalizeIdKey(patched['userId'])] ??
          storePageByAnyOwnerId[_normalizeIdKey(patched['created_by_user_id'])];

      final pageName = _firstNonEmptyValue([
        pageMap == null
            ? ''
            : _firstNonEmptyValue([
                pageMap['page_name'],
                pageMap['pageName'],
                pageMap['title'],
                pageMap['name'],
                pageMap['store_name'],
                pageMap['storeName'],
              ]),
        patched['source_page_title'],
        patched['source_page_name'],
        patched['store_name'],
        pageMap == null
            ? ''
            : _firstNonEmptyValue([
                pageMap['username_or_link'],
                pageMap['usernameOrLink'],
                pageMap['page_handle'],
                pageMap['pageHandle'],
              ]),
        patched['source_page_handle'],
        sourcePageNameRaw,
      ]);

      patched['source_page_name'] = pageName;

      final matchedPageIdKey = _normalizeIdKey(
        pageMap == null ? null : pageMap['id'],
      );

      final ownerProfileIdKey = _normalizeIdKey(
        pageMap == null
            ? null
            : _firstNonEmptyValue([
                pageMap['owner_profile_id'],
                pageMap['ownerProfileId'],
                pageMap['profile_id'],
                pageMap['profileId'],
              ]),
      );

      final pageUserIdKey = _normalizeIdKey(
        pageMap == null
            ? null
            : _firstNonEmptyValue([
                pageMap['user_id'],
                pageMap['userId'],
                pageMap['account_user_id'],
                pageMap['accountUserId'],
              ]),
      );

      final pageUsernameOrLinkRaw = pageMap == null
          ? ''
          : _firstNonEmptyValue([
              pageMap['username_or_link'],
              pageMap['usernameOrLink'],
              pageMap['page_handle'],
              pageMap['pageHandle'],
              pageMap['username'],
            ]);

      final pageUsernameKey = _normalizeUsernameKey(pageUsernameOrLinkRaw);

      final pagePhoneRaw = pageMap == null
          ? ''
          : _firstNonEmptyValue([
              pageMap['phone'],
              pageMap['owner_phone'],
              pageMap['ownerPhone'],
              pageMap['account_phone'],
              pageMap['mobile'],
              pageMap['username_or_link'],
              pageMap['usernameOrLink'],
            ]);

      final pagePhoneKey = _normalizePhoneKey(pagePhoneRaw);

      final resolvedOwnerLookupKeys = <String>{
        orderAccountUserIdKey,
        _normalizeIdKey(patched['account_user_id']),
        _normalizeIdKey(patched['accountUserId']),
        _normalizeIdKey(patched['user_id']),
        _normalizeIdKey(patched['userId']),
        _normalizeIdKey(patched['owner_profile_id']),
        _normalizeIdKey(patched['ownerProfileId']),
        _normalizeIdKey(patched['profile_id']),
        _normalizeIdKey(patched['profileId']),
        _normalizeIdKey(patched['created_by_user_id']),
        ownerProfileIdKey,
        pageUserIdKey,
        _normalizeIdKey(pageMap == null ? null : pageMap['id']),
        _normalizeIdKey(pageMap == null ? null : pageMap['owner_profile_id']),
        _normalizeIdKey(pageMap == null ? null : pageMap['ownerProfileId']),
        _normalizeIdKey(pageMap == null ? null : pageMap['profile_id']),
        _normalizeIdKey(pageMap == null ? null : pageMap['profileId']),
        _normalizeIdKey(pageMap == null ? null : pageMap['user_id']),
        _normalizeIdKey(pageMap == null ? null : pageMap['userId']),
        _normalizeIdKey(pageMap == null ? null : pageMap['account_user_id']),
        _normalizeIdKey(pageMap == null ? null : pageMap['accountUserId']),
      }..remove('');

      final resolvedOwnerNameFromIds = _firstResolvedValueByKeys(
        resolvedOwnerLookupKeys,
        <Map<String, String>>[
          ownerNameByAnyId,
          ownerNameByProfileId,
        ],
      );

      final resolvedOwnerPhoneFromIds = _firstResolvedValueByKeys(
        resolvedOwnerLookupKeys,
        <Map<String, String>>[
          ownerPhoneByAnyId,
          ownerPhoneByProfileId,
        ],
      );

      var ownerDisplayName = _firstNonEmptyValue([
        existingOwnerName,
        resolvedPageOwnerNameByPageId[sourcePageIdKey],
        resolvedPageOwnerNameByPageId[matchedPageIdKey],
        pageMap == null
            ? ''
            : _firstNonEmptyValue([
                pageMap['owner_full_name'],
                pageMap['owner_name'],
                pageMap['full_name'],
                pageMap['account_full_name'],
                pageMap['account_name'],
              ]),
        resolvedOwnerNameFromIds,
        ownerNameByAnyId[orderAccountUserIdKey],
        ownerNameByAnyId[ownerProfileIdKey],
        ownerNameByAnyId[pageUserIdKey],
        ownerNameByProfileId[orderAccountUserIdKey],
        ownerNameByProfileId[ownerProfileIdKey],
        ownerNameByProfileId[pageUserIdKey],
        ownerNameByUsername[pageUsernameKey],
        ownerNameByUsername[sourcePageUsernameKey],
        ownerNameByUsername[sourcePageHandleUsernameKey],
        ownerNameByPhone[pagePhoneKey],
        ownerNameByPhone[sourcePagePhoneKey],
        patched['account_full_name'],
        patched['full_name'],
      ]);

      if (ownerDisplayName.trim().isEmpty && pageMap != null) {
        final pageAnyAccountKey = _normalizeIdKey(
          _firstNonEmptyValue([
            pageMap['account_user_id'],
            pageMap['accountUserId'],
            pageMap['user_id'],
            pageMap['userId'],
            pageMap['profile_id'],
            pageMap['profileId'],
            pageMap['owner_profile_id'],
            pageMap['ownerProfileId'],
          ]),
        );

        ownerDisplayName = _firstNonEmptyValue([
          ownerNameByAnyId[pageAnyAccountKey],
          ownerNameByProfileId[pageAnyAccountKey],
        ]);
      }

      if (ownerDisplayName.trim().isEmpty) {
        final usernameFallback = _preferUsernameOverPage(
          usernameOrLink: pageUsernameOrLinkRaw,
          pageName: pageName,
          sourcePageRaw: sourcePageNameRaw,
        );
        if (usernameFallback.isNotEmpty) {
          ownerDisplayName = usernameFallback;
        }
      }

      var ownerPhoneDisplay = _firstNonEmptyValue([
        patched['owner_phone'],
        patched['account_phone'],
        patched['phone_store'],
        resolvedPageOwnerPhoneByPageId[sourcePageIdKey],
        resolvedPageOwnerPhoneByPageId[matchedPageIdKey],
        pageMap == null
            ? ''
            : _firstNonEmptyValue([
                pageMap['phone'],
                pageMap['owner_phone'],
                pageMap['ownerPhone'],
                pageMap['account_phone'],
                pageMap['mobile'],
              ]),
        resolvedOwnerPhoneFromIds,
        ownerPhoneByAnyId[orderAccountUserIdKey],
        ownerPhoneByAnyId[ownerProfileIdKey],
        ownerPhoneByAnyId[pageUserIdKey],
        ownerPhoneByProfileId[orderAccountUserIdKey],
        ownerPhoneByProfileId[ownerProfileIdKey],
        ownerPhoneByProfileId[pageUserIdKey],
        ownerPhoneByUsername[pageUsernameKey],
        ownerPhoneByUsername[sourcePageUsernameKey],
        ownerPhoneByUsername[sourcePageHandleUsernameKey],
        ownerPhoneByPhone[pagePhoneKey],
        ownerPhoneByPhone[sourcePagePhoneKey],
        ownerPhoneByPhone[sourcePageHandlePhoneKey],
        pagePhoneRaw,
        patched['account_phone'],
        patched['owner_phone'],
      ]);

      if (ownerPhoneDisplay.trim().isEmpty && pageMap != null) {
        final pageAnyAccountKey = _normalizeIdKey(
          _firstNonEmptyValue([
            pageMap['account_user_id'],
            pageMap['accountUserId'],
            pageMap['user_id'],
            pageMap['userId'],
            pageMap['profile_id'],
            pageMap['profileId'],
            pageMap['owner_profile_id'],
            pageMap['ownerProfileId'],
          ]),
        );

        ownerPhoneDisplay = _firstNonEmptyValue([
          ownerPhoneByAnyId[pageAnyAccountKey],
          ownerPhoneByProfileId[pageAnyAccountKey],
        ]);
      }

      if (ownerPhoneDisplay.trim().isEmpty) {
        ownerPhoneDisplay = _firstNonEmptyValue([
          ownerPhoneByAnyId[orderAccountUserIdKey],
          ownerPhoneByAnyId[_normalizeIdKey(patched['owner_profile_id'])],
          ownerPhoneByAnyId[_normalizeIdKey(patched['user_id'])],
          ownerPhoneByProfileId[orderAccountUserIdKey],
          ownerPhoneByProfileId[_normalizeIdKey(patched['owner_profile_id'])],
          ownerPhoneByProfileId[_normalizeIdKey(patched['user_id'])],
          patched['account_phone'],
          patched['owner_phone'],
        ]);
      }

      patched['owner_full_name'] = ownerDisplayName;
      patched['account_full_name'] = ownerDisplayName;
      patched['owner_phone'] = ownerPhoneDisplay;
      patched['account_phone'] = ownerPhoneDisplay;

      patched['notes'] = _resolveOrderNotes(
        patched,
        pageName: pageName,
        sourcePageRaw: sourcePageNameRaw,
        pageUsernameOrLinkRaw: pageUsernameOrLinkRaw,
      );

      if (_safeString(patched['source_page_id']).trim().isEmpty &&
          matchedPageIdKey.isNotEmpty) {
        patched['source_page_id'] = matchedPageIdKey;
      }

      if (_safeInt(patched['items_count']) <= 0 &&
          (itemsCountByOrderId[_safeString(patched['id'])] ?? 0) > 0) {
        patched['items_count'] = itemsCountByOrderId[_safeString(patched['id'])];
      }

      final rawStatus = _firstNonEmptyValue([
        patched['status'],
        patched['raw_status'],
      ]);

      final normalizedStatus = _normalizeStatus(rawStatus);
      patched['raw_status'] = rawStatus;
      patched['normalized_status'] = normalizedStatus;
      patched['status_label'] = _statusLabel(normalizedStatus, rawStatus);
      patched['inventory_status_label'] = _inventoryStatusLabel(
        _safeString(patched['inventory_status']),
      );
      patched['courier_company_name'] =
          _safeString(patched['courier_company_name']);
      patched['courier_tracking_number'] = _firstNonEmptyValue([
        patched['courier_tracking_number'],
        patched['courier_tracking_no'],
        patched['courierTrackingNumber'],
        patched['tracking_number'],
        patched['trackingNumber'],
      ]);
      patched['processing_number'] = _firstNonEmptyValue([
        patched['processing_number'],
        patched['processingNumber'],
      ]);

      patched['_user_order_group_key'] = _buildUserOrderGroupKey(
        sourcePageIdKey: sourcePageIdKey,
        matchedPageIdKey: matchedPageIdKey,
        ownerProfileIdKey: ownerProfileIdKey,
        pageUserIdKey: pageUserIdKey,
        pageUsernameKey: pageUsernameKey,
        sourcePageUsernameKey: sourcePageUsernameKey,
        pagePhoneKey: pagePhoneKey,
        sourcePagePhoneKey: sourcePagePhoneKey,
        pageName: pageName,
        ownerDisplayName: ownerDisplayName,
      );

      return patched;
    }).toList(growable: false);

    final userOrderNumberByOrderId =
        _buildUserOrderNumberByOrderId(preparedOrders);
    final appOrderNumberByOrderId =
        _buildAppOrderNumberByOrderId(preparedOrders);

    return preparedOrders.map((patched) {
      final copy = Map<String, dynamic>.from(patched);
      final orderId = _safeString(copy['id']);
      final currentUserOrderNumber = _safeInt(copy['user_order_number']);
      final currentAppOrderNumber = _safeInt(copy['app_order_number']);
      copy['user_order_number'] = currentUserOrderNumber > 0
          ? currentUserOrderNumber
          : (userOrderNumberByOrderId[orderId] ?? 1);
      copy['app_order_number'] = currentAppOrderNumber > 0
          ? currentAppOrderNumber
          : (appOrderNumberByOrderId[orderId] ?? 1);
      return copy;
    }).toList(growable: false);
  }

  _UserLookupKeys _buildCurrentUserKeys(User currentUser) {
    final metadata = currentUser.userMetadata ?? <String, dynamic>{};

    final rawValues = <Object?>[];

    if (_usesForcedOwnerContext) {
      rawValues.addAll(<Object?>[
        widget.effectiveAccountUserId,
        widget.effectiveAccountPhone,
        widget.effectiveAccountFullName,
        widget.effectiveAccountEmail,
      ]);
    } else {
      rawValues.addAll(<Object?>[
        currentUser.id,
        currentUser.email,
        currentUser.phone,
        metadata['id'],
        metadata['user_id'],
        metadata['userId'],
        metadata['profile_id'],
        metadata['profileId'],
        metadata['owner_id'],
        metadata['owner_profile_id'],
        metadata['created_by'],
        metadata['created_by_user_id'],
        metadata['account_id'],
        metadata['account_user_id'],
        metadata['username'],
        metadata['user_name'],
        metadata['full_name'],
        metadata['fullName'],
        metadata['name'],
        metadata['phone'],
        metadata['phone_number'],
        metadata['email'],
      ]);
    }

    final ids = rawValues
        .map(_normalizeIdKey)
        .where((e) => e.isNotEmpty)
        .toSet();

    final usernames = rawValues
        .map(_normalizeUsernameKey)
        .where((e) => e.isNotEmpty)
        .toSet();

    final phones = rawValues
        .map(_normalizePhoneKey)
        .where((e) => e.isNotEmpty)
        .toSet();

    final texts = rawValues
        .map(_normalizeTextKey)
        .where((e) => e.isNotEmpty)
        .toSet();

    return _UserLookupKeys(
      ids: ids,
      usernames: usernames,
      phones: phones,
      texts: texts,
    );
  }

  bool _pageBelongsToCurrentUser(
    Map<String, dynamic> row,
    _UserLookupKeys userKeys,
  ) {
    final ownerId = _normalizeIdKey(_securityOwnerUserId);
    if (ownerId.isEmpty) return false;

    final candidates = <Object?>[
      row['user_id'],
      row['userId'],
      row['owner_id'],
      row['owner_user_id'],
      row['ownerUserId'],
      row['owner_profile_id'],
      row['ownerProfileId'],
      row['profile_id'],
      row['profileId'],
      row['created_by'],
      row['created_by_user_id'],
      row['createdByUserId'],
      row['account_id'],
      row['account_user_id'],
      row['accountUserId'],
      row['admin_id'],
    ];

    for (final candidate in candidates) {
      final candidateId = _normalizeIdKey(candidate);
      if (candidateId.isNotEmpty && candidateId == ownerId) return true;
      if (candidateId.isNotEmpty && userKeys.ids.contains(candidateId)) return true;
    }

    return false;
  }

  bool _orderBelongsToCurrentUser(
    Map<String, dynamic> row, {
    required _UserLookupKeys userKeys,
    required Set<String> ownedPageIds,
    required Set<String> ownedPageTitles,
    required Set<String> ownedPageUsernames,
    required Set<String> ownedPagePhones,
  }) {
    final ownerId = _normalizeIdKey(_securityOwnerUserId);
    if (ownerId.isEmpty) return false;

    final directCandidates = <Object?>[
      row['created_by_user_id'],
      row['createdByUserId'],
      row['created_by'],
      row['user_id'],
      row['userId'],
      row['owner_user_id'],
      row['ownerUserId'],
      row['account_id'],
      row['account_user_id'],
      row['accountUserId'],
    ];

    for (final candidate in directCandidates) {
      final candidateId = _normalizeIdKey(candidate);
      if (candidateId.isNotEmpty && candidateId == ownerId) return true;
      if (candidateId.isNotEmpty && userKeys.ids.contains(candidateId)) return true;
    }

    final sourcePageId = _normalizeIdKey(row['source_page_id']);
    return sourcePageId.isNotEmpty && ownedPageIds.contains(sourcePageId);
  }

  Map<String, dynamic> _normalizeFallbackOrderRow(Map<String, dynamic> row) {
    final rawStatus = _safeString(row['status']);
    final normalizedStatus = _normalizeStatus(rawStatus);

    return <String, dynamic>{
      ...row,
      'raw_status': rawStatus,
      'normalized_status': normalizedStatus,
      'status_label': _statusLabel(normalizedStatus, rawStatus),
      'inventory_status_label':
          _inventoryStatusLabel(_safeString(row['inventory_status'])),
    };
  }

  String _normalizeStatus(String value) {
    final v = value.trim().toLowerCase();

    if (v.isEmpty) return 'reviewing';

    if (const {
      'reviewing',
      'under_review',
      'pending',
      'new',
      'created',
      'awaiting_admin',
      'awaiting_decision',
      'pending_decision',
      'قيد المراجعة',
      'بانتظار المراجعة',
      'بانتظار قرار',
      'جديد',
    }.contains(v)) {
      return 'reviewing';
    }

    if (const {
      'needs_review',
      'need_review',
      'requires_review',
      'requires_attention',
      'flagged',
      'under_revision',
      'revision',
      'returned_for_review',
      'تحتاج مراجعة',
      'بحاجة مراجعة',
      'مراجعة',
      'مدقق',
    }.contains(v)) {
      return 'needs_review';
    }

    if (const {
      'preparing',
      'processing',
      'packing',
      'preparation',
      'قيد التجهيز',
      'تجهيز',
    }.contains(v)) {
      return 'preparing';
    }

    if (const {
      'ready_for_courier',
      'ready for courier',
      'ready_to_ship',
      'ready_to_delivery',
      'جاهزة للتسليم',
      'جاهز للتسليم',
    }.contains(v)) {
      return 'ready_for_courier';
    }

    if (const {
      'delivering',
      'shipping',
      'in_delivery',
      'in_transit',
      'out_for_delivery',
      'قيد التوصيل',
      'قيد الشحن',
    }.contains(v)) {
      return 'delivering';
    }

    if (const {
      'delivered',
      'completed',
      'done',
      'received',
      'arrived',
      'واصل',
      'تم التوصيل',
      'مكتمل',
    }.contains(v)) {
      return 'delivered';
    }

    if (const {
      'returned',
      'return',
      'returned_back',
      'راجع',
      'مرتجع',
      'تم الارجاع',
      'تم الإرجاع',
    }.contains(v)) {
      return 'returned';
    }

    if (const {
      'partial_returned',
      'partially_returned',
      'partial_return',
      'partial-returned',
      'راجع جزئي',
      'مرتجع جزئي',
      'تم الإرجاع جزئياً',
      'تم الارجاع جزئيا',
      'تم الارجاع جزئي',
      'تم الإرجاع جزئي',
    }.contains(v)) {
      return 'partial_returned';
    }

    if (const {
      'partial_delivered',
      'partially_delivered',
      'partial',
      'partial_received',
      'delivered_partial',
      'واصل جزئي',
      'تم توصيل جزئي',
      'جزئي',
    }.contains(v)) {
      return 'partial_returned';
    }

    if (const {
      'rejected',
      'cancelled',
      'canceled',
      'رفض',
      'مرفوض',
      'تم الرفض',
      'ملغي',
    }.contains(v)) {
      return 'rejected';
    }

    return v;
  }

  String _statusLabel(String normalizedStatus, String rawStatus) {
    switch (normalizedStatus) {
      case 'reviewing':
        return 'قيد المراجعة';
      case 'needs_review':
        return 'بحاجة لمراجعة';
      case 'preparing':
        return 'قيد التجهيز';
      case 'ready_for_courier':
        return 'جاهز للتسليم';
      case 'delivering':
        return 'قيد التوصيل';
      case 'delivered':
        return 'تم التوصيل';
      case 'returned':
        return 'مرتجع';
      case 'partial_returned':
        return 'مرتجع جزئي';
      case 'rejected':
        return 'مرفوض';
      default:
        return rawStatus.trim().isEmpty ? 'غير متوفر' : rawStatus;
    }
  }

  String _inventoryStatusLabel(String value) {
    switch (value.trim().toLowerCase()) {
      case 'reserved':
        return 'محجوز';
      case 'released':
        return 'محرّر';
      case 'finalized':
        return 'مكتمل';
      case 'none':
      case '':
        return 'غير مفعّل';
      default:
        return value.trim().isEmpty ? 'غير مفعّل' : value.trim();
    }
  }

  String _statusKeyForFilter(_OrdersFilter filter) {
    switch (filter) {
      case _OrdersFilter.all:
        return '';
      case _OrdersFilter.reviewing:
        return 'reviewing';
      case _OrdersFilter.needsReview:
        return 'needs_review';
      case _OrdersFilter.preparing:
        return 'preparing';
      case _OrdersFilter.readyForCourier:
        return 'ready_for_courier';
      case _OrdersFilter.delivering:
        return 'delivering';
      case _OrdersFilter.delivered:
        return 'delivered';
      case _OrdersFilter.returned:
        return 'returned';
      case _OrdersFilter.partialReturned:
        return 'partial_returned';
      case _OrdersFilter.rejected:
        return 'rejected';
    }
  }

  List<_OrderViewModel> get _statusFilteredOrders {
    if (_statusFilteredVersion == _ordersDataVersion &&
        _statusFilteredFilter == _selectedFilter &&
        _statusFilteredOrdersMemo != null) {
      return _statusFilteredOrdersMemo!;
    }

    final statusKey = _statusKeyForFilter(_selectedFilter);
    final result = statusKey.isEmpty
        ? _orders
        : _orders
            .where((order) => order.normalizedStatus == statusKey)
            .toList(growable: false);

    _statusFilteredVersion = _ordersDataVersion;
    _statusFilteredFilter = _selectedFilter;
    _statusFilteredOrdersMemo = result;
    return result;
  }

  List<_OrderViewModel> get _filteredOrders {
    final query = _normalizeLooseTextValue(_searchQuery);
    if (_filteredOrdersVersion == _ordersDataVersion &&
        _filteredOrdersFilter == _selectedFilter &&
        _filteredOrdersQuery == query &&
        _filteredOrdersMemo != null) {
      return _filteredOrdersMemo!;
    }

    final statusFiltered = _statusFilteredOrders;
    final result = query.isEmpty
        ? statusFiltered
        : statusFiltered
            .where((order) => _orderMatchesSearch(order, query))
            .toList(growable: false);

    _filteredOrdersVersion = _ordersDataVersion;
    _filteredOrdersFilter = _selectedFilter;
    _filteredOrdersQuery = query;
    _filteredOrdersMemo = result;
    _visibleTotalVersion = null;
    _visibleTotalMemoValue = null;
    return result;
  }

  String _orderSearchMemoKey(_OrderViewModel order) {
    return <String>[
      order.id,
      order.normalizedStatus,
      order.courierTrackingNumber,
      order.totalAmount.toStringAsFixed(0),
      order.itemsCount.toString(),
      order.updatedSearchFingerprint,
    ].join('|');
  }

  String _searchableTextForOrder(_OrderViewModel order) {
    final key = _orderSearchMemoKey(order);
    final memoValue = _orderSearchTextMemo[key];
    if (memoValue != null) return memoValue;

    final value = _normalizeLooseTextValue(
      <String>[
        order.id,
        order.shortId,
        order.customerName,
        order.phone,
        order.alternatePhone,
        order.governorate,
        order.city,
        order.landmark,
        order.notes,
        order.sourcePageName,
        order.ownerFullName,
        order.ownerPhone,
        order.processingNumber,
        order.courierCompanyName,
        order.courierTrackingNumber,
        order.inventoryStatusLabel,
        order.rawStatus,
        order.normalizedStatus,
        order.statusLabel,
        order.appOrderNumber.toString(),
        order.userOrderNumber.toString(),
        order.itemsCount.toString(),
        _formatMoney(order.totalAmount),
      ].join(' '),
    );

    _orderSearchTextMemo[key] = value;
    return value;
  }

  String _searchableDigitsForOrder(_OrderViewModel order) {
    final key = _orderSearchMemoKey(order);
    final memoValue = _orderSearchDigitsMemo[key];
    if (memoValue != null) return memoValue;

    final value = <String>[
      order.id,
      order.shortId,
      order.phone,
      order.alternatePhone,
      order.ownerPhone,
      order.processingNumber,
      order.courierTrackingNumber,
      order.appOrderNumber.toString(),
      order.userOrderNumber.toString(),
      order.itemsCount.toString(),
      order.totalAmount.toStringAsFixed(0),
    ].join(' ').replaceAll(RegExp(r'[^0-9]'), '');

    _orderSearchDigitsMemo[key] = value;
    return value;
  }

  bool _orderMatchesSearch(_OrderViewModel order, String normalizedQuery) {
    final queryDigits = normalizedQuery.replaceAll(RegExp(r'[^0-9]'), '');

    if (_searchableTextForOrder(order).contains(normalizedQuery)) {
      return true;
    }

    if (queryDigits.isNotEmpty &&
        _searchableDigitsForOrder(order).contains(queryDigits)) {
      return true;
    }

    return false;
  }

  int _countFor(_OrdersFilter filter) {
    if (_filterCountsVersion != _ordersDataVersion) {
      _filterCountsMemo
        ..clear()
        ..[_OrdersFilter.all] = _orders.length;

      for (final filterItem in _OrdersFilter.values) {
        if (filterItem == _OrdersFilter.all) continue;
        final statusKey = _statusKeyForFilter(filterItem);
        _filterCountsMemo[filterItem] = _orders
            .where((order) => order.normalizedStatus == statusKey)
            .length;
      }

      _filterCountsVersion = _ordersDataVersion;
    }

    return _filterCountsMemo[filter] ?? 0;
  }

  double get _visibleTotalAmount {
    final filteredOrders = _filteredOrders;
    if (_visibleTotalVersion == _ordersDataVersion &&
        _filteredOrdersFilter == _selectedFilter &&
        _filteredOrdersQuery == _normalizeLooseTextValue(_searchQuery) &&
        _visibleTotalMemoValue != null) {
      return _visibleTotalMemoValue!;
    }

    final total = filteredOrders.fold<double>(
      0,
      (sum, item) => sum + item.totalAmount,
    );

    _visibleTotalVersion = _ordersDataVersion;
    _visibleTotalMemoValue = total;
    return total;
  }

  bool _canEditDeliveryInfo(_OrderViewModel order) {
    final status = order.normalizedStatus.trim().toLowerCase();

    // أي حالة قبل قيد التوصيل تبقى قابلة للتعديل بالكامل.
    return !const <String>{
      'delivering',
      'delivered',
      'returned',
      'partial_returned',
      'rejected',
    }.contains(status);
  }

  bool _isMissingOptionalOrderColumnError(PostgrestException error) {
    final code = (error.code ?? '').toLowerCase();
    final message = error.message.toLowerCase();

    return code == 'pgrst204' ||
        code == '42703' ||
        message.contains('could not find') ||
        message.contains('column') ||
        message.contains('schema cache');
  }

  Future<void> _updateCustomerOrderForCurrentUser({
    required String orderId,
    required Map<String, dynamic> payload,
    Set<String> optionalColumns = const <String>{},
  }) async {
    Future<void> performUpdate(Map<String, dynamic> data) async {
      final ownerFilter = _ownerOrderOrFilter();
      final updateQuery = supabase
          .from('customer_orders')
          .update(data)
          .eq('id', orderId);

      if (ownerFilter.isNotEmpty) {
        await updateQuery.or(ownerFilter);
      } else {
        await updateQuery;
      }
    }

    try {
      await performUpdate(payload);
    } on PostgrestException catch (e) {
      if (optionalColumns.isEmpty || !_isMissingOptionalOrderColumnError(e)) {
        rethrow;
      }

      final fallbackPayload = Map<String, dynamic>.from(payload)
        ..removeWhere((key, _) => optionalColumns.contains(key));

      await performUpdate(fallbackPayload);
    }
  }

  bool _isLogistyOrder(_OrderViewModel order) {
    final courier = order.courierCompanyName.trim().toLowerCase();
    return courier.isEmpty || courier.contains('logisty');
  }

  bool _shouldUpdateLogistyShipment(_OrderViewModel order) {
    return order.courierTrackingNumber.trim().isNotEmpty && _isLogistyOrder(order);
  }

  bool _canDeleteLogistyShipment(_OrderViewModel order) {
    if (!_isLogistyOrder(order)) return false;
    if (order.courierTrackingNumber.trim().isEmpty) return false;

    return const <String>{
      'reviewing',
      'needs_review',
      'preparing',
      'ready_for_courier',
    }.contains(order.normalizedStatus.trim().toLowerCase());
  }

  String _deleteShipmentBlockedReason(_OrderViewModel order) {
    if (!_isLogistyOrder(order)) {
      return 'هذا الطلب غير مرتبط بشركة Logisty.';
    }

    if (order.courierTrackingNumber.trim().isEmpty) {
      return 'لا توجد شحنة مرتبطة بهذا الطلب.';
    }

    final status = order.normalizedStatus.trim().toLowerCase();
    if (const <String>{
      'delivering',
      'delivered',
      'returned',
      'partial_returned',
      'rejected',
    }.contains(status)) {
      return 'لا يمكن حذف الشحنة بعد تسليمها إلى شركة التوصيل أو بعد وصولها إلى مرحلة نهائية.';
    }

    return 'هذه الشحنة غير قابلة للحذف حالياً.';
  }

  String _statusAfterDeletedShipment(_OrderViewModel order) {
    final status = order.normalizedStatus.trim().toLowerCase();

    if (status == 'ready_for_courier') {
      return 'preparing';
    }

    if (const <String>{
      'reviewing',
      'needs_review',
      'preparing',
    }.contains(status)) {
      return status;
    }

    return 'preparing';
  }

  bool _isKnownLogistyDeleteGonePayload(dynamic value) {
    final text = _edgePayloadFlattenedText(value).toLowerCase();
    if (text.isEmpty) return false;

    return text.contains('4005') ||
        text.contains('لم يتم إيجاد الشحنة') ||
        text.contains('لم يتم ايجاد الشحنة') ||
        text.contains('لم يتم العثور') ||
        text.contains('الشحنة غير موجودة') ||
        text.contains('shipment not found') ||
        text.contains('not found') ||
        text.contains('not exist');
  }

  String _edgePayloadFlattenedText(dynamic value) {
    final decoded = _decodeEdgeFunctionValue(value);
    if (decoded == null) return '';
    if (decoded is String) return decoded;
    if (decoded is num || decoded is bool) return decoded.toString();
    if (decoded is List) {
      return decoded.map(_edgePayloadFlattenedText).join(' ');
    }
    if (decoded is Map) {
      return decoded.entries
          .map((entry) =>
              '${_safeString(entry.key)} ${_edgePayloadFlattenedText(entry.value)}')
          .join(' ');
    }
    return decoded.toString();
  }

  dynamic _decodeEdgeFunctionValue(dynamic value) {
    if (value == null) return null;
    if (value is String) {
      final text = value.trim();
      if (text.isEmpty) return '';
      try {
        return jsonDecode(text);
      } catch (_) {
        return text;
      }
    }
    return value;
  }

  Map<String, dynamic> _edgePayloadMap(dynamic value) {
    final decoded = _decodeEdgeFunctionValue(value);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return <String, dynamic>{};
  }

  String _edgePayloadMessage(dynamic value) {
    final decoded = _decodeEdgeFunctionValue(value);
    if (decoded == null) return '';
    if (decoded is String) return decoded.trim();
    if (decoded is List) {
      for (final item in decoded) {
        final found = _edgePayloadMessage(item);
        if (found.isNotEmpty) return found;
      }
      return '';
    }

    final map = _edgePayloadMap(decoded);
    for (final key in const <String>[
      'message',
      'msg',
      'note',
      'error',
      'errorMessage',
      'details',
      'description',
    ]) {
      final value = _safeString(map[key]);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  bool _edgePayloadFailed(dynamic value) {
    final decoded = _decodeEdgeFunctionValue(value);
    if (decoded == null) return false;
    if (decoded is List) {
      return decoded.any(_edgePayloadFailed);
    }

    final map = _edgePayloadMap(decoded);
    if (map.isNotEmpty) {
      final ok = map['ok'];
      if (ok is bool && ok == false) return true;

      final success = map['success'];
      if (success is bool && success == false) return true;

      if (_safeString(map['error']).isNotEmpty ||
          _safeString(map['errorMessage']).isNotEmpty) {
        return true;
      }

      return map.values.any(_edgePayloadFailed);
    }

    return false;
  }

  Future<void> _invokeUpdateShipmentForOrder(String orderId) async {
    await _ensureOrderStillBelongsToCurrentUser(orderId);

    final response = await supabase.functions.invoke(
      'send_to_logisty',
      body: <String, dynamic>{
        'action': 'update_shipment',
        'order_id': orderId,
        'dry_run': false,
      },
    );

    final payload = _decodeEdgeFunctionValue(response.data);
    if (_edgePayloadFailed(payload)) {
      final message = _edgePayloadMessage(payload);
      throw Exception(
        message.isEmpty
            ? 'تعذّر تحديث الشحنة لدى شركة التوصيل.'
            : message,
      );
    }
  }

  Future<void> _invokeDeleteShipmentForOrder(_OrderViewModel order) async {
    await _ensureOrderStillBelongsToCurrentUser(order.id);

    try {
      final response = await supabase.functions.invoke(
        'send_to_logisty',
        body: <String, dynamic>{
          'action': 'delete_shipment',
          'order_id': order.id,
          'courier_company_name': 'Logisty',
          'dry_run': false,
        },
      );

      final payload = _decodeEdgeFunctionValue(response.data);
      if (_edgePayloadFailed(payload) &&
          !_isKnownLogistyDeleteGonePayload(payload)) {
        final message = _edgePayloadMessage(payload);
        throw Exception(
          message.isEmpty
              ? 'تعذّر حذف الشحنة لدى شركة التوصيل.'
              : message,
        );
      }
    } catch (e) {
      if (_isKnownLogistyDeleteGonePayload(e.toString())) {
        return;
      }
      rethrow;
    }
  }

  Future<void> _clearDeletedShipmentLocally(_OrderViewModel order) async {
    await _ensureOrderStillBelongsToCurrentUser(order.id);

    final nextStatus = _statusAfterDeletedShipment(order);
    final now = DateTime.now().toIso8601String();

    final fullPayload = <String, dynamic>{
      'status': nextStatus,
      'courier_company_name': null,
      'courier_tracking_number': null,
      'courier_notes': null,
      'assigned_to_courier_at': null,
      'delivering_at': null,
      'updated_at': now,
    };

    final minimalPayload = <String, dynamic>{
      'status': nextStatus,
      'courier_company_name': null,
      'courier_tracking_number': null,
      'updated_at': now,
    };

    try {
      final ownerFilter = _ownerOrderOrFilter();
      final updateQuery = supabase
          .from('customer_orders')
          .update(fullPayload)
          .eq('id', order.id);

      if (ownerFilter.isNotEmpty) {
        await updateQuery.or(ownerFilter);
      } else {
        await updateQuery;
      }
    } on PostgrestException catch (e) {
      final message = e.message.toLowerCase();
      final code = (e.code ?? '').toLowerCase();
      final isMissingOptionalColumn = code == 'pgrst204' ||
          code == '42703' ||
          message.contains('could not find') ||
          message.contains('column') ||
          message.contains('schema cache');

      if (!isMissingOptionalColumn) rethrow;

      final ownerFilter = _ownerOrderOrFilter();
      final updateQuery = supabase
          .from('customer_orders')
          .update(minimalPayload)
          .eq('id', order.id);

      if (ownerFilter.isNotEmpty) {
        await updateQuery.or(ownerFilter);
      } else {
        await updateQuery;
      }
    }
  }

  Future<void> _confirmDeleteLogistyShipment(_OrderViewModel order) async {
    if (!_canDeleteLogistyShipment(order)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.orange.shade800,
          content: Text(_deleteShipmentBlockedReason(order)),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MyOrdersPage.withTajawalTheme(
        context,
        Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: const Text(
              'تأكيد حذف الشحنة',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
            content: Text(
              'سيتم حذف شحنة Logisty رقم ${order.courierTrackingNumber} فقط، مع بقاء الطلب والمنتجات والمبالغ دون تغيير.\n\nهذا الإجراء متاح فقط قبل تسليم الشحنة فعلياً إلى شركة التوصيل.',
              style: const TextStyle(
                height: 1.55,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('إلغاء'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('حذف الشحنة'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final orderId = order.id.trim();
    if (orderId.isEmpty || _deletingShipmentIds.contains(orderId)) return;
    _deletingShipmentIds.add(orderId);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: Duration(milliseconds: 900),
        content: Text('جاري حذف الشحنة...'),
      ),
    );

    try {
      await _invokeDeleteShipmentForOrder(order);
      await _clearDeletedShipmentLocally(order);
      if (mounted) {
        unawaited(_loadOrders(refresh: true));
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('تم حذف الشحنة وإزالة ربط شركة التوصيل من الطلب.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
          content: Text('تعذّر حذف الشحنة: $e'),
        ),
      );
    } finally {
      _deletingShipmentIds.remove(orderId);
    }
  }

  Future<bool> _handleShipmentDismiss(_OrderViewModel order) {
    Future<void>.microtask(() => _confirmDeleteLogistyShipment(order));
    return Future<bool>.value(false);
  }

  bool _canDeleteOrder(_OrderViewModel order) {
    final status = order.normalizedStatus.trim().toLowerCase();

    if (const <String>{
      'delivering',
      'delivered',
      'returned',
      'partial_returned',
    }.contains(status)) {
      return false;
    }

    if (order.courierTrackingNumber.trim().isNotEmpty &&
        !_canDeleteLogistyShipment(order)) {
      return false;
    }

    return true;
  }

  String _deleteOrderBlockedReason(_OrderViewModel order) {
    final status = order.normalizedStatus.trim().toLowerCase();

    if (const <String>{
      'delivering',
      'delivered',
      'returned',
      'partial_returned',
    }.contains(status)) {
      return 'لا يمكن حذف الطلب بعد دخوله مرحلة التوصيل أو وصوله إلى مرحلة نهائية.';
    }

    if (order.courierTrackingNumber.trim().isNotEmpty &&
        !_canDeleteLogistyShipment(order)) {
      return _deleteShipmentBlockedReason(order);
    }

    return 'هذا الطلب غير قابل للحذف حالياً.';
  }

  Future<void> _tryReleaseInventoryForDeletedOrder(_OrderViewModel order) async {
    if (order.id.trim().isEmpty) return;
    if (order.inventoryStatus.trim().toLowerCase() != 'reserved') return;

    try {
      await supabase.rpc(
        'release_order_inventory',
        params: <String, dynamic>{'p_order_id': order.id},
      );
    } on PostgrestException catch (e) {
      final code = (e.code ?? '').toLowerCase();
      final message = e.message.toLowerCase();
      final missingFunction = code == '42883' ||
          message.contains('function') ||
          message.contains('does not exist') ||
          message.contains('not found');
      if (!missingFunction) rethrow;
    }
  }

  Future<void> _deleteOrderLocally(_OrderViewModel order) async {
    await _ensureOrderStillBelongsToCurrentUser(order.id);

    if (order.courierTrackingNumber.trim().isNotEmpty &&
        _canDeleteLogistyShipment(order)) {
      await _invokeDeleteShipmentForOrder(order);
    }

    final response = await supabase.rpc(
      'rizq_delete_my_order',
      params: <String, dynamic>{
        'p_order_id': order.id,
      },
    );

    final payload = _decodeEdgeFunctionValue(response);
    if (payload is Map) {
      final map = Map<String, dynamic>.from(payload);
      final ok = map['ok'];
      if (ok is bool && !ok) {
        final message = _edgePayloadMessage(map);
        throw Exception(
          message.isEmpty ? 'تعذّر حذف الطلب من النظام.' : message,
        );
      }
    }
  }

  Future<void> _confirmDeleteOrder(_OrderViewModel order) async {
    if (!_canDeleteOrder(order)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.orange.shade800,
          content: Text(_deleteOrderBlockedReason(order)),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MyOrdersPage.withTajawalTheme(
        context,
        Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: const Text(
              'تأكيد حذف الطلب',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
            content: Text(
              'هل تريد حذف طلب ${order.customerName.isEmpty ? order.shortId : order.customerName}؟\n\nسيتم حذف الطلب وعناصره من النظام. إذا كان مرتبطاً بشحنة Logisty قابلة للحذف، سيتم حذف الشحنة أولاً.',
              style: const TextStyle(
                height: 1.55,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('إلغاء'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('تأكيد الحذف'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final orderId = order.id.trim();
    if (orderId.isEmpty || _deletingOrderIds.contains(orderId)) return;
    _deletingOrderIds.add(orderId);

    final removedIndex = _removeOrderFromLocalState(order);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: Duration(milliseconds: 900),
        content: Text('جاري حذف الطلب...'),
      ),
    );

    try {
      await _deleteOrderLocally(order);
      _knownOrderNotificationStates.remove(orderId);

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('تم حذف الطلب بنجاح.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (removedIndex >= 0) {
        _restoreOrderToLocalState(order, removedIndex);
      }
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
          content: Text('تعذّر حذف الطلب: $e'),
        ),
      );
    } finally {
      _deletingOrderIds.remove(orderId);
    }
  }

  Future<bool> _handleOrderDeleteDismiss(_OrderViewModel order) {
    Future<void>.microtask(() => _confirmDeleteOrder(order));
    return Future<bool>.value(false);
  }

  Future<void> _openEditDeliveryInfo(_OrderViewModel order) async {
    if (!_canEditDeliveryInfo(order)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('لا يمكن تعديل الطلب بعد دخوله مرحلة التوصيل.'),
        ),
      );
      return;
    }

    final result = await showDialog<_DeliveryEditResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MyOrdersPage.withTajawalTheme(
        context,
        Directionality(
          textDirection: TextDirection.rtl,
          child: _DeliveryEditDialog(order: order),
        ),
      ),
    );

    if (result == null) return;

    final shouldUpdateLogisty = _shouldUpdateLogistyShipment(order);

    if (mounted) {
      setState(() => _isRefreshing = true);
    }

    try {
      final now = DateTime.now().toIso8601String();
      final updatePayload = <String, dynamic>{
        'customer_name': result.customerName,
        'phone': result.phone,
        'alternate_phone': result.alternatePhone.isEmpty ? null : result.alternatePhone,
        'source_page_id': result.sourcePageId.isEmpty ? null : result.sourcePageId,
        'source_page_name': result.sourcePageName,
        'governorate': result.governorate,
        'city': result.city,
        'landmark': result.landmark.isEmpty ? null : result.landmark,
        'processing_number': result.processingNumber.isEmpty ? null : result.processingNumber,
        'notes': result.notes.isEmpty ? null : result.notes,
        'sale_price': result.finalPrice,
        'final_price': result.finalPrice,
        'delivery_fee': result.deliveryFee,
        'delivery_profit_per_order': result.deliveryProfitPerOrder,
        'total_amount': result.finalTotal,
        'total_final': result.finalTotal,
        'final_total': result.finalTotal,
        'payment_method': result.paymentMethod,
        'payment_method_label': result.paymentMethodLabel,
        'wallet_payment_amount': result.walletPaymentAmount,
        'cash_on_delivery_amount': result.cashOnDeliveryAmount,
        'wallet_available_balance': result.walletAvailableBalance,
        'updated_at': now,
      };

      await _updateCustomerOrderForCurrentUser(
        orderId: order.id,
        payload: updatePayload,
        optionalColumns: const <String>{
          'source_page_id',
          'source_page_name',
          'final_price',
          'delivery_profit_per_order',
          'total_final',
          'final_total',
          'payment_method',
          'payment_method_label',
          'wallet_payment_amount',
          'cash_on_delivery_amount',
          'wallet_available_balance',
        },
      );

      if (shouldUpdateLogisty) {
        await _invokeUpdateShipmentForOrder(order.id);
      }

      await _loadOrders(refresh: true);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            shouldUpdateLogisty
                ? 'تم حفظ التغييرات وتحديث الشحنة لدى شركة التوصيل.'
                : 'تم حفظ تغييرات الطلب بنجاح.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRefreshing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
          content: Text('تعذّر حفظ التغييرات: $e'),
        ),
      );
    }
  }

  void _openOrderDetails(_OrderViewModel order) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        return MyOrdersPage.withTajawalTheme(
          context,
          Directionality(
            textDirection: TextDirection.rtl,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                boxShadow: AppTheme.softShadow,
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppTheme.textSecondary.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              order.customerName.isEmpty
                                  ? 'طلب بدون اسم عميل'
                                  : order.customerName,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          _StatusBadge(
                            label: order.statusLabel,
                            color: order.visual.color,
                            icon: order.visual.icon,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'رقم الطلب: ${order.shortId}',
                        style: const TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      if (_canEditDeliveryInfo(order)) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              _openEditDeliveryInfo(order);
                            },
                            icon: const Icon(Icons.edit_location_alt_rounded),
                            label: Text(
                              _shouldUpdateLogistyShipment(order)
                                  ? 'تعديل الطلب وتحديث الشحنة'
                                  : 'تعديل الطلب',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.primaryDark,
                              side: const BorderSide(color: AppTheme.border),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      _SheetSection(
                        title: 'تفاصيل الطلب',
                        child: Column(
                          children: [
                            _InfoRow(
                              icon: Icons.calendar_today_rounded,
                              title: 'تاريخ الطلب',
                              value: _formatDateTime(order.createdAt),
                            ),
                            _InfoRow(
                              icon: Icons.format_list_numbered_rounded,
                              title: 'رقم النظام',
                              value: '#${order.appOrderNumber}',
                            ),
                            _InfoRow(
                              icon: Icons.person_outline_rounded,
                              title: 'رقم الطلب لديك',
                              value: '#${order.userOrderNumber}',
                            ),
                            _InfoRow(
                              icon: Icons.storefront_rounded,
                              title: 'مصدر الطلب',
                              value: order.sourcePageName.isEmpty
                                  ? 'غير متوفر'
                                  : order.sourcePageName,
                            ),
                            _InfoRow(
                              icon: Icons.badge_rounded,
                              title: 'اسم الحساب',
                              value: order.ownerFullName.isEmpty
                                  ? 'غير متوفر'
                                  : order.ownerFullName,
                            ),
                            _InfoRow(
                              icon: Icons.phone_rounded,
                              title: 'رقم المتجر',
                              value: order.ownerPhone.isEmpty
                                  ? 'غير متوفر'
                                  : order.ownerPhone,
                            ),
                            if (order.processingNumber.trim().isNotEmpty)
                              _InfoRow(
                                icon: Icons.confirmation_number_outlined,
                                title: 'رقم المعالجة',
                                value: order.processingNumber,
                              ),
                            if (order.courierCompanyName.trim().isNotEmpty)
                              _InfoRow(
                                icon: Icons.local_shipping_rounded,
                                title: 'شركة التوصيل',
                                value: order.courierCompanyName,
                              ),
                            _InfoRow(
                              icon: Icons.inventory_2_rounded,
                              title: 'حالة المخزون',
                              value: order.inventoryStatusLabel,
                            ),
                            _InfoRow(
                              icon: Icons.inventory_2_rounded,
                              title: 'عدد القطع',
                              value: '${order.itemsCount}',
                            ),
                            _InfoRow(
                              icon: Icons.verified_user_rounded,
                              title: 'حالة الطلب',
                              value: order.statusLabel,
                            ),
                            if (order.rawStatus.trim().isNotEmpty &&
                                order.rawStatus.trim() !=
                                    order.normalizedStatus.trim())
                              _InfoRow(
                                icon: Icons.settings_backup_restore_rounded,
                                title: 'حالة النظام الأصلية',
                                value: order.rawStatus,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _SheetSection(
                        title: 'بيانات العميل',
                        child: Column(
                          children: [
                            _InfoRow(
                              icon: Icons.person_rounded,
                              title: 'اسم العميل',
                              value: order.customerName.isEmpty
                                  ? 'غير متوفر'
                                  : order.customerName,
                            ),
                            _InfoRow(
                              icon: Icons.phone_rounded,
                              title: 'رقم الهاتف',
                              value: order.phone.isEmpty
                                  ? 'غير متوفر'
                                  : order.phone,
                            ),
                            if (order.alternatePhone.trim().isNotEmpty)
                              _InfoRow(
                                icon: Icons.phone_in_talk_rounded,
                                title: 'رقم بديل',
                                value: order.alternatePhone,
                              ),
                            _InfoRow(
                              icon: Icons.location_city_rounded,
                              title: 'المحافظة / المنطقة',
                              value:
                                  '${order.governorate.isEmpty ? "—" : order.governorate} / ${order.city.isEmpty ? "—" : order.city}',
                            ),
                            _InfoRow(
                              icon: Icons.place_rounded,
                              title: 'أقرب نقطة دالة',
                              value: order.landmark.isEmpty
                                  ? 'غير متوفر'
                                  : order.landmark,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _SheetSection(
                        title: 'الملخص المالي',
                        child: Column(
                          children: [
                            _InfoRow(
                              icon: Icons.receipt_long_rounded,
                              title: 'قيمة المنتجات',
                              value: '${_formatMoney(order.subtotal)} د.ع',
                            ),
                            _InfoRow(
                              icon: Icons.local_shipping_rounded,
                              title: 'التوصيل',
                              value: '${_formatMoney(order.deliveryFee)} د.ع',
                            ),
                            _InfoRow(
                              icon: Icons.discount_rounded,
                              title: 'الخصم',
                              value: '${_formatMoney(order.discount)} د.ع',
                            ),
                            _InfoRow(
                              icon: Icons.payments_rounded,
                              title: 'المبلغ النهائي',
                              value: '${_formatMoney(order.totalAmount)} د.ع',
                              isHighlighted: true,
                            ),
                          ],
                        ),
                      ),
                      if (order.notes.trim().isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _SheetSection(
                          title: 'ملاحظات الطلب',
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceSoft,
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Text(
                              order.notes,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary,
                                height: 1.55,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredOrders = _filteredOrders;

    return MyOrdersPage.withTajawalTheme(
      context,
      Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            elevation: 0,
            centerTitle: true,
            backgroundColor: AppTheme.background,
            surfaceTintColor: Colors.transparent,
            title: const Text(
              'إدارة الطلبات',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: () => _loadOrders(refresh: true),
            color: AppTheme.primary,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    child: Column(
                      children: [
                        _OrdersSearchField(
                          controller: _searchController,
                          onClear: () {
                            _searchDebounce?.cancel();
                            _searchController.clear();
                            if (mounted) {
                              setState(() {
                                _searchQuery = '';
                                _filteredOrdersVersion = null;
                                _visibleTotalVersion = null;
                                _filteredOrdersMemo = null;
                                _visibleTotalMemoValue = null;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            children: [
                              _FilterChipItem(
                                title: 'الكل',
                                count: _countFor(_OrdersFilter.all),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.all,
                                onTap: () => setState(
                                  () => _selectedFilter = _OrdersFilter.all,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'قيد المراجعة',
                                count: _countFor(_OrdersFilter.reviewing),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.reviewing,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.reviewing,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'بحاجة لمراجعة',
                                count: _countFor(_OrdersFilter.needsReview),
                                isSelected:
                                    _selectedFilter ==
                                        _OrdersFilter.needsReview,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.needsReview,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'قيد التجهيز',
                                count: _countFor(_OrdersFilter.preparing),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.preparing,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.preparing,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'جاهز للتسليم',
                                count: _countFor(_OrdersFilter.readyForCourier),
                                isSelected: _selectedFilter ==
                                    _OrdersFilter.readyForCourier,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.readyForCourier,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'قيد التوصيل',
                                count: _countFor(_OrdersFilter.delivering),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.delivering,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.delivering,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'تم التوصيل',
                                count: _countFor(_OrdersFilter.delivered),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.delivered,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.delivered,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'مرتجع',
                                count: _countFor(_OrdersFilter.returned),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.returned,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.returned,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'مرتجع جزئي',
                                count: _countFor(_OrdersFilter.partialReturned),
                                isSelected: _selectedFilter ==
                                    _OrdersFilter.partialReturned,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.partialReturned,
                                ),
                              ),
                              _FilterChipItem(
                                title: 'مرفوض',
                                count: _countFor(_OrdersFilter.rejected),
                                isSelected:
                                    _selectedFilter == _OrdersFilter.rejected,
                                onTap: () => setState(
                                  () => _selectedFilter =
                                      _OrdersFilter.rejected,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_isLoading)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 20),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => const Padding(
                          padding: EdgeInsets.only(bottom: 9),
                          child: _OrderCardSkeleton(),
                        ),
                        childCount: 5,
                      ),
                    ),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _StateMessageView(
                      icon: Icons.error_outline_rounded,
                      title: 'تعذّر تحميل الطلبات',
                      subtitle: _error!,
                      buttonText: 'إعادة المحاولة',
                      onPressed: _loadOrders,
                    ),
                  )
                else if (filteredOrders.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _StateMessageView(
                      icon: Icons.inventory_2_outlined,
                      title: 'لا توجد طلبات حالياً',
                      subtitle:
                          'ستظهر الطلبات المطابقة لهذه الحالة هنا تلقائياً.',
                      buttonText: 'تحديث',
                      onPressed: () => _loadOrders(refresh: true),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 20),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final order = filteredOrders[index];
                          final canDeleteShipment = _canDeleteLogistyShipment(order);
                          final canSwipeDeleteOrder = _canDeleteOrder(order);

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: Dismissible(
                              key: ValueKey(
                                'my_order_${order.id}_${order.courierTrackingNumber}_${order.normalizedStatus}',
                              ),
                              direction: canDeleteShipment
                                  ? DismissDirection.horizontal
                                  : canSwipeDeleteOrder
                                      ? DismissDirection.endToStart
                                      : DismissDirection.none,
                              background: canDeleteShipment
                                  ? const _DeleteShipmentSwipeBackground(
                                      alignment: Alignment.centerRight,
                                      textAlign: TextAlign.right,
                                    )
                                  : const _DeleteOrderSwipeBackground(
                                      alignment: Alignment.centerRight,
                                      textAlign: TextAlign.right,
                                    ),
                              secondaryBackground:
                                  const _DeleteOrderSwipeBackground(
                                alignment: Alignment.centerLeft,
                                textAlign: TextAlign.left,
                              ),
                              confirmDismiss: (direction) {
                                if (direction == DismissDirection.endToStart) {
                                  return _handleOrderDeleteDismiss(order);
                                }
                                if (canDeleteShipment) {
                                  return _handleShipmentDismiss(order);
                                }
                                return _handleOrderDeleteDismiss(order);
                              },
                              child: _OrderCard(
                                order: order,
                                onTap: () => _openOrderDetails(order),
                                canDeleteShipment: canDeleteShipment,
                                onEditDelivery: _canEditDeliveryInfo(order)
                                    ? () => _openEditDeliveryInfo(order)
                                    : null,
                              ),
                            ),
                          );
                        },
                        childCount: filteredOrders.length,
                      ),
                    ),
                  ),
                if (!_isLoading && _error == null && _hasMoreOrders)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 28),
                      child: OutlinedButton.icon(
                        onPressed: _isLoadingMoreOrders ? null : _loadMoreOrders,
                        icon: _isLoadingMoreOrders
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.keyboard_arrow_down_rounded),
                        label: Text(
                          _isLoadingMoreOrders ? 'جارٍ تحميل المزيد...' : 'عرض المزيد',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          foregroundColor: AppTheme.primary,
                          side: BorderSide(color: AppTheme.primary.withOpacity(0.35)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DeliveryEditResult {
  final String customerName;
  final String phone;
  final String alternatePhone;
  final String sourcePageId;
  final String sourcePageName;
  final String governorate;
  final String city;
  final String landmark;
  final String processingNumber;
  final String notes;
  final double finalPrice;
  final double deliveryFee;
  final double deliveryProfitPerOrder;
  final double finalTotal;
  final String paymentMethod;
  final String paymentMethodLabel;
  final double walletPaymentAmount;
  final double cashOnDeliveryAmount;
  final double walletAvailableBalance;

  const _DeliveryEditResult({
    required this.customerName,
    required this.phone,
    required this.alternatePhone,
    required this.sourcePageId,
    required this.sourcePageName,
    required this.governorate,
    required this.city,
    required this.landmark,
    required this.processingNumber,
    required this.notes,
    required this.finalPrice,
    required this.deliveryFee,
    required this.deliveryProfitPerOrder,
    required this.finalTotal,
    required this.paymentMethod,
    required this.paymentMethodLabel,
    required this.walletPaymentAmount,
    required this.cashOnDeliveryAmount,
    required this.walletAvailableBalance,
  });
}


String _digitsOnly(String value) {
  return value.replaceAll(RegExp(r'[^0-9]'), '');
}

String _moneyInputText(double value) {
  final rounded = value.round();
  if (rounded <= 0) return '';
  return rounded.toString();
}

double _parseMoneyInput(String value) {
  final digits = _digitsOnly(value);
  if (digits.isEmpty) return 0;
  return double.tryParse(digits) ?? 0;
}
class _DeliveryEditDialog extends StatefulWidget {
  final _OrderViewModel order;

  const _DeliveryEditDialog({required this.order});

  @override
  State<_DeliveryEditDialog> createState() => _DeliveryEditDialogState();
}

class _DeliveryEditDialogState extends State<_DeliveryEditDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _alternatePhoneController;
  late final TextEditingController _sourcePageNameController;
  late final TextEditingController _governorateController;
  late final TextEditingController _cityController;
  late final TextEditingController _landmarkController;
  late final TextEditingController _processingNumberController;
  late final TextEditingController _finalPriceController;
  late final TextEditingController _walletPaymentAmountController;
  late final TextEditingController _walletAvailableBalanceController;
  late final TextEditingController _notesController;

  late String _paymentMethod;

  static const String _cashOnDelivery = 'cashOnDelivery';
  static const String _fullWallet = 'fullWallet';
  static const String _partialWallet = 'partialWallet';

  @override
  void initState() {
    super.initState();
    final double initialSubtotal = widget.order.finalPrice > 0
        ? widget.order.finalPrice
        : math.max(widget.order.totalAmount - widget.order.deliveryFee, 0.0);
    final double initialFinalTotal = widget.order.finalTotal > 0
        ? widget.order.finalTotal
        : (widget.order.totalAmount > 0
            ? widget.order.totalAmount
            : initialSubtotal + widget.order.deliveryFee);

    _nameController = TextEditingController(text: widget.order.customerName);
    _phoneController = TextEditingController(
      text: _digitsOnly(widget.order.phone).takeFirst(11),
    );
    _alternatePhoneController = TextEditingController(
      text: _digitsOnly(widget.order.alternatePhone).takeFirst(11),
    );
    _sourcePageNameController = TextEditingController(
      text: widget.order.sourcePageName,
    );
    _governorateController = TextEditingController(text: widget.order.governorate);
    _cityController = TextEditingController(text: widget.order.city);
    _landmarkController = TextEditingController(text: widget.order.landmark);
    _processingNumberController = TextEditingController(text: widget.order.processingNumber);
    _finalPriceController = TextEditingController(
      text: _moneyInputText(initialFinalTotal),
    );
    _walletPaymentAmountController = TextEditingController(
      text: _moneyInputText(widget.order.walletPaymentAmount),
    );
    _walletAvailableBalanceController = TextEditingController(
      text: _moneyInputText(widget.order.walletAvailableBalance),
    );
    _notesController = TextEditingController(text: widget.order.notes);
    _paymentMethod = _normalizePaymentMethod(widget.order.paymentMethod);

    if (_paymentMethod == _fullWallet &&
        _parseMoneyInput(_walletPaymentAmountController.text) <= 0 &&
        initialFinalTotal > 0) {
      _walletPaymentAmountController.text = _moneyInputText(initialFinalTotal);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _alternatePhoneController.dispose();
    _sourcePageNameController.dispose();
    _governorateController.dispose();
    _cityController.dispose();
    _landmarkController.dispose();
    _processingNumberController.dispose();
    _finalPriceController.dispose();
    _walletPaymentAmountController.dispose();
    _walletAvailableBalanceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String _normalizePaymentMethod(String value) {
    final normalized = value.trim().toLowerCase().replaceAll('_', '');
    if (normalized == 'fullwallet' || normalized == 'walletfull') {
      return _fullWallet;
    }
    if (normalized == 'partialwallet' || normalized == 'walletpartial') {
      return _partialWallet;
    }
    return _cashOnDelivery;
  }

  String _paymentMethodLabel(String value) {
    switch (_normalizePaymentMethod(value)) {
      case _fullWallet:
        return 'الدفع بالكامل من المحفظة';
      case _partialWallet:
        return 'دفع جزئي من المحفظة';
      case _cashOnDelivery:
      default:
        return 'الدفع عند الاستلام';
    }
  }

  double get _finalTotalValue => _parseMoneyInput(_finalPriceController.text);
  double get _deliveryFeeValue => widget.order.deliveryFee > 0 ? widget.order.deliveryFee : 0;
  double get _deliveryProfitValue =>
      widget.order.deliveryProfitPerOrder > 0 ? widget.order.deliveryProfitPerOrder : 0;
  double get _finalPriceValue =>
      math.max(_finalTotalValue - _deliveryFeeValue, 0.0);
  double get _walletAvailableBalanceValue =>
      _parseMoneyInput(_walletAvailableBalanceController.text);

  double get _walletPaymentAmountValue {
    switch (_paymentMethod) {
      case _fullWallet:
        return _finalTotalValue;
      case _partialWallet:
        return _parseMoneyInput(_walletPaymentAmountController.text);
      case _cashOnDelivery:
      default:
        return 0;
    }
  }

  double get _cashOnDeliveryAmountValue {
    return math.max(_finalTotalValue - _walletPaymentAmountValue, 0.0);
  }

  void _handleMoneyChanged(String _) {
    if (!mounted) return;
    if (_paymentMethod == _fullWallet) {
      _walletPaymentAmountController.text = _moneyInputText(_finalTotalValue);
    }
    setState(() {});
  }

  void _submit() {
    final name = _nameController.text.trim();
    final phone = _digitsOnly(_phoneController.text);
    final alternatePhone = _digitsOnly(_alternatePhoneController.text);
    final sourcePageName = _sourcePageNameController.text.trim();
    final governorate = _governorateController.text.trim();
    final city = _cityController.text.trim();
    final finalPrice = _finalPriceValue;
    final deliveryFee = _deliveryFeeValue;
    final deliveryProfit = _deliveryProfitValue;
    final finalTotal = _finalTotalValue;
    final walletPaymentAmount = _walletPaymentAmountValue;
    final cashOnDeliveryAmount = _cashOnDeliveryAmountValue;
    final walletAvailableBalance = _walletAvailableBalanceValue;

    if (name.isEmpty) {
      _showInlineError('اسم العميل مطلوب.');
      return;
    }

    if (phone.length != 11) {
      _showInlineError('رقم الهاتف يجب أن يتكون من 11 رقماً.');
      return;
    }

    if (alternatePhone.isNotEmpty && alternatePhone.length != 11) {
      _showInlineError('الرقم البديل يجب أن يتكون من 11 رقماً أو يُترك فارغاً.');
      return;
    }

    if (sourcePageName.isEmpty) {
      _showInlineError('مصدر الطلب مطلوب.');
      return;
    }

    if (governorate.isEmpty) {
      _showInlineError('يرجى تحديد المحافظة.');
      return;
    }

    if (city.isEmpty) {
      _showInlineError('يرجى تحديد المدينة أو المنطقة.');
      return;
    }

    if (finalTotal <= 0) {
      _showInlineError('المبلغ النهائي مطلوب ويجب أن يكون أكبر من صفر.');
      return;
    }

    if (_paymentMethod == _partialWallet) {
      if (walletPaymentAmount <= 0) {
        _showInlineError('أدخل مبلغ الدفع الجزئي من المحفظة.');
        return;
      }
      if (walletPaymentAmount >= finalTotal) {
        _showInlineError('للدفع الكامل اختر الدفع بالكامل من المحفظة.');
        return;
      }
    }

    if (_paymentMethod == _fullWallet && finalTotal <= 0) {
      _showInlineError('المبلغ النهائي غير صحيح.');
      return;
    }

    if (walletAvailableBalance > 0 && walletPaymentAmount > walletAvailableBalance) {
      _showInlineError('مبلغ المحفظة أكبر من الرصيد المتاح.');
      return;
    }

    Navigator.of(context).pop(
      _DeliveryEditResult(
        customerName: name,
        phone: phone,
        alternatePhone: alternatePhone,
        sourcePageId: widget.order.sourcePageId,
        sourcePageName: sourcePageName,
        governorate: governorate,
        city: city,
        landmark: _landmarkController.text.trim(),
        processingNumber: _processingNumberController.text.trim(),
        notes: _notesController.text.trim(),
        finalPrice: finalPrice,
        deliveryFee: deliveryFee,
        deliveryProfitPerOrder: deliveryProfit,
        finalTotal: finalTotal,
        paymentMethod: _paymentMethod,
        paymentMethodLabel: _paymentMethodLabel(_paymentMethod),
        walletPaymentAmount: walletPaymentAmount,
        cashOnDeliveryAmount: cashOnDeliveryAmount,
        walletAvailableBalance: walletAvailableBalance,
      ),
    );
  }

  void _showInlineError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.red.shade700,
        content: Text(message),
      ),
    );
  }

  Widget _buildFinalTotalPreview() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.primary.withOpacity(0.15)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.receipt_long_rounded,
            size: 19,
            color: AppTheme.primaryDark,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'المبلغ النهائي',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: AppTheme.primaryDark,
              ),
            ),
          ),
          Text(
            '${_formatMoney(_finalTotalValue)} د.ع',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
              color: AppTheme.primaryDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentSummary() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          _MiniSummaryRow(
            label: 'طريقة الدفع',
            value: _paymentMethodLabel(_paymentMethod),
          ),
          const SizedBox(height: 7),
          _MiniSummaryRow(
            label: 'من المحفظة',
            value: '${_formatMoney(_walletPaymentAmountValue)} د.ع',
          ),
          const SizedBox(height: 7),
          _MiniSummaryRow(
            label: 'عند الاستلام',
            value: '${_formatMoney(_cashOnDeliveryAmountValue)} د.ع',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.edit_note_rounded,
                      color: AppTheme.primaryDark,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تعديل الطلب',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'عدّل بيانات الطلب قبل انتقاله إلى مرحلة التوصيل.',
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSoft,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Text(
                  'هذه البيانات مطابقة لطلب سريع: بيانات العميل، مصدر الطلب، العنوان، رقم المعالجة، المبلغ النهائي، طريقة الدفع، والملاحظات.',
                  style: TextStyle(
                    fontSize: 11.8,
                    height: 1.42,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary.withOpacity(0.95),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _DeliveryTextField(
                controller: _nameController,
                label: 'اسم العميل',
                icon: Icons.person_rounded,
              ),
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _phoneController,
                label: 'رقم الهاتف',
                icon: Icons.phone_rounded,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
              ),
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _alternatePhoneController,
                label: 'رقم بديل',
                icon: Icons.phone_in_talk_rounded,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
              ),
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _sourcePageNameController,
                label: 'مصدر الطلب',
                icon: Icons.storefront_rounded,
              ),
              if (widget.order.sourcePageId.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'معرّف مصدر الطلب محفوظ: ${widget.order.sourcePageId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _DeliveryTextField(
                      controller: _governorateController,
                      label: 'المحافظة',
                      icon: Icons.location_city_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _DeliveryTextField(
                      controller: _cityController,
                      label: 'المدينة / المنطقة',
                      icon: Icons.map_rounded,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _landmarkController,
                label: 'أقرب نقطة دالة',
                icon: Icons.place_rounded,
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _processingNumberController,
                label: 'رقم المعالجة',
                icon: Icons.confirmation_number_outlined,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 12),
              _DeliveryTextField(
                controller: _finalPriceController,
                label: 'المبلغ النهائي',
                icon: Icons.payments_rounded,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _handleMoneyChanged,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: _paymentMethod,
                items: const [
                  DropdownMenuItem(
                    value: _cashOnDelivery,
                    child: Text('الدفع عند الاستلام'),
                  ),
                  DropdownMenuItem(
                    value: _fullWallet,
                    child: Text('الدفع بالكامل من المحفظة'),
                  ),
                  DropdownMenuItem(
                    value: _partialWallet,
                    child: Text('دفع جزئي من المحفظة'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _paymentMethod = value;
                    if (_paymentMethod == _fullWallet) {
                      _walletPaymentAmountController.text =
                          _moneyInputText(_finalTotalValue);
                    } else if (_paymentMethod == _cashOnDelivery) {
                      _walletPaymentAmountController.clear();
                    }
                  });
                },
                decoration: InputDecoration(
                  labelText: 'طريقة الدفع',
                  labelStyle: const TextStyle(
                    fontSize: 12.4,
                    fontWeight: FontWeight.w700,
                  ),
                  prefixIcon: const Icon(Icons.account_balance_wallet_rounded, size: 18),
                  prefixIconConstraints: const BoxConstraints(minWidth: 42),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  filled: true,
                  fillColor: AppTheme.surfaceSoft,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: AppTheme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: AppTheme.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: AppTheme.primary, width: 1.2),
                  ),
                ),
              ),
              if (_paymentMethod == _partialWallet) ...[
                const SizedBox(height: 8),
                _DeliveryTextField(
                  controller: _walletPaymentAmountController,
                  label: 'المبلغ المستخدم من المحفظة',
                  icon: Icons.wallet_rounded,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: _handleMoneyChanged,
                ),
              ],
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _walletAvailableBalanceController,
                label: 'الرصيد المتاح في المحفظة',
                icon: Icons.account_balance_rounded,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _handleMoneyChanged,
              ),
              const SizedBox(height: 8),
              _buildPaymentSummary(),
              const SizedBox(height: 8),
              _DeliveryTextField(
                controller: _notesController,
                label: 'ملاحظات الطلب',
                icon: Icons.notes_rounded,
                maxLines: 3,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        side: const BorderSide(color: AppTheme.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'إلغاء',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _submit,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('حفظ التغييرات'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        padding: const EdgeInsets.symmetric(vertical: 10),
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
    );
  }
}

class _MiniSummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _MiniSummaryRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 11.8,
            fontWeight: FontWeight.w900,
            color: AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

extension _QuickTakeString on String {
  String takeFirst(int count) {
    if (length <= count) return this;
    return substring(0, count);
  }
}

class _DeliveryTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;
  final int maxLines;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  const _DeliveryTextField({
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
    this.maxLines = 1,
    this.inputFormatters,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w700),
      keyboardType: keyboardType,
      maxLines: maxLines,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      textInputAction: maxLines == 1 ? TextInputAction.next : TextInputAction.newline,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w700),
        prefixIcon: Icon(icon, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        filled: true,
        fillColor: AppTheme.surfaceSoft,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: AppTheme.primary, width: 1.2),
        ),
      ),
    );
  }
}

class _OrderViewModel {
  final String id;
  final String customerName;
  final String phone;
  final String alternatePhone;
  final String governorate;
  final String city;
  final String landmark;
  final String notes;
  final String sourcePageId;
  final String sourcePageName;
  final String ownerFullName;
  final String ownerPhone;
  final String processingNumber;
  final String courierCompanyName;
  final String courierTrackingNumber;
  final String inventoryStatus;
  final String inventoryStatusLabel;
  final String rawStatus;
  final String normalizedStatus;
  final String statusLabel;
  final double salePrice;
  final double subtotal;
  final double deliveryFee;
  final double discount;
  final double totalAmount;
  final double finalPrice;
  final double deliveryProfitPerOrder;
  final double finalTotal;
  final String paymentMethod;
  final String paymentMethodLabel;
  final double walletPaymentAmount;
  final double cashOnDeliveryAmount;
  final double walletAvailableBalance;
  final double costTotal;
  final double profitTotal;
  final int itemsCount;
  final int appOrderNumber;
  final int userOrderNumber;
  final DateTime createdAt;

  const _OrderViewModel({
    required this.id,
    required this.customerName,
    required this.phone,
    required this.alternatePhone,
    required this.governorate,
    required this.city,
    required this.landmark,
    required this.notes,
    required this.sourcePageId,
    required this.sourcePageName,
    required this.ownerFullName,
    required this.ownerPhone,
    required this.processingNumber,
    required this.courierCompanyName,
    required this.courierTrackingNumber,
    required this.inventoryStatus,
    required this.inventoryStatusLabel,
    required this.rawStatus,
    required this.normalizedStatus,
    required this.statusLabel,
    required this.salePrice,
    required this.subtotal,
    required this.deliveryFee,
    required this.discount,
    required this.totalAmount,
    required this.finalPrice,
    required this.deliveryProfitPerOrder,
    required this.finalTotal,
    required this.paymentMethod,
    required this.paymentMethodLabel,
    required this.walletPaymentAmount,
    required this.cashOnDeliveryAmount,
    required this.walletAvailableBalance,
    required this.costTotal,
    required this.profitTotal,
    required this.itemsCount,
    required this.appOrderNumber,
    required this.userOrderNumber,
    required this.createdAt,
  });

  factory _OrderViewModel.fromMap(Map<String, dynamic> map) {
    final rawStatus = _safeString(map['raw_status'], fallback: _safeString(map['status']));
    final normalizedStatus = _safeString(
      map['normalized_status'],
      fallback: rawStatus.isEmpty ? 'reviewing' : rawStatus,
    );

    return _OrderViewModel(
      id: _safeString(map['id']),
      customerName: _safeString(map['customer_name']),
      phone: _safeString(map['phone']),
      alternatePhone: _safeString(map['alternate_phone']),
      governorate: _safeString(map['governorate']),
      city: _safeString(map['city']),
      landmark: _safeString(map['landmark']),
      notes: _safeString(map['notes']),
      sourcePageId: _safeString(map['source_page_id']),
      sourcePageName: _safeString(map['source_page_name']),
      ownerFullName: _safeString(
        map['owner_full_name'],
        fallback: _safeString(map['account_full_name']),
      ),
      ownerPhone: _safeString(
        map['owner_phone'],
        fallback: _safeString(map['account_phone']),
      ),
      processingNumber: _safeString(
        map['processing_number'],
        fallback: _safeString(map['processingNumber']),
      ),
      courierCompanyName: _safeString(map['courier_company_name']),
      courierTrackingNumber: _safeString(
        map['courier_tracking_number'],
        fallback: _firstNonEmptyValue([
          map['courier_tracking_no'],
          map['courierTrackingNumber'],
          map['tracking_number'],
          map['trackingNumber'],
        ]),
      ),
      inventoryStatus: _safeString(map['inventory_status']),
      inventoryStatusLabel: _safeString(
        map['inventory_status_label'],
        fallback: _safeString(map['inventory_status']),
      ),
      rawStatus: rawStatus,
      normalizedStatus: normalizedStatus,
      statusLabel: _safeString(
        map['status_label'],
        fallback: rawStatus.isEmpty ? 'قيد المراجعة' : rawStatus,
      ),
      salePrice: _safeDouble(map['sale_price']),
      subtotal: _safeDouble(map['subtotal']),
      deliveryFee: _safeDouble(map['delivery_fee']),
      discount: _safeDouble(map['discount']),
      totalAmount: _safeDouble(
        _firstNonEmptyValue([
          map['total_amount'],
          map['total_final'],
          map['final_total'],
        ]),
      ),
      finalPrice: _safeDouble(
        _firstNonEmptyValue([
          map['final_price'],
          map['sale_price'],
          map['subtotal'],
        ]),
      ),
      deliveryProfitPerOrder: _safeDouble(
        _firstNonEmptyValue([
          map['delivery_profit_per_order'],
          map['delivery_profit'],
        ]),
      ),
      finalTotal: _safeDouble(
        _firstNonEmptyValue([
          map['final_total'],
          map['total_final'],
          map['total_amount'],
        ]),
      ),
      paymentMethod: _safeString(
        map['payment_method'],
        fallback: _safeString(map['paymentMethod'], fallback: 'cashOnDelivery'),
      ),
      paymentMethodLabel: _safeString(
        map['payment_method_label'],
        fallback: _safeString(
          map['paymentMethodLabel'],
          fallback: 'الدفع عند الاستلام',
        ),
      ),
      walletPaymentAmount: _safeDouble(
        _firstNonEmptyValue([
          map['wallet_payment_amount'],
          map['walletPaymentAmount'],
        ]),
      ),
      cashOnDeliveryAmount: _safeDouble(
        _firstNonEmptyValue([
          map['cash_on_delivery_amount'],
          map['cashOnDeliveryAmount'],
        ]),
      ),
      walletAvailableBalance: _safeDouble(
        _firstNonEmptyValue([
          map['wallet_available_balance'],
          map['walletAvailableBalance'],
        ]),
      ),
      costTotal: _safeDouble(map['cost_total']),
      profitTotal: _safeDouble(map['profit_total']),
      itemsCount: _safeInt(map['items_count']),
      appOrderNumber: _safeInt(map['app_order_number']),
      userOrderNumber: _safeInt(map['user_order_number']),
      createdAt: _safeDate(map['created_at']),
    );
  }

  String get shortId {
    if (appOrderNumber > 0) return appOrderNumber.toString();
    if (id.length <= 8) return id;
    return id.substring(id.length - 8);
  }

  String get updatedSearchFingerprint {
    return <String>[
      customerName,
      phone,
      alternatePhone,
      governorate,
      city,
      landmark,
      sourcePageName,
      ownerFullName,
      ownerPhone,
      processingNumber,
      statusLabel,
      inventoryStatusLabel,
    ].join('|');
  }

  _OrderVisuals get visual {
    switch (normalizedStatus) {
      case 'reviewing':
        return const _OrderVisuals(
          color: Color(0xFF5B6EF5),
          softColor: Color(0xFFECEFFF),
          icon: Icons.schedule_rounded,
        );
      case 'needs_review':
        return const _OrderVisuals(
          color: Color(0xFFF59E0B),
          softColor: Color(0xFFFFF6E0),
          icon: Icons.fact_check_rounded,
        );
      case 'preparing':
        return const _OrderVisuals(
          color: Color(0xFFF59E0B),
          softColor: Color(0xFFFFF6E0),
          icon: Icons.inventory_2_rounded,
        );
      case 'ready_for_courier':
        return const _OrderVisuals(
          color: Color(0xFF0F766E),
          softColor: Color(0xFFE8FFFA),
          icon: Icons.local_shipping_rounded,
        );
      case 'delivering':
        return const _OrderVisuals(
          color: Color(0xFF2563EB),
          softColor: Color(0xFFEAF2FF),
          icon: Icons.local_shipping_outlined,
        );
      case 'delivered':
        return const _OrderVisuals(
          color: Color(0xFF16A34A),
          softColor: Color(0xFFEAF9EF),
          icon: Icons.check_circle_rounded,
        );
      case 'returned':
        return const _OrderVisuals(
          color: Color(0xFFEF4444),
          softColor: Color(0xFFFFEBEB),
          icon: Icons.undo_rounded,
        );
      case 'partial_returned':
        return const _OrderVisuals(
          color: Color(0xFFEA580C),
          softColor: Color(0xFFFFEDD5),
          icon: Icons.assignment_returned_outlined,
        );
      case 'rejected':
        return const _OrderVisuals(
          color: Color(0xFFEF4444),
          softColor: Color(0xFFFFEBEB),
          icon: Icons.cancel_rounded,
        );
      default:
        return const _OrderVisuals(
          color: Color(0xFF64748B),
          softColor: Color(0xFFF1F5F9),
          icon: Icons.inventory_rounded,
        );
    }
  }
}

class _OrderNotificationCopy {
  final String title;
  final String body;

  const _OrderNotificationCopy({
    required this.title,
    required this.body,
  });
}

class _OrderVisuals {
  final Color color;
  final Color softColor;
  final IconData icon;

  const _OrderVisuals({
    required this.color,
    required this.softColor,
    required this.icon,
  });
}

class _OrdersSearchField extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onClear;

  const _OrdersSearchField({
    required this.controller,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppTheme.textPrimary,
        ),
        decoration: InputDecoration(
          hintText: 'ابحث بالاسم، الهاتف، رقم الطلب، المصدر أو الحالة...',
          hintStyle: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary.withOpacity(0.78),
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppTheme.textSecondary,
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, value, __) {
              if (value.text.trim().isEmpty) {
                return const SizedBox.shrink();
              }

              return IconButton(
                onPressed: onClear,
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppTheme.textSecondary,
                ),
              );
            },
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 13,
          ),
        ),
      ),
    );
  }
}

class _SummaryHeroCard extends StatelessWidget {
  final int totalOrders;
  final int visibleOrders;
  final double visibleTotalAmount;
  final int reviewingCount;
  final int preparingCount;
  final int readyForCourierCount;
  final int deliveringCount;
  final int deliveredCount;
  final int returnedCount;
  final int partialReturnedCount;
  final int rejectedCount;
  final DateTime? lastLoadedAt;
  final bool isRefreshing;

  const _SummaryHeroCard({
    required this.totalOrders,
    required this.visibleOrders,
    required this.visibleTotalAmount,
    required this.reviewingCount,
    required this.preparingCount,
    required this.readyForCourierCount,
    required this.deliveringCount,
    required this.deliveredCount,
    required this.returnedCount,
    required this.partialReturnedCount,
    required this.rejectedCount,
    required this.lastLoadedAt,
    required this.isRefreshing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 13, 13, 13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppTheme.primary,
            AppTheme.primaryDark,
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.assignment_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'لوحة الطلبات',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'تابع حالات الطلبات وتفاصيلها من مكان واحد',
                      style: TextStyle(
                        fontSize: 11.3,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFEAEFFF),
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (isRefreshing)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _HeroMiniStat(
                title: 'إجمالي الطلبات',
                value: '$totalOrders',
              ),
              _HeroMiniStat(
                title: 'الطلبات المعروضة',
                value: '$visibleOrders',
              ),
              _HeroMiniStat(
                title: 'قيمة الطلبات المعروضة',
                value: '${_formatMoney(visibleTotalAmount)} د.ع',
                wide: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _TinyPill(text: 'قيد المراجعة $reviewingCount'),
              _TinyPill(text: 'قيد التجهيز $preparingCount'),
              _TinyPill(text: 'جاهز للتسليم $readyForCourierCount'),
              _TinyPill(text: 'قيد التوصيل $deliveringCount'),
              _TinyPill(text: 'تم التوصيل $deliveredCount'),
              _TinyPill(text: 'مرتجع $returnedCount'),
              _TinyPill(text: 'مرتجع جزئي $partialReturnedCount'),
              _TinyPill(text: 'مرفوض $rejectedCount'),
            ],
          ),
          if (lastLoadedAt != null) ...[
            const SizedBox(height: 9),
            Text(
              'آخر تحديث ${_formatDateTime(lastLoadedAt!)}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFFEAEFFF),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroMiniStat extends StatelessWidget {
  final String title;
  final String value;
  final bool wide;

  const _HeroMiniStat({
    required this.title,
    required this.value,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: wide ? 154 : 96,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.13),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withOpacity(0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 10.8,
              fontWeight: FontWeight.w700,
              color: Color(0xFFEAF1FF),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.2,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _TinyPill extends StatelessWidget {
  final String text;

  const _TinyPill({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  final String title;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterChipItem({
    required this.title,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final backgroundColor = isSelected ? AppTheme.primary : AppTheme.surface;
    final textColor = isSelected ? Colors.white : AppTheme.textPrimary;

    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.border,
          ),
          boxShadow: isSelected ? AppTheme.softShadow : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(15),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              child: Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Colors.white.withOpacity(0.18)
                          : AppTheme.surfaceSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 10.8,
                        fontWeight: FontWeight.w900,
                        color: textColor,
                      ),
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

class _DeleteOrderSwipeBackground extends StatelessWidget {
  final Alignment alignment;
  final TextAlign textAlign;

  const _DeleteOrderSwipeBackground({
    required this.alignment,
    required this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: Colors.red.shade700,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: textAlign == TextAlign.right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          const Icon(Icons.delete_forever_rounded, color: Colors.white),
          const SizedBox(height: 4),
          Text(
            'حذف الطلب',
            textAlign: textAlign,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeleteShipmentSwipeBackground extends StatelessWidget {
  final Alignment alignment;
  final TextAlign textAlign;

  const _DeleteShipmentSwipeBackground({
    required this.alignment,
    required this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.red.shade700,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisAlignment: alignment == Alignment.centerRight
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (alignment == Alignment.centerLeft) ...[
            const Icon(Icons.delete_outline_rounded, color: Colors.white),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              'حذف الشحنة',
              textAlign: textAlign,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.6,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (alignment == Alignment.centerRight) ...[
            const SizedBox(width: 5),
            const Icon(Icons.delete_outline_rounded, color: Colors.white),
          ],
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final _OrderViewModel order;
  final VoidCallback onTap;
  final VoidCallback? onEditDelivery;
  final bool canDeleteShipment;

  const _OrderCard({
    required this.order,
    required this.onTap,
    this.onEditDelivery,
    this.canDeleteShipment = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: order.visual.softColor,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        order.visual.icon,
                        color: order.visual.color,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.customerName.isEmpty
                                ? 'طلب بدون اسم عميل'
                                : order.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.4,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            order.phone.isEmpty
                                ? 'رقم الهاتف غير متوفر'
                                : order.phone,
                            style: const TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StatusBadge(
                      label: order.statusLabel,
                      color: order.visual.color,
                      icon: order.visual.icon,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _SmallInfoBox(
                        icon: Icons.payments_rounded,
                        title: 'المبلغ النهائي',
                        value: '${_formatMoney(order.totalAmount)} د.ع',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SmallInfoBox(
                        icon: Icons.inventory_2_rounded,
                        title: 'عدد القطع',
                        value: '${order.itemsCount}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _MiniLine(
                        icon: Icons.storefront_rounded,
                        text: order.sourcePageName.isEmpty
                            ? 'بدون مصدر'
                            : order.sourcePageName,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _MiniLine(
                        icon: Icons.location_on_rounded,
                        text: order.city.isEmpty ? 'غير متوفر' : order.city,
                      ),
                    ),
                  ],
                ),
                if (onEditDelivery != null || canDeleteShipment) ...[
                  const SizedBox(height: 9),
                  if (onEditDelivery != null)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: onEditDelivery,
                        icon: const Icon(
                          Icons.edit_location_alt_rounded,
                          size: 16,
                        ),
                        label: const Text('تعديل الطلب'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.primaryDark,
                          side: const BorderSide(color: AppTheme.border),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  if (canDeleteShipment) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.055),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.red.withOpacity(0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.swipe_right_alt_rounded,
                            size: 17,
                            color: Colors.red.shade700,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'اسحب بطاقة الطلب للوصول إلى إجراءات الحذف عند الحاجة.',
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.32,
                                fontWeight: FontWeight.w800,
                                color: Colors.red.shade700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.access_time_rounded,
                      size: 15,
                      color: AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        _formatDateTime(order.createdAt),
                        style: const TextStyle(
                          fontSize: 11.3,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      '#${order.shortId}',
                      style: const TextStyle(
                        fontSize: 11.3,
                        fontWeight: FontWeight.w900,
                        color: AppTheme.textPrimary,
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
  }
}

class _SmallInfoBox extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _SmallInfoBox({
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSoft,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppTheme.primaryDark),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10.4,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.textPrimary,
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

class _MiniLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MiniLine({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: AppTheme.textSecondary),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.4,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const _StatusBadge({
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _SheetSection({
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 11, 11, 11),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13.6,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 9),
          child,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final bool isHighlighted;

  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
    this.isHighlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final valueColor =
        isHighlighted ? AppTheme.primaryDark : AppTheme.textPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 31,
            height: 31,
            decoration: BoxDecoration(
              color: AppTheme.surfaceSoft,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AppTheme.border),
            ),
            child: Icon(
              icon,
              size: 16,
              color: AppTheme.primaryDark,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: valueColor,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StateMessageView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonText;
  final Future<void> Function() onPressed;

  const _StateMessageView({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppTheme.border),
            boxShadow: AppTheme.softShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 30,
                  color: AppTheme.primaryDark,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onPressed,
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Text(
                  buttonText,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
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

class _OrderCardSkeleton extends StatelessWidget {
  const _OrderCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.35, end: 0.75),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOut,
      builder: (context, value, _) {
        return Container(
          height: 142,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(value),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.border),
          ),
        );
      },
    );
  }
}

Map<String, dynamic> _mergePreferExisting(
  Map<String, dynamic> existing,
  Map<String, dynamic> incoming,
) {
  final merged = Map<String, dynamic>.from(existing);

  for (final entry in incoming.entries) {
    final currentValue = merged[entry.key];
    final nextValue = entry.value;

    if (_sanitizeResolvedValue(currentValue).isEmpty &&
        _sanitizeResolvedValue(nextValue).isNotEmpty) {
      merged[entry.key] = nextValue;
      continue;
    }

    if (currentValue == null && nextValue != null) {
      merged[entry.key] = nextValue;
      continue;
    }

    if (currentValue is num &&
        currentValue == 0 &&
        nextValue is num &&
        nextValue != 0) {
      merged[entry.key] = nextValue;
      continue;
    }
  }

  return merged;
}

String _safeString(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  final text = value.toString().trim();
  return text.isEmpty ? fallback : text;
}

double _safeDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? 0;
}

int _safeInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString()) ?? 0;
}

DateTime _safeDate(dynamic value) {
  if (value == null) return DateTime.now();
  if (value is DateTime) return value.toLocal();
  return (DateTime.tryParse(value.toString()) ?? DateTime.now()).toLocal();
}

String _formatMoney(double value) {
  final whole = value.round().toString();
  final buffer = StringBuffer();

  for (int i = 0; i < whole.length; i++) {
    final reverseIndex = whole.length - i;
    buffer.write(whole[i]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }

  return buffer.toString();
}

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  final y = local.year.toString();
  final h = (local.hour % 12 == 0 ? 12 : local.hour % 12)
      .toString()
      .padLeft(2, '0');
  final min = local.minute.toString().padLeft(2, '0');
  final suffix = local.hour >= 12 ? 'م' : 'ص';
  return '$y/$m/$d • $h:$min $suffix';
}

bool _isMissingLikeText(dynamic value) {
  final text = (value ?? '').toString().trim();
  if (text.isEmpty) return true;

  final normalized = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  return normalized == 'null' ||
      normalized == 'undefined' ||
      normalized == 'n/a' ||
      normalized == 'na' ||
      normalized == '-' ||
      normalized == '--' ||
      normalized == 'غير محدد' ||
      normalized == 'غير معروف' ||
      normalized == 'بدون بيانات' ||
      normalized == 'بدون اسم';
}

String _sanitizeResolvedValue(dynamic value) {
  if (_isMissingLikeText(value)) return '';
  return (value ?? '').toString().trim();
}

String _normalizeLooseTextValue(String value) {
  return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}

String _normalizeTextKey(dynamic value) {
  return _sanitizeResolvedValue(value).toLowerCase();
}

String _normalizeIdKey(dynamic value) {
  return _sanitizeResolvedValue(value).toLowerCase();
}

String _normalizePhoneKey(dynamic value) {
  final raw = _sanitizeResolvedValue(value);
  if (raw.isEmpty) return '';

  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';

  if (digits.startsWith('964') && digits.length > 3) {
    return digits.substring(3);
  }
  if (digits.startsWith('0') && digits.length > 1) {
    return digits.substring(1);
  }

  return digits;
}

String _normalizeUsernameKey(dynamic value) {
  var s = _sanitizeResolvedValue(value).toLowerCase();
  if (s.isEmpty) return '';

  if (s.startsWith('http://')) {
    s = s.substring(7);
  }
  if (s.startsWith('https://')) {
    s = s.substring(8);
  }
  if (s.startsWith('www.')) {
    s = s.substring(4);
  }
  if (s.contains('?')) {
    s = s.split('?').first.trim();
  }
  if (s.contains('#')) {
    s = s.split('#').first.trim();
  }
  if (s.contains('/')) {
    final parts = s.split('/').where((e) => e.trim().isNotEmpty).toList();
    if (parts.isNotEmpty) {
      s = parts.last.trim();
    }
  }
  if (s.startsWith('@')) {
    s = s.substring(1);
  }

  return s.trim();
}

String _firstNonEmptyValue(Iterable<Object?> values) {
  for (final value in values) {
    final text = _sanitizeResolvedValue(value);
    if (text.isNotEmpty) return text;
  }
  return '';
}

String _firstResolvedValueByKeys(
  Set<String> lookupKeys,
  List<Map<String, String>> sources,
) {
  for (final key in lookupKeys) {
    if (key.trim().isEmpty) continue;
    for (final source in sources) {
      final value = _sanitizeResolvedValue(source[key]);
      if (value.isNotEmpty) return value;
    }
  }
  return '';
}

bool _isSameLooseValue(dynamic a, dynamic b) {
  final aText = (a ?? '').toString().trim();
  final bText = (b ?? '').toString().trim();

  if (aText.isEmpty || bText.isEmpty) return false;

  if (_normalizeTextKey(aText) == _normalizeTextKey(bText)) {
    return true;
  }

  final aUsername = _normalizeUsernameKey(aText);
  final bUsername = _normalizeUsernameKey(bText);
  if (aUsername.isNotEmpty && aUsername == bUsername) {
    return true;
  }

  final aPhone = _normalizePhoneKey(aText);
  final bPhone = _normalizePhoneKey(bText);
  if (aPhone.isNotEmpty && aPhone == bPhone) {
    return true;
  }

  return false;
}

String _preferUsernameOverPage({
  required String usernameOrLink,
  required String pageName,
  required String sourcePageRaw,
}) {
  final raw = usernameOrLink.trim();
  if (raw.isEmpty) return '';

  if (_isSameLooseValue(raw, pageName) || _isSameLooseValue(raw, sourcePageRaw)) {
    return '';
  }

  return raw;
}

String _composeProfileName(Map<String, dynamic> map) {
  final parts = <String>[
    _sanitizeResolvedValue(map['first_name']),
    _sanitizeResolvedValue(map['second_name']),
    _sanitizeResolvedValue(map['third_name']),
    _sanitizeResolvedValue(map['last_name']),
    _sanitizeResolvedValue(map['middle_name']),
    _sanitizeResolvedValue(map['fourth_name']),
  ].where((e) => e.isNotEmpty).toList();

  final unique = <String>[];
  for (final part in parts) {
    if (!unique.contains(part)) {
      unique.add(part);
    }
  }

  return unique.join(' ').trim();
}

String _profileDisplayName(Map<String, dynamic> map) {
  return _firstNonEmptyValue([
    _composeProfileName(map),
    map['display_name'],
    map['displayName'],
    map['full_name'],
    map['fullName'],
    map['name'],
    map['account_full_name'],
    map['accountFullName'],
    map['username'],
    map['user_name'],
    map['userName'],
    map['phone'],
    map['mobile'],
    map['email'],
  ]);
}

String _pickPreferredOrderTextValue(
  Map<String, dynamic> map, {
  required List<String> keys,
  List<Object?> blockedValues = const <Object?>[],
}) {
  final blocked = blockedValues
      .map(_sanitizeResolvedValue)
      .where((value) => value.isNotEmpty)
      .toList();

  for (final key in keys) {
    final value = _sanitizeResolvedValue(map[key]);
    if (value.isEmpty) continue;

    final blockedMatch = blocked.any(
      (blockedValue) =>
          _normalizeLooseTextValue(value) ==
          _normalizeLooseTextValue(blockedValue),
    );
    if (blockedMatch) continue;

    return value;
  }

  return '';
}

String _resolveOrderNotes(
  Map<String, dynamic> map, {
  required String pageName,
  required String sourcePageRaw,
  required String pageUsernameOrLinkRaw,
}) {
  return _pickPreferredOrderTextValue(
    map,
    keys: const [
      'notes',
      'customer_notes',
      'customer_note',
      'order_notes',
      'order_note',
      'delivery_notes',
      'delivery_note',
      'manual_note',
      'manual_notes',
      'note',
      'notes_text',
      'comment',
      'customer_comment',
    ],
    blockedValues: [
      pageName,
      sourcePageRaw,
      pageUsernameOrLinkRaw,
      map['source_page_name'],
      map['source_page_title'],
      map['source_page_handle'],
    ],
  );
}

bool _looksLikePersonalName(String value) {
  final text = value.trim();
  if (text.isEmpty) return false;
  if (text.length < 6) return false;
  if (text.contains('http://') ||
      text.contains('https://') ||
      text.contains('www.') ||
      text.contains('@') ||
      text.contains('/') ||
      text.contains('_')) {
    return false;
  }

  final digitCount = RegExp(r'\d').allMatches(text).length;
  if (digitCount >= 5) return false;

  final words = text
      .split(RegExp(r'\s+'))
      .where((e) => e.trim().isNotEmpty)
      .toList();

  if (words.length < 2) return false;

  final arabicOrLetters = RegExp(r'[A-Za-z\u0600-\u06FF]');
  return arabicOrLetters.hasMatch(text);
}

String _buildUserOrderGroupKey({
  required String sourcePageIdKey,
  required String matchedPageIdKey,
  required String ownerProfileIdKey,
  required String pageUserIdKey,
  required String pageUsernameKey,
  required String sourcePageUsernameKey,
  required String pagePhoneKey,
  required String sourcePagePhoneKey,
  required String pageName,
  required String ownerDisplayName,
}) {
  if (sourcePageIdKey.isNotEmpty) return 'source_page:$sourcePageIdKey';
  if (matchedPageIdKey.isNotEmpty) return 'page:$matchedPageIdKey';
  if (ownerProfileIdKey.isNotEmpty) return 'owner_profile:$ownerProfileIdKey';
  if (pageUserIdKey.isNotEmpty) return 'page_user:$pageUserIdKey';
  if (pageUsernameKey.isNotEmpty) return 'username:$pageUsernameKey';
  if (sourcePageUsernameKey.isNotEmpty) {
    return 'source_username:$sourcePageUsernameKey';
  }
  if (pagePhoneKey.isNotEmpty) return 'phone:$pagePhoneKey';
  if (sourcePagePhoneKey.isNotEmpty) return 'source_phone:$sourcePagePhoneKey';

  final pageNameKey = _normalizeTextKey(pageName);
  if (pageNameKey.isNotEmpty) return 'page_name:$pageNameKey';

  final ownerNameKey = _normalizeTextKey(ownerDisplayName);
  if (ownerNameKey.isNotEmpty) return 'owner_name:$ownerNameKey';

  return 'unknown';
}

List<Map<String, dynamic>> _sortOrdersByCreatedAtAsc(
  List<Map<String, dynamic>> preparedOrders,
) {
  final sorted = List<Map<String, dynamic>>.from(preparedOrders)
    ..sort((a, b) {
      final aDate = DateTime.tryParse(_safeString(a['created_at']));
      final bDate = DateTime.tryParse(_safeString(b['created_at']));

      if (aDate != null && bDate != null) {
        final dateCompare = aDate.compareTo(bDate);
        if (dateCompare != 0) return dateCompare;
      } else if (aDate != null) {
        return -1;
      } else if (bDate != null) {
        return 1;
      }

      return _safeString(a['id']).compareTo(_safeString(b['id']));
    });

  return sorted;
}

Map<String, int> _buildAppOrderNumberByOrderId(
  List<Map<String, dynamic>> preparedOrders,
) {
  final sorted = _sortOrdersByCreatedAtAsc(preparedOrders);
  final result = <String, int>{};

  for (var index = 0; index < sorted.length; index++) {
    final order = sorted[index];
    final orderId = _safeString(order['id']);
    if (orderId.isEmpty) continue;
    result[orderId] = index + 1;
  }

  return result;
}

Map<String, int> _buildUserOrderNumberByOrderId(
  List<Map<String, dynamic>> preparedOrders,
) {
  final sorted = _sortOrdersByCreatedAtAsc(preparedOrders);
  final countsByGroup = <String, int>{};
  final result = <String, int>{};

  for (final order in sorted) {
    final orderId = _safeString(order['id']);
    if (orderId.isEmpty) continue;

    final groupKey = _safeString(order['_user_order_group_key']);
    final safeGroupKey = groupKey.isEmpty ? 'order:$orderId' : groupKey;
    final nextNumber = (countsByGroup[safeGroupKey] ?? 0) + 1;

    countsByGroup[safeGroupKey] = nextNumber;
    result[orderId] = nextNumber;
  }

  return result;
}

