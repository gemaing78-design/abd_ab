import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';

class StorsPage extends StatefulWidget {
  const StorsPage({super.key});

  @override
  State<StorsPage> createState() => _StorsPageState();
}

class _StorsPageState extends State<StorsPage> {
  static const String _tableName = 'stors_pages';
  static const String _bucketName = 'stors-pages';
  static const String _fontFamily = 'Tajawal';

  final SupabaseClient _sb = Supabase.instance.client;
  final TextEditingController _searchController = TextEditingController();

  final List<String> _filters = const [
    'الكل',
    'Facebook',
    'Instagram',
    'TikTok',
    'Telegram',
    'YouTube',
    'X',
    'WhatsApp',
  ];

  List<_StorePageModel> _pages = [];
  bool _isLoading = true;
  String? _error;
  String _selectedFilter = 'الكل';

  User? get _currentUser => _sb.auth.currentUser;

  @override
  void initState() {
    super.initState();
    _loadPages();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _looksLikeMissingColumnError(Object error, String columnName) {
    final message = error.toString().toLowerCase();
    return message.contains(columnName.toLowerCase()) &&
        (message.contains('does not exist') ||
            message.contains('column') ||
            message.contains('42703'));
  }

  Future<List<Map<String, dynamic>>> _fetchPageRowsForCurrentUser(
    String userId,
  ) async {
    try {
      final response = await _sb
          .from(_tableName)
          .select()
          .or('user_id.eq.$userId,owner_profile_id.eq.$userId')
          .order('created_at', ascending: false);

      return (response as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (e) {
      if (!_looksLikeMissingColumnError(e, 'owner_profile_id')) {
        rethrow;
      }

      final fallbackResponse = await _sb
          .from(_tableName)
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: false);

      return (fallbackResponse as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
  }

  Future<void> _loadPages() async {
    final user = _currentUser;
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _pages = [];
        _isLoading = false;
        _error = 'تعذر الوصول إلى الحساب الحالي.';
      });
      return;
    }

    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final rows = await _fetchPageRowsForCurrentUser(user.id);

      if (!mounted) return;

      setState(() {
        _pages = rows.map(_StorePageModel.fromMap).toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل الصفحات: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<_StorePageModel> get _filteredPages {
    final query = _searchController.text.trim().toLowerCase();

    return _pages.where((page) {
      final matchesFilter =
          _selectedFilter == 'الكل' || page.platform == _selectedFilter;

      final matchesSearch = query.isEmpty ||
          page.pageName.toLowerCase().contains(query) ||
          page.platform.toLowerCase().contains(query) ||
          page.category.toLowerCase().contains(query) ||
          page.notesOne.toLowerCase().contains(query) ||
          page.notesTwo.toLowerCase().contains(query) ||
          page.usernameOrLink.toLowerCase().contains(query);

      return matchesFilter && matchesSearch;
    }).toList();
  }

  int get _activePagesCount => _pages.where((e) => e.isActive).length;

  int get _inactivePagesCount => _pages.where((e) => !e.isActive).length;

  Future<_PickedStoreImage?> _pickImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );

      if (result == null || result.files.isEmpty) return null;

      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        _showSnack('تعذر قراءة الصورة المختارة');
        return null;
      }

      final originalName =
          file.name.trim().isEmpty ? 'page_image.jpg' : file.name.trim();

      return _PickedStoreImage(
        fileName: originalName,
        bytes: bytes,
        extension: _extractExtension(originalName),
      );
    } catch (e) {
      _showSnack('تعذر اختيار الصورة: $e');
      return null;
    }
  }

  Future<String?> _uploadImage({
    required String userId,
    required _PickedStoreImage image,
  }) async {
    final safeName = _sanitizeFileName(image.fileName);
    final filePath =
        '$userId/${DateTime.now().millisecondsSinceEpoch}_$safeName';

    await _sb.storage.from(_bucketName).uploadBinary(
          filePath,
          image.bytes,
          fileOptions: FileOptions(
            upsert: false,
            contentType: _mimeTypeFromExtension(image.extension),
          ),
        );

    return filePath;
  }

