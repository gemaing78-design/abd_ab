import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';

class ProfileStatsPage extends StatefulWidget {
  const ProfileStatsPage({super.key});

  @override
  State<ProfileStatsPage> createState() => _ProfileStatsPageState();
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
    final idKey = _normalizeIdKey(value);
    if (idKey.isNotEmpty && ids.contains(idKey)) return true;

    final usernameKey = _normalizeUsernameKey(value);
    if (usernameKey.isNotEmpty && usernames.contains(usernameKey)) return true;

    final phoneKey = _normalizePhoneKey(value);
    if (phoneKey.isNotEmpty && phones.contains(phoneKey)) return true;

    final textKey = _normalizeTextKey(value);
    if (textKey.isNotEmpty && texts.contains(textKey)) return true;

    return false;
  }
}


class _EmployeeStatsAccess {
  final bool isEmployee;
  final bool canViewStats;
  final String ownerUserId;
  final String employeeName;

  const _EmployeeStatsAccess({
    required this.isEmployee,
    required this.canViewStats,
    required this.ownerUserId,
    required this.employeeName,
  });

  factory _EmployeeStatsAccess.owner() {
    return const _EmployeeStatsAccess(
      isEmployee: false,
      canViewStats: true,
      ownerUserId: '',
      employeeName: '',
    );
  }
}

class _ProfileStatsPageState extends State<ProfileStatsPage> {
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isCheckingAccess = true;
  bool _isEmployeeSession = false;
  bool _canViewStats = true;
  String? _effectiveOwnerUserId;
  String _employeeDisplayName = '';
  String? _error;
  _ProfileStatsSnapshot _snapshot = _ProfileStatsSnapshot.empty();

  @override
  void initState() {
    super.initState();
    _loadStats();
  }


  Future<_EmployeeStatsAccess> _resolveEmployeeStatsAccess(User currentUser) async {
    final metadata = currentUser.userMetadata ?? <String, dynamic>{};

    bool? metaCanViewStats;
    final metaCanViewStatsRaw = metadata['can_view_stats'] ?? metadata['canViewStats'];
    if (metaCanViewStatsRaw != null) {
      metaCanViewStats = _boolFromAny(metaCanViewStatsRaw);
    }

    final metaIsEmployee = _boolFromAny(metadata['is_employee']) ||
        _boolFromAny(metadata['isEmployee']) ||
        _safeString(metadata['role']).trim().toLowerCase() == 'employee' ||
        _safeString(metadata['account_type']).trim().toLowerCase() == 'employee';

    final metaOwnerUserId = _firstNonEmptyValue([
      metadata['owner_user_id'],
      metadata['ownerUserId'],
      metadata['account_owner_user_id'],
      metadata['accountOwnerUserId'],
      metadata['parent_user_id'],
      metadata['parentUserId'],
    ]);

    final metaEmployeeName = _firstNonEmptyValue([
      metadata['employee_full_name'],
      metadata['employeeFullName'],
      metadata['full_name'],
      metadata['fullName'],
      metadata['name'],
    ]);

    if (metaIsEmployee || metaOwnerUserId.isNotEmpty || metaCanViewStats != null) {
      return _EmployeeStatsAccess(
        isEmployee: true,
        canViewStats: metaCanViewStats ?? false,
        ownerUserId: metaOwnerUserId,
        employeeName: metaEmployeeName,
      );
    }

    final normalizedPhones = _buildPhoneCandidates(<String>[
      _safeString(currentUser.phone),
      _safeString(metadata['phone']),
      _safeString(metadata['phone_number']),
      _safeString(metadata['phoneNumber']),
    ]);

    if (normalizedPhones.isEmpty) {
      return _EmployeeStatsAccess.owner();
    }

    try {
      final response = await supabase
          .from('account_employees')
          .select('owner_user_id, employee_full_name, can_view_stats, is_active, phone')
          .eq('is_active', true)
          .order('created_at', ascending: false);

      final rows = (response as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);

      for (final row in rows) {
        final rowPhone = _normalizePhoneKey(row['phone']);
        if (rowPhone.isEmpty || !normalizedPhones.contains(rowPhone)) continue;

        return _EmployeeStatsAccess(
          isEmployee: true,
          canViewStats: _boolFromAny(row['can_view_stats']),
          ownerUserId: _safeString(row['owner_user_id']),
          employeeName: _firstNonEmptyValue([
            row['employee_full_name'],
            row['full_name'],
            row['name'],
          ]),
        );
      }
    } catch (_) {}

    return _EmployeeStatsAccess.owner();
  }

