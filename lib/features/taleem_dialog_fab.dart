import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../../core/config/supabase_client.dart';
import '../../../core/theme/app_theme.dart';

class TaleemDialogFab extends StatelessWidget {
  final double size;
  final IconData icon;
  final String tooltip;

  const TaleemDialogFab({
    super.key,
    this.size = 60,
    this.icon = Icons.play_lesson_rounded,
    this.tooltip = 'فيديو تعليمي',
  });

  Future<void> _openDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _TaleemVideoDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _openDialog(context),
              borderRadius: BorderRadius.circular(999),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEEF2).withOpacity(0.88),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFFFA8B8).withOpacity(0.62),
                    width: 1.1,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withOpacity(0.08),
                      blurRadius: 14,
                      offset: const Offset(0, 7),
                    ),
                    BoxShadow(
                      color: const Color(0xFFE11D48).withOpacity(0.14),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: <Widget>[
                    Icon(
                      icon,
                      color: const Color(0xFFE11D48).withOpacity(0.92),
                      size: math.max(22.0, size * 0.46),
                    ),
                    PositionedDirectional(
                      end: -5,
                      bottom: -5,
                      child: Container(
                        width: math.max(19.0, size * 0.35),
                        height: math.max(19.0, size * 0.35),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE11D48).withOpacity(0.92),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFFFFEEF2),
                            width: 2,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: const Color(0xFFE11D48).withOpacity(0.22),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TaleemVideoDialog extends StatefulWidget {
  const _TaleemVideoDialog();

  @override
  State<_TaleemVideoDialog> createState() => _TaleemVideoDialogState();
}

class _TaleemVideoDialogState extends State<_TaleemVideoDialog> {
  static const String _mediaBucket = 'taleem-media';
  static const String _mediaTable = 'taleem_media';

  late final Future<List<_TaleemVideoItem>> _videosFuture;
  _TaleemVideoItem? _selectedVideo;

  @override
  void initState() {
    super.initState();
    _videosFuture = _loadTutorialVideos();
  }

  Future<List<_TaleemVideoItem>> _loadTutorialVideos() async {
    try {
      return _queryTutorialVideos(
        activeOnly: true,
        preferLessonOrder: true,
      );
    } on PostgrestException {
      rethrow;
    } catch (_) {
      rethrow;
    }
  }

  Future<List<_TaleemVideoItem>> _queryTutorialVideos({
    required bool activeOnly,
    required bool preferLessonOrder,
  }) async {
    Future<List<dynamic>> runQuery({required bool orderByLesson}) async {
      dynamic query = supabase.from(_mediaTable).select();

      if (activeOnly) {
        query = query.eq('is_active', true);
      }

      if (orderByLesson) {
        final response = await query
            .order('lesson_order', ascending: true)
            .order('created_at', ascending: true);
        return response as List<dynamic>;
      }

      final response = await query.order('created_at', ascending: true);
      return response as List<dynamic>;
    }

    List<dynamic> response;
    try {
      response = await runQuery(orderByLesson: preferLessonOrder);
    } catch (_) {
      response = await runQuery(orderByLesson: false);
    }

    final rows = response
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);

    final items = <_TaleemVideoItem>[];
    for (final row in rows) {
      final item = await _videoItemFromRow(row);
      if (item != null) items.add(item);
    }

    return items;
  }

  Future<_TaleemVideoItem?> _videoItemFromRow(Map<String, dynamic> row) async {
    final storagePath = _clean(row['storage_path']);
    final fallbackUrl = _clean(row['media_url']);
    final resolvedUrl = await _resolveVideoUrl(
      storagePath: storagePath,
      fallbackUrl: fallbackUrl,
    );

    if (resolvedUrl.trim().isEmpty) return null;

    final title = _firstNonEmpty(<dynamic>[
      row['title'],
      row['file_name'],
      'فيديو تعليمي',
    ]);

    return _TaleemVideoItem(
      id: _clean(row['id']),
      title: title,
      videoUrl: resolvedUrl,
      storagePath: storagePath,
      fileName: _clean(row['file_name']),
    );
  }

  Future<String> _resolveVideoUrl({
    required String storagePath,
    required String fallbackUrl,
  }) async {
    if (storagePath.trim().isNotEmpty) {
      try {
        return await supabase.storage
            .from(_mediaBucket)
            .createSignedUrl(storagePath, 60 * 60 * 24 * 7);
      } catch (_) {
        try {
          return supabase.storage.from(_mediaBucket).getPublicUrl(storagePath);
        } catch (_) {}
      }
    }

    return fallbackUrl.trim();
  }

  String _clean(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  String _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = _clean(value);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  void _selectVideo(_TaleemVideoItem item) {
    setState(() => _selectedVideo = item);
  }

  void _backToLessons() {
    setState(() => _selectedVideo = null);
  }

  void _close() {
    Navigator.of(context, rootNavigator: true).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = media.size.width;
    final height = media.size.height;

    final dialogWidth = width > 560 ? 520.0 : width - 28;

    final maxDialogHeight = math.max(
      420.0,
      height - media.padding.top - media.padding.bottom - 44,
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: dialogWidth,
            maxHeight: maxDialogHeight,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBF8),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: const Color(0xFFEEDDD8)),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 32,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: FutureBuilder<List<_TaleemVideoItem>>(
              future: _videosFuture,
              builder: (context, snapshot) {
                final isLoading =
                    snapshot.connectionState == ConnectionState.waiting;
                final hasError = snapshot.hasError;
                final items = snapshot.data ?? const <_TaleemVideoItem>[];

                Widget body;

                if (isLoading) {
                  body = const _TaleemLoadingBody();
                } else if (hasError) {
                  body = _TaleemStateBody(
                    icon: Icons.error_outline_rounded,
                    title: 'تعذر تحميل الدروس',
                    message:
                        'حدث خطأ أثناء جلب الفيديوهات التعليمية. حاول مرة أخرى لاحقًا.',
                    actionText: 'إغلاق',
                    onAction: _close,
                  );
                } else if (items.isEmpty) {
                  body = _TaleemStateBody(
                    icon: Icons.video_library_outlined,
                    title: 'لا توجد دروس تعليمية',
                    message:
                        'ارفع فيديوهات من سكشن الفيديوهات التعليمية داخل صفحة إضافة الميديا، وستظهر هنا على شكل كاردات.',
                    actionText: 'إغلاق',
                    onAction: _close,
                  );
                } else if (_selectedVideo != null) {
                  body = _TaleemVideoBody(
                    key: ValueKey<String>(_selectedVideo!.videoUrl),
                    item: _selectedVideo!,
                    onBack: _backToLessons,
                  );
                } else {
                  body = _TaleemLessonsListBody(
                    items: items,
                    onSelect: _selectVideo,
                  );
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _TaleemDialogHeader(
                      onClose: _close,
                      inPlayer: _selectedVideo != null,
                      onBack: _selectedVideo != null ? _backToLessons : null,
                    ),
                    Flexible(
                      fit: FlexFit.loose,
                      child: body,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TaleemDialogHeader extends StatelessWidget {
  final VoidCallback onClose;
  final VoidCallback? onBack;
  final bool inPlayer;

  const _TaleemDialogHeader({
    required this.onClose,
    required this.inPlayer,
    this.onBack,
  });

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 10),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFBF8),
        border: Border(bottom: BorderSide(color: Color(0xFFF0E1DC))),
      ),
      child: Row(
        children: <Widget>[
          if (inPlayer)
            IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_forward_rounded),
              color: _TaleemUiColors.text,
              tooltip: 'رجوع',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 38,
              ),
            )
          else
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.10),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppTheme.primary.withOpacity(0.16)),
              ),
              child: const Icon(
                Icons.play_lesson_rounded,
                color: AppTheme.primary,
                size: 21,
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  inPlayer ? 'مشاهدة الدرس' : 'الفيديوهات التعليمية',
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    color: _TaleemUiColors.text,
                    fontSize: 16,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  inPlayer
                      ? 'يمكنك الرجوع لقائمة الدروس بأي وقت'
                      : 'اختر الدرس الذي تريد مشاهدته',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    color: _TaleemUiColors.textMuted,
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded),
            color: _TaleemUiColors.textMuted,
            tooltip: 'إغلاق',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(
              minWidth: 38,
              minHeight: 38,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaleemLessonsListBody extends StatelessWidget {
  final List<_TaleemVideoItem> items;
  final ValueChanged<_TaleemVideoItem> onSelect;

  const _TaleemLessonsListBody({
    required this.items,
    required this.onSelect,
  });

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.08),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.primary.withOpacity(0.13)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.menu_book_rounded,
                  color: AppTheme.primary,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'عدد الدروس المتاحة: ${items.length}',
                    style: const TextStyle(
                      fontFamily: _fontFamily,
                      color: _TaleemUiColors.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < items.length; i++) ...<Widget>[
            _TaleemLessonCard(
              item: items[i],
              index: i + 1,
              onTap: () => onSelect(items[i]),
            ),
            if (i != items.length - 1) const SizedBox(height: 9),
          ],
        ],
      ),
    );
  }
}

