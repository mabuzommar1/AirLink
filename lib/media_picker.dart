import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'air_icon.dart';

class MediaPickerPage extends StatefulWidget {
  const MediaPickerPage({super.key, required this.arabic, required this.type});
  final bool arabic;
  final RequestType type;
  static bool get supported => Platform.isAndroid || Platform.isIOS;
  @override
  State<MediaPickerPage> createState() => _MediaPickerPageState();
}

class _MediaPickerPageState extends State<MediaPickerPage> {
  final chosen = <String, AssetEntity>{};
  final scroll = ScrollController();
  List<AssetPathEntity> albums = [];
  List<AssetEntity> assets = [];
  AssetPathEntity? album;
  late RequestType type = widget.type;
  bool loading = true,
      selecting = false,
      denied = false,
      limited = false,
      more = true;
  int generation = 0, page = 0, count = 0;
  Set<String>? scope;
  String error = '';
  String tr(String en, String ar) => widget.arabic ? ar : en;
  @override
  void initState() {
    super.initState();
    loadAlbums();
    scroll.addListener(() {
      if (scroll.position.extentAfter < 500 && !loading && more) loadMore();
    });
  }

  @override
  void dispose() {
    generation++;
    scroll.dispose();
    super.dispose();
  }

  Future<void> loadAlbums() async {
    final request = ++generation;
    setState(() {
      loading = true;
      denied = false;
      error = '';
      scope = null;
      assets = [];
      albums = [];
      album = null;
    });
    try {
      final access = await PhotoManager.requestPermissionExtend(
        requestOption: PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: type,
            mediaLocation: false,
          ),
        ),
      );
      if (!mounted || request != generation) return;
      limited = access == PermissionState.limited;
      if (!access.hasAccess) {
        setState(() {
          denied = true;
          loading = false;
        });
        return;
      }
      final result = await PhotoManager.getAssetPathList(
        type: type,
        hasAll: true,
      );
      if (!mounted || request != generation) return;
      setState(() {
        albums = result;
        album = result.firstOrNull;
        page = 0;
        more = album != null;
        loading = false;
      });
      if (album != null) {
        final total = await album!.assetCountAsync;
        if (!mounted || request != generation) return;
        count = total;
        await loadMore();
      }
    } catch (e) {
      if (mounted && request == generation) {
        setState(() {
          error = tr(
            'Unable to read the media library.',
            'تعذّر قراءة مكتبة الوسائط.',
          );
          loading = false;
        });
      }
    }
  }

  Future<void> loadMore() async {
    final current = album;
    if (current == null || loading || !more) return;
    final request = generation;
    setState(() => loading = true);
    try {
      final result = await current.getAssetListPaged(page: page, size: 80);
      if (!mounted || request != generation) return;
      setState(() {
        assets.addAll(result);
        page++;
        more = result.length == 80 && assets.length < count;
        loading = false;
      });
    } catch (_) {
      if (mounted && request == generation) {
        setState(() {
          loading = false;
          more = false;
          error = tr(
            'Could not load more media.',
            'تعذّر تحميل المزيد من الوسائط.',
          );
        });
      }
    }
  }

  bool get allSelected =>
      scope != null && scope!.isNotEmpty && scope!.every(chosen.containsKey);
  Future<void> selectAll() async {
    final current = album;
    if (current == null || selecting) return;
    if (allSelected) {
      setState(() {
        for (final id in scope!) {
          chosen.remove(id);
        }
      });
      return;
    }
    final request = generation;
    setState(() => selecting = true);
    final collected = <AssetEntity>[];
    try {
      for (int n = 0; ; n++) {
        final part = await current.getAssetListPaged(page: n, size: 200);
        if (!mounted || request != generation) return;
        collected.addAll(part);
        if (part.length < 200) break;
      }
      if (!mounted || request != generation) return;
      setState(() {
        scope = collected.map((a) => a.id).toSet();
        for (final asset in collected) {
          chosen[asset.id] = asset;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = tr(
            'Could not select all media.',
            'تعذّر تحديد جميع الوسائط.',
          ),
        );
      }
    } finally {
      if (mounted && request == generation) setState(() => selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !selecting,
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: selecting ? null : () => Navigator.pop(context),
          icon: const AirIcon(Icons.close),
        ),
        title: Text(tr('Choose media', 'اختيار الوسائط')),
        actions: [
          TextButton(
            onPressed: selecting || loading || album == null ? null : selectAll,
            child: Text(
              allSelected
                  ? tr('Deselect all', 'إلغاء تحديد الكل')
                  : tr('Select all', 'تحديد الكل'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                for (final (kind, icon, en, ar) in [
                  (
                    RequestType.image,
                    Icons.photo_library_outlined,
                    'Photos',
                    'الصور',
                  ),
                  (
                    RequestType.video,
                    Icons.videocam_outlined,
                    'Videos',
                    'الفيديو',
                  ),
                  (
                    RequestType.audio,
                    Icons.music_note_outlined,
                    'Music',
                    'الأغاني',
                  ),
                ])
                  Expanded(
                    child: TextButton(
                      onPressed: selecting
                          ? null
                          : () {
                              type = kind;
                              loadAlbums();
                            },
                      style: TextButton.styleFrom(
                        backgroundColor: type == kind
                            ? const Color(0xff25351a)
                            : null,
                      ),
                      child: Column(
                        children: [
                          AirIcon(icon),
                          const SizedBox(height: 6),
                          Text(tr(en, ar), overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (albums.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButtonFormField<String>(
                key: ValueKey(
                  '${type.value}:${albums.map((a) => a.id).join(',')}',
                ),
                initialValue: album?.id,
                isExpanded: true,
                icon: const AirIcon(Icons.arrow_drop_down),
                decoration: InputDecoration(
                  labelText: tr('Album / folder', 'الألبوم / المجلد'),
                ),
                items: albums
                    .map(
                      (a) => DropdownMenuItem(
                        value: a.id,
                        child: Text(
                          a.isAll ? tr('All media', 'كل الوسائط') : a.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: selecting || loading
                    ? null
                    : (id) async {
                        final request = ++generation;
                        final current = albums.firstWhere((a) => a.id == id);
                        setState(() {
                          album = current;
                          scope = null;
                          assets = [];
                          page = 0;
                          more = true;
                          loading = true;
                        });
                        try {
                          final total = await current.assetCountAsync;
                          if (!mounted || request != generation) return;
                          count = total;
                          setState(() => loading = false);
                          await loadMore();
                        } catch (_) {
                          if (mounted && request == generation) {
                            setState(() {
                              loading = false;
                              error = tr(
                                'Unable to open this album.',
                                'تعذّر فتح هذا المجلد.',
                              );
                            });
                          }
                        }
                      },
              ),
            ),
          if (limited)
            TextButton(
              onPressed: selecting
                  ? null
                  : () async {
                      await PhotoManager.presentLimited(type: type);
                      if (mounted) loadAlbums();
                    },
              child: Text(
                tr(
                  'Limited access · choose more media',
                  'وصول محدود · اختيار وسائط إضافية',
                ),
              ),
            ),
          if (denied)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                    tr(
                      'Allow media access to browse your albums. You can also use the Files picker.',
                      'اسمح بالوصول للوسائط لتصفح مجلداتك. ويمكنك استخدام منتقي الملفات.',
                    ),
                  ),
                  TextButton(
                    onPressed: PhotoManager.openSetting,
                    child: Text(tr('Open settings', 'فتح الإعدادات')),
                  ),
                ],
              ),
            ),
          if (error.isNotEmpty)
            Padding(padding: const EdgeInsets.all(14), child: Text(error)),
          if (loading || selecting) const LinearProgressIndicator(),
          if (!loading && assets.isEmpty && !denied)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                tr(
                  'No accessible media in this album.',
                  'لا توجد وسائط متاحة في هذا المجلد.',
                ),
              ),
            ),
          Expanded(
            child: GridView.builder(
              controller: scroll,
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 150,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: .83,
              ),
              itemCount: assets.length,
              itemBuilder: (context, index) {
                final asset = assets[index];
                final selected = chosen.containsKey(asset.id);
                return Semantics(
                  selected: selected,
                  button: true,
                  label: asset.title ?? tr('Media', 'وسائط'),
                  child: InkWell(
                    onTap: selecting
                        ? null
                        : () => setState(() {
                            if (selected) {
                              chosen.remove(asset.id);
                            } else {
                              chosen[asset.id] = asset;
                            }
                          }),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xff171c16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? const Color(0xffb2ff40)
                              : const Color(0xff30382b),
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(10),
                                  ),
                                  child: MediaThumbnail(
                                    key: ValueKey(asset.id),
                                    asset: asset,
                                  ),
                                ),
                                Positioned(
                                  top: 5,
                                  right: 5,
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: selected
                                          ? const Color(0xffb2ff40)
                                          : Colors.black54,
                                      border: Border.all(color: Colors.white70),
                                    ),
                                    child: selected
                                        ? const AirIcon(
                                            Icons.check,
                                            size: 18,
                                            color: Colors.black,
                                          )
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              asset.title ?? tr('Media', 'وسائط'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: chosen.isEmpty || selecting
                      ? null
                      : () => Navigator.pop(context, chosen.values.toList()),
                  child: Text(
                    tr(
                      'Add ${chosen.length} selected',
                      'إضافة ${chosen.length} محدد',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail({super.key, required this.asset});
  final AssetEntity asset;
  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  late final Future<Uint8List?> bytes = widget.asset
      .thumbnailDataWithSize(const ThumbnailSize.square(180))
      .catchError((_) => null);
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: bytes,
    builder: (_, snapshot) => snapshot.hasData
        ? Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
          )
        : Center(
            child: AirIcon(
              widget.asset.type == AssetType.audio
                  ? Icons.music_note_outlined
                  : widget.asset.type == AssetType.video
                  ? Icons.videocam_outlined
                  : Icons.photo_library_outlined,
              size: 36,
            ),
          ),
  );
}