  Set<String> _buildPhoneCandidates(Iterable<String> values) {
    final result = <String>{};
    for (final raw in values) {
      final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isEmpty) continue;
      result.add(digits);
      final normalized = _normalizePhoneKey(digits);
      if (normalized.isNotEmpty) {
        result.add(normalized);
        if (normalized.length == 10) {
          result.add('0$normalized');
          result.add('964$normalized');
        }
      }
      if (digits.startsWith('964') && digits.length > 3) {
        result.add(digits.substring(3));
        result.add('0${digits.substring(3)}');
      }
      if (digits.startsWith('0') && digits.length > 1) {
        result.add(digits.substring(1));
        result.add('964${digits.substring(1)}');
      }
    }
    result.remove('');
    return result;
  }


  String _effectiveOwnerIdFor(
    User currentUser, {
    String? forcedOwnerUserId,
  }) {
    final forced = _safeString(forcedOwnerUserId).trim();
    if (forced.isNotEmpty) return forced;
    return currentUser.id.trim();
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
        .map(_postgrestSafeValue)
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);

    for (var i = 0; i < cleanValues.length; i += size) {
      final end = i + size > cleanValues.length ? cleanValues.length : i + size;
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

    final list = unique.values.toList(growable: false);
    list.sort((a, b) {
      final aDate = DateTime.tryParse(_safeString(a['created_at'])) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = DateTime.tryParse(_safeString(b['created_at'])) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return list;
  }

  Future<List<Map<String, dynamic>>> _loadRowsByColumn({
    required String table,
    required String column,
    required String value,
    String? orderColumn,
  }) async {
    final safeValue = _postgrestSafeValue(value);
    if (safeValue.isEmpty) return const <Map<String, dynamic>>[];

    try {
      var query = supabase.from(table).select().eq(column, safeValue);
      final response = orderColumn == null
          ? await query
          : await query.order(orderColumn, ascending: false);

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
  }) async {
    final rows = <Map<String, dynamic>>[];

    for (final chunk in _chunkStringList(values)) {
      if (chunk.isEmpty) continue;
      try {
        var query = supabase.from(table).select().inFilter(column, chunk);
        final response = orderColumn == null
            ? await query
            : await query.order(orderColumn, ascending: false);

        rows.addAll(
          (response as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
      } catch (_) {}
    }

    return _dedupeRowsById(rows);
  }

  bool _orderBelongsToStrictScope(
    Map<String, dynamic> row, {
    required String ownerId,
    Set<String> ownedPageIds = const <String>{},
  }) {
    final ownerKey = _normalizeIdKey(ownerId);
    if (ownerKey.isEmpty) return false;

    final directCandidates = <Object?>[
      row['account_user_id'],
      row['accountUserId'],
      row['created_by_user_id'],
      row['createdByUserId'],
      row['user_id'],
      row['userId'],
      row['owner_user_id'],
      row['ownerUserId'],
    ];

    for (final candidate in directCandidates) {
      if (_normalizeIdKey(candidate) == ownerKey) return true;
    }

    final sourcePageId = _normalizeIdKey(row['source_page_id']);
    return sourcePageId.isNotEmpty && ownedPageIds.contains(sourcePageId);
  }

  Future<void> _loadStats({bool isRefresh = false}) async {
    final currentUser = supabase.auth.currentUser;

    if (currentUser == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
        _isCheckingAccess = false;
        _isEmployeeSession = false;
        _canViewStats = true;
        _effectiveOwnerUserId = null;
        _employeeDisplayName = '';
        _error = 'المستخدم غير مسجل دخول حالياً.';
        _snapshot = _ProfileStatsSnapshot.empty();
      });
      return;
    }

    try {
      if (mounted) {
        setState(() {
          if (isRefresh) {
            _isRefreshing = true;
          } else {
            _isLoading = true;
          }
          _error = null;
        });
      }

      final access = await _resolveEmployeeStatsAccess(currentUser);
      final effectiveOwnerUserId = access.ownerUserId.trim().isEmpty
          ? currentUser.id
          : access.ownerUserId.trim();

      if (!mounted) return;
      setState(() {
        _isCheckingAccess = false;
        _isEmployeeSession = access.isEmployee;
        _canViewStats = access.canViewStats;
        _effectiveOwnerUserId = effectiveOwnerUserId;
        _employeeDisplayName = access.employeeName;
      });

      if (access.isEmployee && !access.canViewStats) {
        if (!mounted) return;
        setState(() {
          _snapshot = _ProfileStatsSnapshot.empty();
          _isLoading = false;
          _isRefreshing = false;
          _error = null;
        });
        return;
      }

      final ownedPages = await _loadOwnedPages(
        currentUser,
        forcedOwnerUserId: effectiveOwnerUserId,
      );
      final mergedRows = <Map<String, dynamic>>[];
      String? lastError;

      if (!access.isEmployee || effectiveOwnerUserId == currentUser.id) {
        try {
          mergedRows.addAll(await _loadOrdersFromRpc(
            currentUser: currentUser,
            ownedPages: ownedPages,
            forcedOwnerUserId: effectiveOwnerUserId,
          ));
        } on PostgrestException catch (e) {
          lastError = e.message;
        } catch (e) {
          lastError = e.toString();
        }
      }

      try {
        mergedRows.addAll(
          await _loadOrdersFromFallback(
            currentUser,
            ownedPages: ownedPages,
            forcedOwnerUserId: effectiveOwnerUserId,
          ),
        );
      } catch (e) {
        lastError ??= e.toString();
      }

      final deduped = <String, Map<String, dynamic>>{};
      for (final row in mergedRows) {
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

      List<Map<String, dynamic>> preparedRows =
          deduped.values.toList(growable: false);
      if (preparedRows.isNotEmpty) {
        try {
          preparedRows = await _prepareOrdersForStats(preparedRows);
        } catch (e) {
          lastError ??= e.toString();
        }
      }

      final resolvedPageNames = _collectPageNames(
        ownedPages: ownedPages,
        preparedOrders: preparedRows,
      );
      final resolvedPagesCount = _collectPagesCount(
        ownedPages: ownedPages,
        preparedOrders: preparedRows,
      );

      final snapshot = _ProfileStatsSnapshot.fromOrders(
        preparedRows,
        pageNames: resolvedPageNames,
        pagesCount: resolvedPagesCount,
      );

      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _isLoading = false;
        _isRefreshing = false;
        _error = preparedRows.isEmpty ? lastError : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'فشل تحميل الإحصائيات: $e';
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Future<List<Map<String, dynamic>>> _loadOrdersFromRpc({
    required User currentUser,
    required List<_OwnedPageInfo> ownedPages,
    String? forcedOwnerUserId,
  }) async {
    final ownerId = _effectiveOwnerIdFor(
      currentUser,
      forcedOwnerUserId: forcedOwnerUserId,
    );
    final ownedPageIds = ownedPages
        .map((e) => _normalizeIdKey(e.id))
        .where((e) => e.isNotEmpty)
        .toSet();

    final response = await supabase.rpc('get_my_mobile_orders');
    final rows = (response as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where(
          (row) => _orderBelongsToStrictScope(
            row,
            ownerId: ownerId,
            ownedPageIds: ownedPageIds,
          ),
        )
        .map(_normalizeFallbackOrderRow)
        .toList(growable: false);

    return _dedupeRowsById(rows);
  }

  Future<List<Map<String, dynamic>>> _loadOrdersFromFallback(
    User currentUser, {
    required List<_OwnedPageInfo> ownedPages,
    String? forcedOwnerUserId,
  }) async {
    final ownerId = _effectiveOwnerIdFor(
      currentUser,
      forcedOwnerUserId: forcedOwnerUserId,
    );
    if (ownerId.isEmpty) return const <Map<String, dynamic>>[];

    final ownedPageIds = ownedPages
        .map((e) => _normalizeIdKey(e.id))
        .where((e) => e.isNotEmpty)
        .toSet();

    final rows = <Map<String, dynamic>>[];
    for (final column in const <String>[
      'account_user_id',
      'created_by_user_id',
      'user_id',
      'owner_user_id',
    ]) {
      rows.addAll(
        await _loadRowsByColumn(
          table: 'customer_orders',
          column: column,
          value: ownerId,
          orderColumn: 'created_at',
        ),
      );
    }

    if (ownedPageIds.isNotEmpty) {
      rows.addAll(
        await _loadRowsByIdChunks(
          table: 'customer_orders',
          column: 'source_page_id',
          values: ownedPageIds,
          orderColumn: 'created_at',
        ),
      );
    }

    return _dedupeRowsById(rows)
        .where(
          (row) => _orderBelongsToStrictScope(
            row,
            ownerId: ownerId,
            ownedPageIds: ownedPageIds,
          ),
        )
        .map(_normalizeFallbackOrderRow)
        .toList(growable: false);
  }

  Future<List<_OwnedPageInfo>> _loadOwnedPages(
    User currentUser, {
    String? forcedOwnerUserId,
  }) async {
    final ownerId = _effectiveOwnerIdFor(
      currentUser,
      forcedOwnerUserId: forcedOwnerUserId,
    );
    if (ownerId.isEmpty) return const <_OwnedPageInfo>[];

    final rows = <Map<String, dynamic>>[];
    for (final column in const <String>[
      'owner_user_id',
      'owner_profile_id',
      'account_user_id',
      'user_id',
      'profile_id',
      'created_by_user_id',
    ]) {
      rows.addAll(
        await _loadRowsByColumn(
          table: 'stors_pages',
          column: column,
          value: ownerId,
          orderColumn: 'created_at',
        ),
      );
    }

    final userKeys = _buildCurrentUserKeys(
      currentUser,
      forcedOwnerUserId: ownerId,
    );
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

      pages.add(
        _OwnedPageInfo(
          id: id,
          title: title,
          usernameKey: _normalizeUsernameKey(
            _firstNonEmptyValue([
              row['username_or_link'],
              row['usernameOrLink'],
              row['page_handle'],
              row['pageHandle'],
              row['username'],
              row['link'],
              row['url'],
            ]),
          ),
          phoneKey: _normalizePhoneKey(
            _firstNonEmptyValue([
              row['phone'],
              row['owner_phone'],
              row['ownerPhone'],
              row['account_phone'],
              row['mobile'],
              row['username_or_link'],
              row['usernameOrLink'],
            ]),
          ),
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

  Future<List<Map<String, dynamic>>> _prepareOrdersForStats(
    List<Map<String, dynamic>> rawRows,
  ) async {
    if (rawRows.isEmpty) return const <Map<String, dynamic>>[];

    return rawRows.map((e) {
      final patched = Map<String, dynamic>.from(e);

      final rawStatus = _firstNonEmptyValue([
        patched['status'],
        patched['raw_status'],
      ]);
      final normalizedStatus = _normalizeOrderStatus(rawStatus);
      patched['raw_status'] = rawStatus;
      patched['normalized_status'] = normalizedStatus;
      patched['status_label'] = _statusLabel(normalizedStatus, rawStatus);

      patched['source_page_name'] = _firstNonEmptyValue([
        patched['source_page_name'],
        patched['source_page_title'],
        patched['store_name'],
        patched['page_name'],
      ]);

      patched['notes'] = _resolveOrderNotes(
        patched,
        pageName: _safeString(patched['source_page_name']),
        sourcePageRaw: _safeString(patched['source_page_name']),
        pageUsernameOrLinkRaw: _safeString(patched['source_page_handle']),
      );

      return patched;
    }).toList(growable: false);
  }

  _UserLookupKeys _buildCurrentUserKeys(
    User currentUser, {
    String? forcedOwnerUserId,
  }) {
    final forcedId = _safeString(forcedOwnerUserId).trim();

    if (forcedId.isNotEmpty) {
      return _UserLookupKeys(
        ids: <String>{_normalizeIdKey(forcedId)}..remove(''),
        usernames: const <String>{},
        phones: const <String>{},
        texts: const <String>{},
      );
    }

    final metadata = currentUser.userMetadata ?? <String, dynamic>{};
    final rawValues = <Object?>[
      currentUser.id,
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
    ];

    return _UserLookupKeys(
      ids: rawValues.map(_normalizeIdKey).where((e) => e.isNotEmpty).toSet(),
      usernames: const <String>{},
      phones: const <String>{},
      texts: const <String>{},
    );
  }

  bool _pageBelongsToCurrentUser(
    Map<String, dynamic> row,
    _UserLookupKeys userKeys,
  ) {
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
      final idKey = _normalizeIdKey(candidate);
      if (idKey.isNotEmpty && userKeys.ids.contains(idKey)) return true;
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
      final idKey = _normalizeIdKey(candidate);
      if (idKey.isNotEmpty && userKeys.ids.contains(idKey)) return true;
    }

    final sourcePageId = _normalizeIdKey(row['source_page_id']);
    return sourcePageId.isNotEmpty && ownedPageIds.contains(sourcePageId);
  }

  Map<String, dynamic> _normalizeFallbackOrderRow(Map<String, dynamic> row) {
    final rawStatus = _safeString(row['status']);
    final normalizedStatus = _normalizeOrderStatus(rawStatus);
    return <String, dynamic>{
      ...row,
      'raw_status': rawStatus,
      'normalized_status': normalizedStatus,
      'status_label': _statusLabel(normalizedStatus, rawStatus),
    };
  }

  List<String> _collectPageNames({
    required List<_OwnedPageInfo> ownedPages,
    required List<Map<String, dynamic>> preparedOrders,
  }) {
    final seen = <String>{};
    final result = <String>[];

    void addValue(String raw) {
      final value = raw.trim();
      if (value.isEmpty) return;
      final key = value.toLowerCase();
      if (seen.add(key)) result.add(value);
    }

    for (final page in ownedPages) {
      addValue(page.title);
    }
    for (final row in preparedOrders) {
      addValue(_safeString(row['source_page_name']));
    }

    return result;
  }

  int _collectPagesCount({
    required List<_OwnedPageInfo> ownedPages,
    required List<Map<String, dynamic>> preparedOrders,
  }) {
    final unique = <String>{};

    for (final page in ownedPages) {
      final key = _normalizeIdKey(page.id).isNotEmpty
          ? _normalizeIdKey(page.id)
          : _normalizeTextKey(page.title);
      if (key.isNotEmpty) unique.add(key);
    }

    for (final row in preparedOrders) {
      final idKey = _normalizeIdKey(row['source_page_id']);
      final textKey = _normalizeTextKey(row['source_page_name']);
      if (idKey.isNotEmpty) {
        unique.add(idKey);
      } else if (textKey.isNotEmpty) {
        unique.add(textKey);
      }
    }

    return unique.length;
  }

  String _formatMoney(double value) => _formatMoneyValue(value);

  String _formatDateTime(DateTime? value) {
    if (value == null) return '—';
    return _formatDateTimeValue(value);
  }

  @override
  Widget build(BuildContext context) {
    if (_isCheckingAccess) {
      return const Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Color(0xFF0A0C10),
          body: Stack(
            children: [
              _CinematicBackground(),
              SafeArea(child: _LoadingState()),
            ],
          ),
        ),
      );
    }

    if (_isEmployeeSession && !_canViewStats) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF0A0C10),
          body: Stack(
            children: [
              const _CinematicBackground(),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TopNavBar(
                        isRefreshing: false,
                        onBack: () => Navigator.of(context).maybePop(),
                        onRefresh: () {},
                      ),
                      const SizedBox(height: 18),
                      Expanded(
                        child: Center(
                          child: _EmployeeStatsBlockedCard(
                            employeeName: _employeeDisplayName,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final snapshot = _snapshot;
    final maxFinance = [
      snapshot.pendingBalance,
      snapshot.totalBalance,
      snapshot.profits,
      1.0,
    ].reduce((a, b) => a > b ? a : b);

    final statusItems = <_StatusLineData>[
      _StatusLineData(
        label: 'قيد المراجعة',
        hint: '',
        count: snapshot.reviewingCount,
        color: const Color(0xFF60A5FA),
        icon: Icons.fact_check_rounded,
      ),
      _StatusLineData(
        label: 'تحتاج مراجعة',
        hint: '',
        count: snapshot.needsReviewCount,
        color: const Color(0xFFF59E0B),
        icon: Icons.rule_folder_rounded,
      ),
      _StatusLineData(
        label: 'قيد التجهيز',
        hint: '',
        count: snapshot.preparingCount,
        color: const Color(0xFFA78BFA),
        icon: Icons.inventory_2_rounded,
      ),
      _StatusLineData(
        label: 'جاهزة للتسليم',
        hint: '',
        count: snapshot.readyForCourierCount,
        color: const Color(0xFF14B8A6),
        icon: Icons.local_shipping_outlined,
      ),
      _StatusLineData(
        label: 'قيد التوصيل',
        hint: '',
        count: snapshot.deliveringCount,
        color: const Color(0xFF8B5CF6),
        icon: Icons.local_shipping_rounded,
      ),
      _StatusLineData(
        label: 'تم التوصيل',
        hint: '',
        count: snapshot.deliveredCount,
        color: const Color(0xFF34D399),
        icon: Icons.task_alt_rounded,
      ),
      _StatusLineData(
        label: 'راجع',
        hint: '',
        count: snapshot.returnedCount,
        color: const Color(0xFFEF4444),
        icon: Icons.assignment_return_rounded,
      ),
      _StatusLineData(
        label: 'راجع جزئي',
        hint: '',
        count: snapshot.partialReturnedCount,
        color: const Color(0xFFF97316),
        icon: Icons.assignment_returned_rounded,
      ),
      _StatusLineData(
        label: 'مرفوض',
        hint: '',
        count: snapshot.rejectedCount,
        color: const Color(0xFFFB7185),
        icon: Icons.cancel_rounded,
      ),
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0C10),
        body: Stack(
          children: [
            const _CinematicBackground(),
            SafeArea(
              child: RefreshIndicator(
                color: AppTheme.primary,
                backgroundColor: const Color(0xFF12161D),
                onRefresh: () => _loadStats(isRefresh: true),
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _TopNavBar(
                              isRefreshing: _isRefreshing,
                              onBack: () => Navigator.of(context).maybePop(),
                              onRefresh: () => _loadStats(isRefresh: true),
                            ),
                            const SizedBox(height: 18),
                            _HeroStage(
                              totalOrders: snapshot.ordersCount,
                              pagesCount: snapshot.pagesCount,
                              totalBalance: '${_formatMoney(snapshot.totalBalance)} د.ع',
                              profits: '${_formatMoney(snapshot.profits)} د.ع',
                              pending: '${_formatMoney(snapshot.pendingBalance)} د.ع',
                              updatedAt: _formatDateTime(snapshot.lastUpdated),
                            ),
                            const SizedBox(height: 18),
                            if (_isLoading)
                              const _LoadingState()
                            else if (_error != null)
                              _ErrorState(
                                message: _error!,
                                onRetry: () => _loadStats(),
                              )
                            else ...[
                              _AnalyticsStrip(
                                totalOrders: snapshot.ordersCount,
                                deliveredCount: snapshot.deliveredCount,
                                failedCount: snapshot.failedOrdersCount,
                                openOrdersCount: snapshot.openOrdersCount,
                              ),
                              const SizedBox(height: 18),
                              _SurfacePanel(
                                title: 'الملخص المالي',
                                subtitle: '',
                                child: Column(
                                  children: [
                                    _FinanceRail(
                                      label: 'الرصيد الكلي',
                                      caption: '',
                                      value: '${_formatMoney(snapshot.totalBalance)} د.ع',
                                      color: const Color(0xFF60A5FA),
                                      progress: snapshot.totalBalance / maxFinance,
                                    ),
                                    const SizedBox(height: 16),
                                    _FinanceRail(
                                      label: 'الأرباح',
                                      caption: '',
                                      value: '${_formatMoney(snapshot.profits)} د.ع',
                                      color: const Color(0xFF34D399),
                                      progress: snapshot.profits / maxFinance,
                                    ),
                                    const SizedBox(height: 16),
                                    _FinanceRail(
                                      label: 'الرصيد المعلق',
                                      caption: '',
                                      value: '${_formatMoney(snapshot.pendingBalance)} د.ع',
                                      color: const Color(0xFFF59E0B),
                                      progress: snapshot.pendingBalance / maxFinance,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                              _SurfacePanel(
                                title: 'حالات الطلبات',
                                subtitle: '',
                                child: Column(
                                  children: List.generate(statusItems.length, (index) {
                                    final item = statusItems[index];
                                    final isLast = index == statusItems.length - 1;
                                    return Padding(
                                      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
                                      child: _StatusLine(item: item, total: snapshot.ordersCount),
                                    );
                                  }),
                                ),
                              ),
                              const SizedBox(height: 18),
                              _SurfacePanel(
                                title: 'قراءة سريعة',
                                subtitle: '',
                                child: Column(
                                  children: [
                                    _InsightRow(
                                      label: 'الطلبات المفتوحة',
                                      value: '${snapshot.openOrdersCount} طلب',
                                      accent: const Color(0xFF60A5FA),
                                    ),
                                    const SizedBox(height: 12),
                                    _InsightRow(
                                      label: 'الطلبات التي دخلت الحساب',
                                      value: '${snapshot.deliveredCount} طلب',
                                      accent: const Color(0xFF34D399),
                                    ),
                                    const SizedBox(height: 12),
                                    _InsightRow(
                                      label: 'الطلبات الراجعة / المرفوضة',
                                      value: '${snapshot.failedOrdersCount} طلب',
                                      accent: const Color(0xFFFB7185),
                                    ),
                                    const SizedBox(height: 12),
                                    _InsightRow(
                                      label: 'عدد البيجات المرتبطة',
                                      value: '${snapshot.pagesCount} بيج',
                                      accent: const Color(0xFFA78BFA),
                                    ),
                                  ],
                                ),
                              ),
                              if (snapshot.pageNames.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                _SurfacePanel(
                                  title: 'البيجات المرتبطة',
                                  subtitle: '',
                                  child: Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: snapshot.pageNames
                                        .map((name) => _PageTag(label: name))
                                        .toList(growable: false),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 18),
                              const _BottomNote(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileStatsSnapshot {
  final int pagesCount;
  final int ordersCount;
  final int reviewingCount;
  final int needsReviewCount;
  final int preparingCount;
  final int readyForCourierCount;
  final int deliveringCount;
  final int deliveredCount;
  final int returnedCount;
  final int partialReturnedCount;
  final int rejectedCount;
  final double pendingBalance;
  final double totalBalance;
  final double profits;
  final List<String> pageNames;
  final DateTime? lastUpdated;

  const _ProfileStatsSnapshot({
    required this.pagesCount,
    required this.ordersCount,
    required this.reviewingCount,
    required this.needsReviewCount,
    required this.preparingCount,
    required this.readyForCourierCount,
    required this.deliveringCount,
    required this.deliveredCount,
    required this.returnedCount,
    required this.partialReturnedCount,
    required this.rejectedCount,
    required this.pendingBalance,
    required this.totalBalance,
    required this.profits,
    required this.pageNames,
    required this.lastUpdated,
  });

  factory _ProfileStatsSnapshot.empty() {
    return const _ProfileStatsSnapshot(
      pagesCount: 0,
      ordersCount: 0,
      reviewingCount: 0,
      needsReviewCount: 0,
      preparingCount: 0,
      readyForCourierCount: 0,
      deliveringCount: 0,
      deliveredCount: 0,
      returnedCount: 0,
      partialReturnedCount: 0,
      rejectedCount: 0,
      pendingBalance: 0,
      totalBalance: 0,
      profits: 0,
      pageNames: <String>[],
      lastUpdated: null,
    );
  }

  int get openOrdersCount =>
      reviewingCount + needsReviewCount + preparingCount + readyForCourierCount + deliveringCount;

  int get failedOrdersCount => rejectedCount + returnedCount + partialReturnedCount;

  factory _ProfileStatsSnapshot.fromOrders(
    List<Map<String, dynamic>> orders, {
    required List<String> pageNames,
    required int pagesCount,
  }) {
    int reviewingCount = 0;
    int needsReviewCount = 0;
    int preparingCount = 0;
    int readyForCourierCount = 0;
    int deliveringCount = 0;
    int deliveredCount = 0;
    int returnedCount = 0;
    int partialReturnedCount = 0;
    int rejectedCount = 0;

    double pendingBalance = 0;
    double totalBalance = 0;
    double profits = 0;
    DateTime? lastUpdated;

    for (final row in orders) {
      final normalized = _normalizeOrderStatus(
        _firstNonEmptyValue([row['normalized_status'], row['status']]),
      );
      final totalAmount = _safeDouble(row['total_amount']);
      final profitAmount = _safeDouble(row['profit_total']);
      final updatedAt = _firstRecentDate([
        row['updated_at'],
        row['delivered_at'],
        row['returned_at'],
        row['partial_returned_at'],
        row['assigned_to_courier_at'],
        row['ready_for_courier_at'],
        row['preparing_at'],
        row['delivering_at'],
        row['completed_at'],
        row['processed_at'],
        row['created_at'],
      ]);

      if (updatedAt != null && (lastUpdated == null || updatedAt.isAfter(lastUpdated))) {
        lastUpdated = updatedAt;
      }

      switch (normalized) {
        case 'reviewing':
          reviewingCount++;
          break;
        case 'needs_review':
          needsReviewCount++;
          break;
        case 'preparing':
          preparingCount++;
          break;
        case 'ready_for_courier':
          readyForCourierCount++;
          break;
        case 'delivering':
          deliveringCount++;
          // الرصيد المعلّق يبدأ فقط من مرحلة قيد التوصيل،
          // ولا يشمل قيد المراجعة أو التجهيز أو الجاهز للتسليم.
          pendingBalance += totalAmount;
          break;
        case 'delivered':
          deliveredCount++;
          totalBalance += totalAmount;
          profits += profitAmount;
          break;
        case 'returned':
          returnedCount++;
          break;
        case 'partial_returned':
          partialReturnedCount++;
          break;
        case 'rejected':
          rejectedCount++;
          break;
      }
    }

    return _ProfileStatsSnapshot(
      pagesCount: pagesCount,
      ordersCount: orders.length,
      reviewingCount: reviewingCount,
      needsReviewCount: needsReviewCount,
      preparingCount: preparingCount,
      readyForCourierCount: readyForCourierCount,
      deliveringCount: deliveringCount,
      deliveredCount: deliveredCount,
      returnedCount: returnedCount,
      partialReturnedCount: partialReturnedCount,
      rejectedCount: rejectedCount,
      pendingBalance: pendingBalance,
      totalBalance: totalBalance,
      profits: profits,
      pageNames: pageNames,
      lastUpdated: lastUpdated ?? DateTime.now(),
    );
  }
}

String _normalizeOrderStatus(String value) {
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
  }.contains(v)) return 'reviewing';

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
  }.contains(v)) return 'needs_review';

  if (const {
    'preparing',
    'processing',
    'packing',
    'preparation',
    'قيد التجهيز',
    'تجهيز',
    'قيد المعالجة',
    'بالتجهيز',
  }.contains(v)) return 'preparing';

  if (const {
    'ready_for_courier',
    'ready for courier',
    'ready_to_ship',
    'ready_to_delivery',
    'جاهزة للتسليم',
    'جاهز للتسليم',
  }.contains(v)) return 'ready_for_courier';

  if (const {
    'delivering',
    'shipping',
    'in_delivery',
    'in_transit',
    'out_for_delivery',
    'قيد التوصيل',
    'قيد الشحن',
    'بالشحن',
    'في الطريق',
  }.contains(v)) return 'delivering';

  if (const {
    'delivered',
    'completed',
    'done',
    'received',
    'arrived',
    'واصل',
    'تم التوصيل',
    'مكتمل',
    'تم التسليم',
  }.contains(v)) return 'delivered';

  if (const {
    'returned',
    'return',
    'returned_back',
    'راجع',
    'مرتجع',
    'تم الارجاع',
    'تم الإرجاع',
  }.contains(v)) return 'returned';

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
    'partial_delivered',
    'partially_delivered',
    'partial',
    'partial_received',
    'delivered_partial',
    'واصل جزئي',
    'تم توصيل جزئي',
    'جزئي',
  }.contains(v)) return 'partial_returned';

  if (const {
    'rejected',
    'cancelled',
    'canceled',
    'رفض',
    'مرفوض',
    'تم الرفض',
    'ملغي',
    'declined',
    'refused',
  }.contains(v)) return 'rejected';

  return v;
}

String _statusLabel(String normalizedStatus, String rawStatus) {
  switch (normalizedStatus) {
    case 'reviewing':
      return 'قيد المراجعة';
    case 'needs_review':
      return 'تحتاج مراجعة';
    case 'preparing':
      return 'قيد التجهيز';
    case 'ready_for_courier':
      return 'جاهزة للتسليم';
    case 'delivering':
      return 'قيد التوصيل';
    case 'delivered':
      return 'تم التوصيل';
    case 'returned':
      return 'راجع';
    case 'partial_returned':
      return 'راجع جزئي';
    case 'rejected':
      return 'مرفوضة';
    default:
      return rawStatus.trim().isEmpty ? 'غير محدد' : rawStatus;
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
    if (currentValue is num && currentValue == 0 && nextValue is num && nextValue != 0) {
      merged[entry.key] = nextValue;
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

bool _boolFromAny(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = _safeString(value).trim().toLowerCase();
  return text == 'true' ||
      text == '1' ||
      text == 'yes' ||
      text == 'y' ||
      text == 'active' ||
      text == 'enabled';
}

String _formatMoneyValue(double value) {
  final text = value.toStringAsFixed(0);
  final chars = text.split('').reversed.toList();
  final buffer = StringBuffer();
  for (int i = 0; i < chars.length; i++) {
    if (i != 0 && i % 3 == 0) buffer.write(',');
    buffer.write(chars[i]);
  }
  return buffer.toString().split('').reversed.join();
}

String _formatDateTimeValue(DateTime value) {
  final local = value.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  int hour = local.hour;
  final minute = local.minute.toString().padLeft(2, '0');
  final suffix = hour >= 12 ? 'م' : 'ص';
  hour = hour % 12;
  if (hour == 0) hour = 12;
  return '$y/$m/$d • ${hour.toString().padLeft(2, '0')}:$minute $suffix';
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

String _normalizeTextKey(dynamic value) => _sanitizeResolvedValue(value).toLowerCase();
String _normalizeIdKey(dynamic value) => _sanitizeResolvedValue(value).toLowerCase();

String _normalizePhoneKey(dynamic value) {
  final raw = _sanitizeResolvedValue(value);
  if (raw.isEmpty) return '';
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';
  if (digits.startsWith('964') && digits.length > 3) return digits.substring(3);
  if (digits.startsWith('0') && digits.length > 1) return digits.substring(1);
  return digits;
}

String _normalizeUsernameKey(dynamic value) {
  var s = _sanitizeResolvedValue(value).toLowerCase();
  if (s.isEmpty) return '';
  if (s.startsWith('http://')) s = s.substring(7);
  if (s.startsWith('https://')) s = s.substring(8);
  if (s.startsWith('www.')) s = s.substring(4);
  if (s.contains('?')) s = s.split('?').first.trim();
  if (s.contains('#')) s = s.split('#').first.trim();
  if (s.contains('/')) {
    final parts = s.split('/').where((e) => e.trim().isNotEmpty).toList();
    if (parts.isNotEmpty) s = parts.last.trim();
  }
  if (s.startsWith('@')) s = s.substring(1);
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
  if (_normalizeTextKey(aText) == _normalizeTextKey(bText)) return true;
  final aUsername = _normalizeUsernameKey(aText);
  final bUsername = _normalizeUsernameKey(bText);
  if (aUsername.isNotEmpty && aUsername == bUsername) return true;
  final aPhone = _normalizePhoneKey(aText);
  final bPhone = _normalizePhoneKey(bText);
  if (aPhone.isNotEmpty && aPhone == bPhone) return true;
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
    if (!unique.contains(part)) unique.add(part);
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
      (blockedValue) => _normalizeLooseTextValue(value) == _normalizeLooseTextValue(blockedValue),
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

DateTime? _firstRecentDate(Iterable<Object?> values) {
  for (final value in values) {
    if (value == null) continue;
    final parsed = DateTime.tryParse(value.toString());
    if (parsed != null) return parsed.toLocal();
  }
  return null;
}

class _CinematicBackground extends StatelessWidget {
  const _CinematicBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(color: const Color(0xFF0A0C10)),
        Positioned(
          top: -140,
          right: -90,
          child: Container(
            width: 280,
            height: 280,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0xFF2E5BFF), Color(0x002E5BFF)],
              ),
            ),
          ),
        ),
        Positioned(
          top: 180,
          left: -120,
          child: Container(
            width: 260,
            height: 260,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0xFF7C3AED), Color(0x007C3AED)],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -120,
          right: -80,
          child: Container(
            width: 260,
            height: 260,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0xFF0EA5E9), Color(0x000EA5E9)],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TopNavBar extends StatelessWidget {
  final bool isRefreshing;
  final VoidCallback onBack;
  final VoidCallback onRefresh;

  const _TopNavBar({
    required this.isRefreshing,
    required this.onBack,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _NeoIconButton(icon: Icons.arrow_back_rounded, onTap: onBack),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'إحصائيات الحساب',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _NeoIconButton(
          icon: isRefreshing ? Icons.hourglass_top_rounded : Icons.refresh_rounded,
          onTap: onRefresh,
        ),
      ],
    );
  }
}

class _NeoIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _NeoIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: const Color(0xFF10141B),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Icon(icon, color: Colors.white, size: 21),
      ),
    );
  }
}

class _HeroStage extends StatelessWidget {
  final int totalOrders;
  final int pagesCount;
  final String totalBalance;
  final String profits;
  final String pending;
  final String updatedAt;

  const _HeroStage({
    required this.totalOrders,
    required this.pagesCount,
    required this.totalBalance,
    required this.profits,
    required this.pending,
    required this.updatedAt,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF111827), Color(0xFF0B1220)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.28),
            blurRadius: 34,
            offset: const Offset(0, 22),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: RichText(
                  text: const TextSpan(
                    children: [
                      TextSpan(
                        text: 'Analytics',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.7,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _TopPill(icon: Icons.storefront_rounded, label: '$pagesCount بيج'),
                  const SizedBox(height: 8),
                  _TopPill(icon: Icons.receipt_long_rounded, label: '$totalOrders طلب'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: _MainFigure(label: 'الرصيد الكلي', value: totalBalance)),
              Container(
                width: 1,
                height: 54,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                color: Colors.white.withOpacity(0.08),
              ),
              Expanded(child: _MainFigure(label: 'الأرباح', value: profits)),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withOpacity(0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.hourglass_top_rounded,
                    color: Color(0xFFFBBF24),
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'الرصيد المعلق',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  pending,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'آخر تحديث • $updatedAt',
              style: const TextStyle(
                color: Color(0xFF7E8A9A),
                fontSize: 11.8,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _TopPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 15),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.8,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _MainFigure extends StatelessWidget {
  final String label;
  final String value;

  const _MainFigure({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 12.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _AnalyticsStrip extends StatelessWidget {
  final int totalOrders;
  final int deliveredCount;
  final int failedCount;
  final int openOrdersCount;

  const _AnalyticsStrip({
    required this.totalOrders,
    required this.deliveredCount,
    required this.failedCount,
    required this.openOrdersCount,
  });

  @override
  Widget build(BuildContext context) {
    final successRate = totalOrders <= 0 ? 0.0 : deliveredCount / totalOrders;
    final rejectRate = totalOrders <= 0 ? 0.0 : failedCount / totalOrders;
    final waitingRate = totalOrders <= 0 ? 0.0 : openOrdersCount / totalOrders;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F131A),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _MiniRate(
              title: 'معدل الإنجاز',
              percent: successRate,
              color: const Color(0xFF34D399),
            ),
          ),
          Container(width: 1, height: 40, color: Colors.white.withOpacity(0.06)),
          Expanded(
            child: _MiniRate(
              title: 'معدل الإرجاع',
              percent: rejectRate,
              color: const Color(0xFFFB7185),
            ),
          ),
          Container(width: 1, height: 40, color: Colors.white.withOpacity(0.06)),
          Expanded(
            child: _MiniRate(
              title: 'المعلّق الآن',
              percent: waitingRate,
              color: const Color(0xFF60A5FA),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniRate extends StatelessWidget {
  final String title;
  final double percent;
  final Color color;

  const _MiniRate({required this.title, required this.percent, required this.color});

  @override
  Widget build(BuildContext context) {
    final safePercent = percent.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        children: [
          Text(
            '${(safePercent * 100).toStringAsFixed(0)}%',
            style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SurfacePanel extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget child;

  const _SurfacePanel({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: const Color(0xFF0F131A).withOpacity(0.92),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (subtitle.trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              subtitle,
              style: const TextStyle(
                color: Color(0xFF8A93A3),
                fontSize: 12.2,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
          ] else
            const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _FinanceRail extends StatelessWidget {
  final String label;
  final String caption;
  final String value;
  final Color color;
  final double progress;

  const _FinanceRail({
    required this.label,
    required this.caption,
    required this.value,
    required this.color,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final safeProgress = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _GlowDot(color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.4,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (caption.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      caption,
                      style: const TextStyle(
                        color: Color(0xFF8A93A3),
                        fontSize: 11.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15.4,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: safeProgress,
            minHeight: 8,
            backgroundColor: Colors.white.withOpacity(0.06),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _StatusLineData {
  final String label;
  final String hint;
  final int count;
  final Color color;
  final IconData icon;

  const _StatusLineData({
    required this.label,
    required this.hint,
    required this.count,
    required this.color,
    required this.icon,
  });
}

class _StatusLine extends StatelessWidget {
  final _StatusLineData item;
  final int total;

  const _StatusLine({required this.item, required this.total});

  @override
  Widget build(BuildContext context) {
    final ratio = total <= 0 ? 0.0 : (item.count / total).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withOpacity(0.06), width: 0.8),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: item.color.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(item.icon, color: item.color, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (item.hint.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.hint,
                        style: const TextStyle(
                          color: Color(0xFF8A93A3),
                          fontSize: 11.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                item.count.toString(),
                style: TextStyle(color: item.color, fontSize: 22, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    backgroundColor: Colors.white.withOpacity(0.06),
                    valueColor: AlwaysStoppedAnimation<Color>(item.color),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${(ratio * 100).toStringAsFixed(0)}%',
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 11.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GlowDot extends StatelessWidget {
  final Color color;

  const _GlowDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.65),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}

class _InsightRow extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _InsightRow({required this.label, required this.value, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _GlowDot(color: accent),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFFD0D5DD),
              fontSize: 13.4,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(color: accent, fontSize: 13.6, fontWeight: FontWeight.w900),
        ),
      ],
    );
  }
}

class _PageTag extends StatelessWidget {
  final String label;

  const _PageTag({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.07)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12.3,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}


class _EmployeeStatsBlockedCard extends StatelessWidget {
  final String employeeName;

  const _EmployeeStatsBlockedCard({
    required this.employeeName,
  });

  @override
  Widget build(BuildContext context) {
    final name = employeeName.trim().isEmpty ? 'هذا الحساب' : employeeName.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      decoration: BoxDecoration(
        color: const Color(0xFF10141B),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.26),
            blurRadius: 26,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withOpacity(0.14),
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Icon(
              Icons.lock_outline_rounded,
              size: 40,
              color: Color(0xFFFB7185),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'الوصول إلى الإحصائيات غير متاح',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '$name مسجل كموظف داخل هذا الحساب، وصلاحية مشاهدة الإحصائيات غير مفعلة له حالياً.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 13.5,
              height: 1.9,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: Color(0xFFFBBF24),
                  size: 20,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'يمكنك متابعة الطلبات والعمل داخل التطبيق، لكن صفحة الإحصائيات مخصصة لصاحب الحساب فقط أو للموظف الذي لديه صلاحية صريحة.',
                    style: TextStyle(
                      color: Color(0xFFE5E7EB),
                      fontSize: 12.8,
                      height: 1.8,
                      fontWeight: FontWeight.w700,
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

class _BottomNote extends StatelessWidget {
  const _BottomNote();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'اسحب للأسفل للتحديث',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white.withOpacity(0.38),
          fontSize: 11.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 380,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white),
          ),
          const SizedBox(height: 16),
          Text(
            'جاري تحميل الإحصائيات',
            style: TextStyle(
              color: Colors.white.withOpacity(0.82),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF11151C),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.07)),
      ),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: const Color(0xFFFB7185).withOpacity(0.14),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFFB7185),
              size: 28,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'تعذر تحميل البيانات',
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF98A2B3),
              fontSize: 12.8,
              fontWeight: FontWeight.w600,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ],
      ),
    );
  }
}