  Future<void> _removeImageIfExists(String? imagePath) async {
    final path = imagePath?.trim() ?? '';
    if (path.isEmpty) return;

    try {
      await _sb.storage.from(_bucketName).remove([path]);
    } catch (_) {}
  }

  Future<void> _savePage({
    required _StorePageModel? pageToEdit,
    required String pageName,
    required String platform,
    required String category,
    required String notesOne,
    required String notesTwo,
    required String usernameOrLink,
    required bool isActive,
    required _PickedStoreImage? pickedImage,
  }) async {
    final user = _currentUser;
    if (user == null) {
      _showSnack('يرجى تسجيل الدخول أولاً');
      return;
    }

    String? imagePath = pageToEdit?.imagePath;
    String? imageUrl = pageToEdit?.imageUrl;

    if (pickedImage != null) {
      final uploadedPath = await _uploadImage(
        userId: user.id,
        image: pickedImage,
      );

      imagePath = uploadedPath;
      imageUrl = _sb.storage.from(_bucketName).getPublicUrl(uploadedPath!);

      final oldPath = pageToEdit?.imagePath;
      final oldPathTrimmed = oldPath?.trim() ?? '';
      final nextPathTrimmed = imagePath?.trim() ?? '';

      if (oldPathTrimmed.isNotEmpty && oldPathTrimmed != nextPathTrimmed) {
        await _removeImageIfExists(oldPath);
      }
    }

    final payload = <String, dynamic>{
      'user_id': user.id,
      'owner_profile_id': user.id,
      'page_name': pageName,
      'platform': platform,
      'category': category,
      'notes_one': notesOne,
      'notes_two': notesTwo,
      'username_or_link': usernameOrLink,
      'image_path': imagePath,
      'image_url': imageUrl,
      'is_active': isActive,
    };

    Future<void> saveWithPayload(Map<String, dynamic> data) async {
      if (pageToEdit == null) {
        await _sb.from(_tableName).insert(data);
      } else {
        await _sb.from(_tableName).update(data).eq('id', pageToEdit.id);
      }
    }

    try {
      await saveWithPayload(payload);
    } catch (e) {
      if (_looksLikeMissingColumnError(e, 'owner_profile_id')) {
        final fallbackPayload = Map<String, dynamic>.from(payload)
          ..remove('owner_profile_id');
        await saveWithPayload(fallbackPayload);
      } else {
        rethrow;
      }
    }
  }