class _TaleemLessonCard extends StatelessWidget {
  final _TaleemVideoItem item;
  final int index;
  final VoidCallback onTap;

  const _TaleemLessonCard({
    required this.item,
    required this.index,
    required this.onTap,
  });

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: item.title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(19),
          child: Ink(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(19),
              border: Border.all(color: const Color(0xFFF0E1DC)),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withOpacity(0.035),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEEF2),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFFFFD1DA)),
                    ),
                    child: Text(
                      index.toString(),
                      style: const TextStyle(
                        fontFamily: _fontFamily,
                        color: AppTheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: _fontFamily,
                            color: _TaleemUiColors.text,
                            fontSize: 13.3,
                            height: 1.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'اضغط لمشاهدة الشرح داخل التطبيق',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            color: _TaleemUiColors.textMuted,
                            fontSize: 10.8,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: AppTheme.primary.withOpacity(0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 25,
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

class _TaleemLoadingBody extends StatelessWidget {
  const _TaleemLoadingBody();

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.zero,
      child: Container(
        height: 250,
        width: double.infinity,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(22),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            SizedBox(height: 14),
            Text(
              'جاري تجهيز الدروس...',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: _fontFamily,
                color: _TaleemUiColors.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaleemStateBody extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String actionText;
  final VoidCallback onAction;

  const _TaleemStateBody({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionText,
    required this.onAction,
  });

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 62,
              height: 62,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: AppTheme.primary, size: 30),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: _fontFamily,
                color: _TaleemUiColors.text,
                fontSize: 15.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: _fontFamily,
                color: _TaleemUiColors.textMuted,
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: 150,
              child: ElevatedButton(
                onPressed: onAction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  actionText,
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 12.8,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaleemVideoBody extends StatelessWidget {
  final _TaleemVideoItem item;
  final VoidCallback onBack;

  const _TaleemVideoBody({
    super.key,
    required this.item,
    required this.onBack,
  });

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height * 0.72;

        final safeHeight = math.max(260.0, availableHeight);
        final videoMaxHeight = math.max(170.0, safeHeight - 92);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFF0E1DC)),
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.play_circle_outline_rounded,
                        color: AppTheme.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: _fontFamily,
                          color: _TaleemUiColors.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: onBack,
                      icon: const Icon(Icons.list_rounded, size: 18),
                      label: const Text('الدروس'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _TaleemVideoPlayer(
                key: ValueKey<String>(item.videoUrl),
                videoUrl: item.videoUrl,
                maxHeight: videoMaxHeight,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TaleemVideoPlayer extends StatefulWidget {
  final String videoUrl;
  final double? maxHeight;

  const _TaleemVideoPlayer({
    super.key,
    required this.videoUrl,
    this.maxHeight,
  });

  @override
  State<_TaleemVideoPlayer> createState() => _TaleemVideoPlayerState();
}

class _TaleemVideoPlayerState extends State<_TaleemVideoPlayer> {
  VideoPlayerController? _controller;
  bool _isInitializing = true;
  bool _hasError = false;
  bool _showControls = true;
  bool _isOpeningFullScreen = false;
  Timer? _controlsTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_initVideo());
  }

  @override
  void didUpdateWidget(covariant _TaleemVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      setState(() {
        _isInitializing = true;
        _hasError = false;
        _showControls = true;
      });
      unawaited(_initVideo());
    }
  }

  @override
  void dispose() {
    _controlsTimer?.cancel();
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_videoListener);
    controller?.dispose();
    super.dispose();
  }

  Future<void> _initVideo() async {
    try {
      final old = _controller;
      old?.removeListener(_videoListener);
      await old?.dispose();

      final controller =
          VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));

      _controller = controller;
      controller.addListener(_videoListener);

      await controller.initialize();
      await controller.setLooping(false);
      await controller.play();

      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _hasError = false;
        _showControls = true;
      });

      _scheduleControlsHide();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _hasError = true;
      });
    }
  }

  void _videoListener() {
    if (!mounted) return;
    setState(() {});
  }

  void _scheduleControlsHide() {
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final controller = _controller;
      if (controller == null || !controller.value.isPlaying) return;
      setState(() => _showControls = false);
    });
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (controller.value.isPlaying) {
      await controller.pause();
      if (mounted) setState(() => _showControls = true);
      return;
    }

    await controller.play();
    if (mounted) {
      setState(() => _showControls = true);
      _scheduleControlsHide();
    }
  }

  Future<void> _replay() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    await controller.seekTo(Duration.zero);
    await controller.play();

    if (mounted) {
      setState(() => _showControls = true);
      _scheduleControlsHide();
    }
  }

  Future<void> _openFullScreen() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (_isOpeningFullScreen) return;

    _controlsTimer?.cancel();

    if (mounted) {
      setState(() {
        _showControls = true;
        _isOpeningFullScreen = true;
      });
    }

    try {
      await Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          barrierColor: Colors.black,
          transitionDuration: const Duration(milliseconds: 170),
          reverseTransitionDuration: const Duration(milliseconds: 140),
          pageBuilder: (context, animation, secondaryAnimation) {
            return FadeTransition(
              opacity: animation,
              child: _TaleemFullScreenVideoPage(controller: controller),
            );
          },
        ),
      );
    } finally {
      if (!mounted) return;
      setState(() {
        _showControls = true;
        _isOpeningFullScreen = false;
      });
      _scheduleControlsHide();
    }
  }

  void _toggleControls() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleControlsHide();
  }

  Widget _buildReadyVideo(VideoPlayerController controller) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      child: VideoPlayer(controller),
    );
  }

  Widget _buildControls(VideoPlayerController controller) {
    return AnimatedOpacity(
      opacity: _showControls ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !_showControls,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x33000000),
                Color(0x00000000),
                Color(0x66000000),
              ],
            ),
          ),
          child: Stack(
            children: <Widget>[
              Center(
                child: GestureDetector(
                  onTap: _togglePlay,
                  child: Container(
                    width: 62,
                    height: 62,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.42),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withOpacity(0.24),
                      ),
                    ),
                    child: Icon(
                      controller.value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 38,
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 10,
                end: 10,
                bottom: 8,
                child: Row(
                  children: <Widget>[
                    IconButton(
                      onPressed: _replay,
                      icon: const Icon(
                        Icons.replay_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                      tooltip: 'إعادة',
                    ),
                    Expanded(
                      child: VideoProgressIndicator(
                        controller,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        colors: VideoProgressColors(
                          playedColor: AppTheme.primary,
                          bufferedColor: Colors.white.withOpacity(0.35),
                          backgroundColor: Colors.white.withOpacity(0.18),
                        ),
                      ),
                    ),
                    Text(
                      _formatDuration(controller.value.position),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      onPressed: _openFullScreen,
                      icon: const Icon(
                        Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: 25,
                      ),
                      tooltip: 'ملء الشاشة',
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

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final initialized = controller != null && controller.value.isInitialized;

    final aspectRatio = initialized
        ? (controller.value.aspectRatio <= 0
            ? 16 / 9
            : controller.value.aspectRatio)
        : 16 / 9;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 28;

        final wantedHeight = availableWidth / aspectRatio;

        final maxAllowedHeight = widget.maxHeight == null
            ? wantedHeight
            : math.max(140.0, widget.maxHeight!);

        final playerHeight = math.min(wantedHeight, maxAllowedHeight);

        return ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            width: double.infinity,
            height: playerHeight,
            child: ColoredBox(
              color: Colors.black,
              child: Center(
                child: AspectRatio(
                  aspectRatio: aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (_isInitializing)
                        const Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      else if (_hasError)
                        _VideoErrorView(
                          onRetry: () {
                            setState(() {
                              _isInitializing = true;
                              _hasError = false;
                            });
                            unawaited(_initVideo());
                          },
                        )
                      else if (initialized && controller != null)
                        _buildReadyVideo(controller)
                      else
                        const SizedBox.shrink(),
                      if (!_isInitializing &&
                          !_hasError &&
                          initialized &&
                          controller != null)
                        _buildControls(controller),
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

  String _formatDuration(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _TaleemFullScreenVideoPage extends StatefulWidget {
  final VideoPlayerController controller;

  const _TaleemFullScreenVideoPage({
    required this.controller,
  });

  @override
  State<_TaleemFullScreenVideoPage> createState() =>
      _TaleemFullScreenVideoPageState();
}

class _TaleemFullScreenVideoPageState
    extends State<_TaleemFullScreenVideoPage> {
  bool _showControls = true;
  Timer? _controlsTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_videoListener);
    _scheduleControlsHide();
  }

  @override
  void dispose() {
    _controlsTimer?.cancel();
    widget.controller.removeListener(_videoListener);
    super.dispose();
  }

  void _videoListener() {
    if (!mounted) return;
    setState(() {});
  }

  void _scheduleControlsHide() {
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (!widget.controller.value.isPlaying) return;
      setState(() => _showControls = false);
    });
  }

  void _toggleControls() {
    if (!widget.controller.value.isInitialized) return;

    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleControlsHide();
  }

  Future<void> _togglePlay() async {
    if (!widget.controller.value.isInitialized) return;

    if (widget.controller.value.isPlaying) {
      await widget.controller.pause();
      if (mounted) setState(() => _showControls = true);
      return;
    }

    await widget.controller.play();
    if (mounted) {
      setState(() => _showControls = true);
      _scheduleControlsHide();
    }
  }

  Future<void> _replay() async {
    if (!widget.controller.value.isInitialized) return;

    await widget.controller.seekTo(Duration.zero);
    await widget.controller.play();

    if (mounted) {
      setState(() => _showControls = true);
      _scheduleControlsHide();
    }
  }

  void _exitFullScreen() {
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final initialized = controller.value.isInitialized;

    final aspectRatio = initialized
        ? (controller.value.aspectRatio <= 0
            ? 16 / 9
            : controller.value.aspectRatio)
        : 16 / 9;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Center(
                child: initialized
                    ? AspectRatio(
                        aspectRatio: aspectRatio,
                        child: VideoPlayer(controller),
                      )
                    : const CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
              ),
              if (initialized) _buildFullScreenControls(controller),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFullScreenControls(VideoPlayerController controller) {
    return AnimatedOpacity(
      opacity: _showControls ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !_showControls,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x99000000),
                Color(0x00000000),
                Color(0xAA000000),
              ],
            ),
          ),
          child: Stack(
            children: <Widget>[
              PositionedDirectional(
                top: MediaQuery.paddingOf(context).top + 8,
                start: 10,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.34),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    onPressed: _exitFullScreen,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                    tooltip: 'إغلاق',
                  ),
                ),
              ),
              Center(
                child: GestureDetector(
                  onTap: _togglePlay,
                  child: Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.46),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withOpacity(0.24),
                      ),
                    ),
                    child: Icon(
                      controller.value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 44,
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 12,
                end: 12,
                bottom: MediaQuery.paddingOf(context).bottom + 12,
                child: Row(
                  children: <Widget>[
                    IconButton(
                      onPressed: _replay,
                      icon: const Icon(
                        Icons.replay_rounded,
                        color: Colors.white,
                        size: 23,
                      ),
                      tooltip: 'إعادة',
                    ),
                    Expanded(
                      child: VideoProgressIndicator(
                        controller,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        colors: VideoProgressColors(
                          playedColor: AppTheme.primary,
                          bufferedColor: Colors.white.withOpacity(0.35),
                          backgroundColor: Colors.white.withOpacity(0.18),
                        ),
                      ),
                    ),
                    Text(
                      _formatDuration(controller.value.position),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: _exitFullScreen,
                      icon: const Icon(
                        Icons.fullscreen_exit_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                      tooltip: 'تصغير',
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

  String _formatDuration(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _VideoErrorView extends StatelessWidget {
  final VoidCallback onRetry;

  const _VideoErrorView({required this.onRetry});

  static const String _fontFamily = 'Tajawal';

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.error_outline_rounded,
            color: Colors.white.withOpacity(0.9),
            size: 34,
          ),
          const SizedBox(height: 10),
          Text(
            'تعذر تشغيل الفيديو',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: _fontFamily,
              color: Colors.white.withOpacity(0.92),
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'تحقق من ملف الفيديو أو أعد المحاولة.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: _fontFamily,
              color: Colors.white.withOpacity(0.68),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _TaleemVideoItem {
  final String id;
  final String title;
  final String videoUrl;
  final String storagePath;
  final String fileName;

  const _TaleemVideoItem({
    required this.id,
    required this.title,
    required this.videoUrl,
    required this.storagePath,
    required this.fileName,
  });
}

abstract final class _TaleemUiColors {
  static const Color text = Color(0xFF241F25);
  static const Color textMuted = Color(0xFF7C6F73);
}