  void _openAddPageSheet({_StorePageModel? pageToEdit}) {
    final isEdit = pageToEdit != null;

    final nameController =
        TextEditingController(text: pageToEdit?.pageName ?? '');
    final categoryController =
        TextEditingController(text: pageToEdit?.category ?? '');
    final notesOneController =
        TextEditingController(text: pageToEdit?.notesOne ?? '');
    final notesTwoController =
        TextEditingController(text: pageToEdit?.notesTwo ?? '');
    final usernameController =
        TextEditingController(text: pageToEdit?.usernameOrLink ?? '');

    String selectedPlatform = pageToEdit?.platform ?? 'Facebook';
    bool isActive = pageToEdit?.isActive ?? true;
    bool isSubmitting = false;
    bool isPickingImage = false;
    bool removeExistingImage = false;
    _PickedStoreImage? pickedImage;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Widget imagePreview() {
              if (pickedImage != null) {
                return ClipOval(
                  child: Image.memory(
                    pickedImage!.bytes,
                    fit: BoxFit.cover,
                    width: 88,
                    height: 88,
                  ),
                );
              }

              final existingUrl = removeExistingImage
                  ? ''
                  : (pageToEdit?.imageUrl.trim() ?? '');

              if (existingUrl.isNotEmpty) {
                return ClipOval(
                  child: Image.network(
                    existingUrl,
                    fit: BoxFit.cover,
                    width: 88,
                    height: 88,
                    errorBuilder: (_, __, ___) {
                      return _avatarPlaceholder(selectedPlatform);
                    },
                  ),
                );
              }

              return _avatarPlaceholder(selectedPlatform);
            }

            return Container(
              padding: EdgeInsets.fromLTRB(
                14,
                12,
                14,
                MediaQuery.of(context).viewInsets.bottom + 14,
              ),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                boxShadow: AppTheme.softShadow,
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppTheme.textSecondary.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isEdit ? 'تعديل الصفحة' : 'إضافة صفحة جديدة',
                              style: const TextStyle(
                                fontFamily: _fontFamily,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          _CircleIconButton(
                            icon: Icons.close_rounded,
                            onTap: isSubmitting
                                ? null
                                : () => Navigator.pop(sheetContext),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'أضف صفحاتك التسويقية واحتفظ بمعلوماتها في مكان مرتب وواضح يسهل الرجوع إليه لاحقاً.',
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.textSecondary,
                            height: 1.6,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: 92,
                        height: 92,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          border: Border.all(color: AppTheme.border),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 12,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: imagePreview(),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: isSubmitting || isPickingImage
                                  ? null
                                  : () async {
                                      setSheetState(
                                        () => isPickingImage = true,
                                      );
                                      final picked = await _pickImage();
                                      if (!mounted) return;
                                      setSheetState(() {
                                        if (picked != null) {
                                          pickedImage = picked;
                                          removeExistingImage = false;
                                        }
                                        isPickingImage = false;
                                      });
                                    },
                              style: ElevatedButton.styleFrom(
                                elevation: 0,
                                backgroundColor: AppTheme.primary,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              icon: isPickingImage
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.file_upload_rounded),
                              label: const Text(
                                'رفع الصورة',
                                style: TextStyle(
                                  fontFamily: _fontFamily,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () {
                                      final hasAnything = pickedImage != null ||
                                          (pageToEdit?.imageUrl.trim() ?? '')
                                              .isNotEmpty;
                                      if (!hasAnything) return;
                                      setSheetState(() {
                                        pickedImage = null;
                                        removeExistingImage = true;
                                      });
                                    },
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                side: const BorderSide(color: AppTheme.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              icon: const Icon(Icons.delete_outline_rounded),
                              label: const Text(
                                'إزالة الصورة',
                                style: TextStyle(
                                  fontFamily: _fontFamily,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _SectionLabel(title: 'بيانات الصفحة'),
                      const SizedBox(height: 10),
                      _ModernInputField(
                        controller: nameController,
                        label: 'اسم الصفحة',
                        hint: 'مثال: Figer Fashion',
                        icon: Icons.storefront_rounded,
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 10),
                      _ModernDropdownField(
                        value: selectedPlatform,
                        label: 'المنصة',
                        icon: Icons.language_rounded,
                        items: const [
                          'Facebook',
                          'Instagram',
                          'TikTok',
                          'Telegram',
                          'YouTube',
                          'X',
                          'WhatsApp',
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setSheetState(() => selectedPlatform = value);
                        },
                      ),
                      const SizedBox(height: 10),
                      _ModernInputField(
                        controller: categoryController,
                        label: 'التخصص',
                        hint: 'مثل: ملابس، عناية، إلكترونيات',
                        icon: Icons.category_rounded,
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),
                      _SectionLabel(title: 'تفاصيل إضافية'),
                      const SizedBox(height: 10),
                      _ModernInputField(
                        controller: notesOneController,
                        label: 'ملاحظات أولى',
                        hint: 'أي ملاحظة مهمة ترغب بحفظها',
                        icon: Icons.notes_rounded,
                        maxLines: 3,
                        textInputAction: TextInputAction.newline,
                      ),
                      const SizedBox(height: 10),
                      _ModernInputField(
                        controller: notesTwoController,
                        label: 'ملاحظات إضافية',
                        hint: 'تفاصيل إضافية أو ملاحظات تنظيمية',
                        icon: Icons.sticky_note_2_outlined,
                        maxLines: 3,
                        textInputAction: TextInputAction.newline,
                      ),
                      const SizedBox(height: 10),
                      _ModernInputField(
                        controller: usernameController,
                        label: 'المعرّف أو الرابط',
                        hint: 'مثل: @page.name أو رابط الصفحة',
                        icon: Icons.link_rounded,
                        textInputAction: TextInputAction.done,
                      ),
                      const SizedBox(height: 10),
                      _StatusCard(
                        isActive: isActive,
                        onChanged: isSubmitting
                            ? null
                            : (value) {
                                setSheetState(() => isActive = value);
                              },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => Navigator.pop(sheetContext),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                side: const BorderSide(color: AppTheme.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: const Text(
                                'إلغاء',
                                style: TextStyle(
                                  fontFamily: _fontFamily,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                      final pageName =
                                          nameController.text.trim();
                                      final category =
                                          categoryController.text.trim();
                                      final notesOne =
                                          notesOneController.text.trim();
                                      final notesTwo =
                                          notesTwoController.text.trim();
                                      final usernameOrLink =
                                          usernameController.text.trim();

                                      if (pageName.isEmpty) {
                                        _showSnack('يرجى إدخال اسم الصفحة');
                                        return;
                                      }

                                      if (category.isEmpty) {
                                        _showSnack('يرجى تحديد التخصص');
                                        return;
                                      }

                                      setSheetState(() => isSubmitting = true);

                                      try {
                                        if (removeExistingImage &&
                                            pickedImage == null &&
                                            pageToEdit != null &&
                                            pageToEdit.imagePath
                                                .trim()
                                                .isNotEmpty) {
                                          await _removeImageIfExists(
                                            pageToEdit.imagePath,
                                          );
                                          await _sb.from(_tableName).update({
                                            'image_path': null,
                                            'image_url': null,
                                          }).eq('id', pageToEdit.id);
                                        }

                                        await _savePage(
                                          pageToEdit: pageToEdit,
                                          pageName: pageName,
                                          platform: selectedPlatform,
                                          category: category,
                                          notesOne: notesOne,
                                          notesTwo: notesTwo,
                                          usernameOrLink: usernameOrLink,
                                          isActive: isActive,
                                          pickedImage: pickedImage,
                                        );

                                        await _loadPages();

                                        if (!mounted) return;
                                        Navigator.pop(sheetContext);
                                        _showSnack(
                                          isEdit
                                              ? 'تم تحديث الصفحة بنجاح'
                                              : 'تمت إضافة الصفحة بنجاح',
                                        );
                                      } catch (e) {
                                        _showSnack('تعذر حفظ الصفحة: $e');
                                      } finally {
                                        if (mounted) {
                                          setSheetState(
                                            () => isSubmitting = false,
                                          );
                                        }
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                elevation: 0,
                                backgroundColor: AppTheme.primary,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(46),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: isSubmitting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      isEdit ? 'حفظ التعديلات' : 'إضافة الصفحة',
                                      style: const TextStyle(
                                        fontFamily: _fontFamily,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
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
          },
        );
      },
    );
  }

  Future<void> _deletePage(_StorePageModel page) async {
    showDialog(
      context: context,
      builder: (dialogContext) {
        bool deleting = false;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'حذف الصفحة',
                style: TextStyle(
                  fontFamily: _fontFamily,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              content: Text(
                'سيتم حذف "${page.pageName}" من قائمتك. هل ترغب بالمتابعة؟',
                style: const TextStyle(
                  fontFamily: _fontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                  height: 1.55,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: deleting
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text(
                    'إلغاء',
                    style: TextStyle(
                      fontFamily: _fontFamily,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: deleting
                      ? null
                      : () async {
                          setDialogState(() => deleting = true);
                          try {
                            await _sb
                                .from(_tableName)
                                .delete()
                                .eq('id', page.id);

                            await _removeImageIfExists(page.imagePath);
                            await _loadPages();

                            if (!mounted) return;
                            Navigator.pop(dialogContext);
                            _showSnack('تم حذف الصفحة');
                          } catch (e) {
                            if (!mounted) return;
                            Navigator.pop(dialogContext);
                            _showSnack('تعذر حذف الصفحة: $e');
                          }
                        },
                  child: deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'حذف',
                          style: TextStyle(
                            fontFamily: _fontFamily,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.danger,
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _togglePageStatus(_StorePageModel page) async {
    try {
      await _sb
          .from(_tableName)
          .update({'is_active': !page.isActive}).eq('id', page.id);

      await _loadPages();

      _showSnack(page.isActive ? 'تم إيقاف الصفحة' : 'تم تفعيل الصفحة');
    } catch (e) {
      _showSnack('تعذر تحديث الحالة: $e');
    }
  }

  Widget _avatarPlaceholder(String platform) {
    final color = _platformColor(platform);

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [
            color.withOpacity(0.15),
            color.withOpacity(0.06),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.storefront_rounded,
        size: 30,
        color: color,
      ),
    );
  }

  Color _platformColor(String platform) {
    switch (platform) {
      case 'Facebook':
        return const Color(0xFF1877F2);
      case 'Instagram':
        return const Color(0xFFE1306C);
      case 'TikTok':
        return const Color(0xFF111111);
      case 'Telegram':
        return const Color(0xFF229ED9);
      case 'YouTube':
        return const Color(0xFFFF0000);
      case 'X':
        return const Color(0xFF111111);
      case 'WhatsApp':
        return const Color(0xFF25D366);
      default:
        return AppTheme.primary;
    }
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          text,
          style: const TextStyle(fontFamily: _fontFamily),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredPages = _filteredPages;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Theme(
        data: Theme.of(context).copyWith(
          textTheme: Theme.of(context).textTheme.apply(
                fontFamily: _fontFamily,
                bodyColor: AppTheme.textPrimary,
                displayColor: AppTheme.textPrimary,
              ),
        ),
        child: Scaffold(
          backgroundColor: const Color(0xFFF7F8FC),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          floatingActionButton: Padding(
            padding: EdgeInsets.only(bottom: bottomPadding > 0 ? 0 : 6),
            child: SizedBox(
              width: 190,
              child: FloatingActionButton.extended(
                onPressed: _openAddPageSheet,
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text(
                  'إضافة صفحة جديدة',
                  style: TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: _loadPages,
              color: AppTheme.primary,
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
                          children: [
                            _ErrorStateCard(
                              message: _error!,
                              onRetry: _loadPages,
                            ),
                          ],
                        )
                      : CustomScrollView(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          slivers: [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 10, 14, 0),
                                child: Column(
                                  children: [
                                    _HeroHeader(
                                      totalCount: _pages.length,
                                      activeCount: _activePagesCount,
                                      inactiveCount: _inactivePagesCount,
                                    ),
                                    const SizedBox(height: 12),
                                    _SearchCard(
                                      controller: _searchController,
                                      onChanged: (_) => setState(() {}),
                                      onClear: () {
                                        _searchController.clear();
                                        setState(() {});
                                      },
                                    ),
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      height: 36,
                                      child: ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: _filters.length,
                                        separatorBuilder: (_, __) =>
                                            const SizedBox(width: 5),
                                        itemBuilder: (context, index) {
                                          final item = _filters[index];
                                          final isSelected =
                                              item == _selectedFilter;

                                          return InkWell(
                                            onTap: () {
                                              setState(
                                                () => _selectedFilter = item,
                                              );
                                            },
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                milliseconds: 180,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 8,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isSelected
                                                    ? AppTheme.primary
                                                    : Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                border: Border.all(
                                                  color: isSelected
                                                      ? AppTheme.primary
                                                      : AppTheme.border,
                                                ),
                                                boxShadow: isSelected
                                                    ? [
                                                        BoxShadow(
                                                          color: AppTheme
                                                              .primary
                                                              .withOpacity(
                                                            0.18,
                                                          ),
                                                          blurRadius: 14,
                                                          offset: const Offset(
                                                            0,
                                                            8,
                                                          ),
                                                        ),
                                                      ]
                                                    : null,
                                              ),
                                              child: Center(
                                                child: Text(
                                                  item,
                                                  style: TextStyle(
                                                    fontFamily: _fontFamily,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w800,
                                                    color: isSelected
                                                        ? Colors.white
                                                        : AppTheme.textPrimary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'الصفحات المحفوظة',
                                            style: TextStyle(
                                              fontFamily: _fontFamily,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            border: Border.all(
                                              color: AppTheme.border,
                                            ),
                                          ),
                                          child: Text(
                                            '${filteredPages.length} نتيجة',
                                            style: const TextStyle(
                                              fontFamily: _fontFamily,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                ),
                              ),
                            ),
                            if (filteredPages.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(14, 0, 14, 120),
                                  child: _EmptyPagesState(
                                    onAddTap: _openAddPageSheet,
                                  ),
                                ),
                              )
                            else
                              SliverPadding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 0, 14, 120),
                                sliver: SliverList.separated(
                                  itemCount: filteredPages.length,
                                  itemBuilder: (context, index) {
                                    final page = filteredPages[index];
                                    return _StorePageCard(
                                      page: page,
                                      platformColor:
                                          _platformColor(page.platform),
                                      onEdit: () =>
                                          _openAddPageSheet(pageToEdit: page),
                                      onDelete: () => _deletePage(page),
                                      onToggleStatus: () =>
                                          _togglePageStatus(page),
                                    );
                                  },
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 10),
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

class _StorePageModel {
  final String id;
  final String pageName;
  final String platform;
  final String category;
  final String notesOne;
  final String notesTwo;
  final String imagePath;
  final String imageUrl;
  final String usernameOrLink;
  final DateTime createdAt;
  final bool isActive;

  const _StorePageModel({
    required this.id,
    required this.pageName,
    required this.platform,
    required this.category,
    required this.notesOne,
    required this.notesTwo,
    required this.imagePath,
    required this.imageUrl,
    required this.usernameOrLink,
    required this.createdAt,
    required this.isActive,
  });

  factory _StorePageModel.fromMap(Map<String, dynamic> map) {
    return _StorePageModel(
      id: _asString(map['id']),
      pageName: _asString(map['page_name']),
      platform: _asString(map['platform'], fallback: 'غير محدد'),
      category: _asString(map['category'], fallback: 'غير محدد'),
      notesOne: _asString(map['notes_one']),
      notesTwo: _asString(map['notes_two']),
      imagePath: _asString(map['image_path']),
      imageUrl: _asString(map['image_url']),
      usernameOrLink: _asString(map['username_or_link']),
      createdAt:
          DateTime.tryParse(_asString(map['created_at'])) ?? DateTime.now(),
      isActive: _asBool(map['is_active']),
    );
  }
}

class _PickedStoreImage {
  final String fileName;
  final Uint8List bytes;
  final String extension;

  const _PickedStoreImage({
    required this.fileName,
    required this.bytes,
    required this.extension,
  });
}

class _HeroHeader extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final int totalCount;
  final int activeCount;
  final int inactiveCount;

  const _HeroHeader({
    required this.totalCount,
    required this.activeCount,
    required this.inactiveCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            AppTheme.primary,
            Color(0xFF4338CA),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.22),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.campaign_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الصفحات التسويقية',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 14.8,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'نظّم صفحاتك الإعلانية في واجهة واضحة ومريحة، مع إمكانية الرجوع إليها وربطها بالطلبات لاحقاً.',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _HeaderStatCard(
                  title: 'الإجمالي',
                  value: totalCount.toString(),
                  icon: Icons.apps_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HeaderStatCard(
                  title: 'نشطة',
                  value: activeCount.toString(),
                  icon: Icons.verified_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HeaderStatCard(
                  title: 'متوقفة',
                  value: inactiveCount.toString(),
                  icon: Icons.pause_circle_rounded,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderStatCard extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String title;
  final String value;
  final IconData icon;

  const _HeaderStatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 17, color: Colors.white),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              fontFamily: _fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _fontFamily,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchCard extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _SearchCard({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.035),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.search_rounded,
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: const TextStyle(
                fontFamily: _fontFamily,
                fontSize: 13.2,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'ابحث باسم الصفحة أو المنصة أو الملاحظات',
                hintStyle: TextStyle(
                  fontFamily: _fontFamily,
                  fontSize: 11.2,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ),
          if (controller.text.trim().isNotEmpty)
            InkWell(
              onTap: onClear,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StorePageCard extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final _StorePageModel page;
  final Color platformColor;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggleStatus;

  const _StorePageCard({
    required this.page,
    required this.platformColor,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleStatus,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.035),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F8FC),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppTheme.border),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: page.imageUrl.trim().isEmpty
                      ? _PageImagePlaceholder(color: platformColor)
                      : Image.network(
                          page.imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              _PageImagePlaceholder(color: platformColor),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      page.pageName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 14.8,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _MiniBadge(
                          icon: Icons.public_rounded,
                          text: page.platform,
                          color: platformColor,
                        ),
                        _MiniBadge(
                          icon: Icons.category_rounded,
                          text: page.category,
                          color: AppTheme.primary,
                        ),
                        _MiniBadge(
                          icon: page.isActive
                              ? Icons.check_circle_rounded
                              : Icons.pause_circle_rounded,
                          text: page.isActive ? 'نشطة' : 'متوقفة',
                          color:
                              page.isActive ? Colors.green : AppTheme.danger,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (page.notesOne.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.notes_rounded,
              title: 'ملاحظات أولى',
              value: page.notesOne,
            ),
          ],
          if (page.notesTwo.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.sticky_note_2_outlined,
              title: 'ملاحظات إضافية',
              value: page.notesTwo,
            ),
          ],
          if (page.usernameOrLink.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.link_rounded,
              title: 'المعرّف أو الرابط',
              value: page.usernameOrLink,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  title: 'تعديل',
                  icon: Icons.edit_rounded,
                  color: AppTheme.primary,
                  onTap: onEdit,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  title: page.isActive ? 'إيقاف' : 'تفعيل',
                  icon: page.isActive
                      ? Icons.pause_circle_rounded
                      : Icons.play_circle_fill_rounded,
                  color: page.isActive ? Colors.orange : Colors.green,
                  onTap: onToggleStatus,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  title: 'حذف',
                  icon: Icons.delete_rounded,
                  color: AppTheme.danger,
                  onTap: onDelete,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PageImagePlaceholder extends StatelessWidget {
  final Color color;

  const _PageImagePlaceholder({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color.withOpacity(0.08),
      alignment: Alignment.center,
      child: Icon(
        Icons.storefront_rounded,
        color: color,
        size: 26,
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final IconData icon;
  final String text;
  final Color color;

  const _MiniBadge({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontFamily: _fontFamily,
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final IconData icon;
  final String title;
  final String value;

  const _InfoLine({
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppTheme.textSecondary),
        const SizedBox(width: 6),
        Text(
          '$title:',
          style: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 12.2,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: _fontFamily,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.18)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: _fontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModernInputField extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final int maxLines;
  final TextInputAction textInputAction;

  const _ModernInputField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.maxLines = 1,
    this.textInputAction = TextInputAction.next,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        textInputAction: textInputAction,
        style: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 13.2,
          fontWeight: FontWeight.w700,
          color: AppTheme.textPrimary,
        ),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: Icon(icon, color: AppTheme.primary),
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          labelStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
          hintStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ModernDropdownField extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String value;
  final String label;
  final IconData icon;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  const _ModernDropdownField({
    required this.value,
    required this.label,
    required this.icon,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: DropdownButtonFormField<String>(
        value: value,
        onChanged: onChanged,
        icon: const Icon(Icons.keyboard_arrow_down_rounded),
        decoration: InputDecoration(
          border: InputBorder.none,
          labelText: label,
          labelStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
          prefixIcon: Icon(icon, color: AppTheme.primary),
        ),
        items: items
            .map(
              (e) => DropdownMenuItem<String>(
                value: e,
                child: Text(
                  e,
                  style: const TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final bool isActive;
  final ValueChanged<bool>? onChanged;

  const _StatusCard({
    required this.isActive,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? Colors.green : Colors.orange;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isActive
                  ? Icons.check_circle_rounded
                  : Icons.pause_circle_rounded,
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isActive ? 'الصفحة نشطة حالياً' : 'الصفحة متوقفة حالياً',
              style: const TextStyle(
                fontFamily: _fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          Transform.scale(
            scale: 0.86,
            child: Switch(
              value: isActive,
            onChanged: onChanged,
              activeColor: AppTheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String title;

  const _SectionLabel({required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 6,
          height: 16,
          decoration: BoxDecoration(
            color: AppTheme.primary,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          title,
          style: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _CircleIconButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        child: Icon(icon, color: AppTheme.textPrimary, size: 19),
      ),
    );
  }
}

class _EmptyPagesState extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final VoidCallback onAddTap;

  const _EmptyPagesState({
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.035),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.10),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.storefront_outlined,
              size: 32,
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'لا توجد صفحات مضافة حتى الآن',
            style: TextStyle(
              fontFamily: _fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'ابدأ بإضافة صفحاتك التسويقية لتكون جاهزة للتنظيم والربط مع الطلبات لاحقاً.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: _fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: onAddTap,
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(176, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text(
              'إضافة صفحة جديدة',
              style: TextStyle(
                fontFamily: _fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorStateCard extends StatelessWidget {
  static const String _fontFamily = 'Tajawal';

  final String message;
  final Future<void> Function() onRetry;

  const _ErrorStateCard({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.035),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: AppTheme.danger.withOpacity(0.10),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.error_outline_rounded,
              color: AppTheme.danger,
              size: 30,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'حدثت مشكلة أثناء تحميل البيانات',
            style: TextStyle(
              fontFamily: _fontFamily,
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: onRetry,
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(150, 42),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text(
              'إعادة المحاولة',
              style: TextStyle(
                fontFamily: _fontFamily,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _asString(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  final text = value.toString().trim();
  return text.isEmpty ? fallback : text;
}

bool _asBool(dynamic value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) return value != 0;

  final text = value?.toString().trim().toLowerCase();
  switch (text) {
    case 'true':
    case '1':
    case 'yes':
    case 'y':
    case 'on':
      return true;
    case 'false':
    case '0':
    case 'no':
    case 'n':
    case 'off':
      return false;
    default:
      return fallback;
  }
}

String _extractExtension(String fileName) {
  final sanitized = fileName.trim();
  final dotIndex = sanitized.lastIndexOf('.');
  if (dotIndex == -1 || dotIndex == sanitized.length - 1) {
    return 'jpg';
  }
  return sanitized.substring(dotIndex + 1).toLowerCase();
}

String _sanitizeFileName(String fileName) {
  return fileName
      .trim()
      .replaceAll(RegExp(r'[^\w\.\-]+'), '_')
      .replaceAll('__', '_');
}

String _mimeTypeFromExtension(String extension) {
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