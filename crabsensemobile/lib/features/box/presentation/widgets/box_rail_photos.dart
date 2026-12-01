// 2026-11-30 01:12 (+07): "Ảnh đã chụp" qua khung ray trong màn camera của hộp.
// Nhân viên chỉ xem; máy chủ chỉ trả ảnh của khu được phân công.
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../../data/models/rail_photo.dart';

class BoxRailPhotos extends StatefulWidget {
  const BoxRailPhotos({
    required this.boxId,
    this.reloadToken = 0,
    this.api,
    super.key,
  });

  final String boxId;

  /// Đổi số này để tải lại danh sách ảnh.
  final int reloadToken;
  final ApiClient? api;

  @override
  State<BoxRailPhotos> createState() => _BoxRailPhotosState();
}

class _BoxRailPhotosState extends State<BoxRailPhotos> {
  static const _kept = 40;

  late final ApiClient _api = widget.api ?? sl<ApiClient>();
  final Map<String, Future<Uint8List>> _files = {};

  List<RailPhoto> _photos = const [];
  bool _loading = true;
  String? _error;
  DateTime? _from;
  DateTime? _to;

  /// Null là luôn theo ảnh mới nhất.
  String? _selected;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BoxRailPhotos old) {
    super.didUpdateWidget(old);
    if (old.boxId != widget.boxId) {
      _photos = const [];
      _selected = null;
      _load();
    } else if (old.reloadToken != widget.reloadToken) {
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await _api.safeGet<dynamic>(
      ApiConstants.media,
      queryParameters: {'category': 'image', 'boxId': widget.boxId},
    );
    if (!mounted || request != _request) return;
    var photos = _photos;
    var error = result.failure?.message;
    if (error == null) {
      try {
        photos = railPhotosFrom(result.data.data);
      } on FormatException catch (e) {
        error = e.message;
      }
    }
    setState(() {
      _loading = false;
      _error = error;
      _photos = photos;
    });
  }

  /// Ảnh nằm sau đăng nhập nên tải qua ApiClient; giữ lại vài chục ảnh gần nhất.
  Future<Uint8List> _file(String id) {
    final held = _files[id];
    if (held != null) return held;
    final future = _download(id);
    _files[id] = future;
    if (_files.length > _kept) _files.remove(_files.keys.first);
    return future;
  }

  Future<Uint8List> _download(String id) async {
    try {
      final response = await _api.get<List<int>>(
        ApiConstants.mediaContent(id),
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) throw StateError('Ảnh rỗng.');
      return Uint8List.fromList(bytes);
    } catch (_) {
      // Bỏ lần tải hỏng để bấm thử lại được.
      _files.remove(id);
      rethrow;
    }
  }

  Future<void> _pickDay({required bool isFrom}) async {
    final today = DateTime.now();
    final lower = isFrom ? DateTime(2020) : (_from ?? DateTime(2020));
    final upper = isFrom ? (_to ?? today) : today;
    var start = (isFrom ? _from : _to) ?? upper;
    if (start.isBefore(lower)) start = lower;
    if (start.isAfter(upper)) start = upper;
    final picked = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: lower,
      lastDate: upper,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _from = picked;
      } else {
        _to = picked;
      }
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = railPhotosBetween(_photos, _from, _to);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: homeCardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Ảnh đã chụp',
                  style: TextStyle(
                    color: kHomeTextMain,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Tải lại ảnh',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, color: kHomePrimaryDark),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _dayChip('Từ ngày', _from, isFrom: true),
              _dayChip('Đến ngày', _to, isFrom: false),
            ],
          ),
          const SizedBox(height: 10),
          if (_error != null) _errorBox(_error!),
          if (_loading && _photos.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(color: kHomePrimary),
              ),
            )
          else if (shown.isEmpty)
            if (_error == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  _photos.isEmpty
                      // 2026-12-01 10:18 (+07): nói rõ khi nào nhân viên mở được ảnh.
                      ? 'Chưa có ảnh khung ray để xem. Ảnh chỉ mở khi bạn đang '
                            'được giao kiểm tra hộp này.'
                      : 'Không có ảnh trong khoảng ngày này.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kHomeTextSub),
                ),
              )
            else
              const SizedBox.shrink()
          else
            ..._viewer(shown),
        ],
      ),
    );
  }

  Widget _dayChip(String label, DateTime? day, {required bool isFrom}) {
    String two(int v) => v.toString().padLeft(2, '0');
    return InputChip(
      avatar: const Icon(Icons.calendar_today_outlined, size: 16),
      label: Text(
        day == null
            ? label
            : '$label: ${two(day.day)}/${two(day.month)}/${day.year}',
      ),
      onPressed: () => _pickDay(isFrom: isFrom),
      onDeleted: day == null
          ? null
          : () => setState(() {
              if (isFrom) {
                _from = null;
              } else {
                _to = null;
              }
              _selected = null;
            }),
      deleteButtonTooltipMessage: 'Bỏ lọc',
    );
  }

  Widget _errorBox(String message) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
    decoration: BoxDecoration(
      color: CrabSenseColors.dangerLight,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(message, style: const TextStyle(color: kHomeTextMain)),
        ),
        TextButton(onPressed: _load, child: const Text('Thử lại')),
      ],
    ),
  );

  List<Widget> _viewer(List<RailPhoto> shown) {
    var index = shown.indexWhere((p) => p.id == _selected);
    if (index < 0) index = 0;
    final photo = shown[index];
    // Danh sách mới nhất trước: "ảnh trước" là ảnh cũ hơn.
    void show(int next) {
      if (next < 0 || next >= shown.length) return;
      setState(() => _selected = next == 0 ? null : shown[next].id);
    }

    return [
      AspectRatio(
        aspectRatio: 4 / 3,
        child: GestureDetector(
          onTap: () => _openFull(shown, index),
          onHorizontalDragEnd: (details) {
            final speed = details.primaryVelocity ?? 0;
            if (speed > 100) show(index + 1);
            if (speed < -100) show(index - 1);
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ColoredBox(
              color: Colors.black87,
              child: _RailPhotoView(
                key: ValueKey(photo.id),
                load: () => _file(photo.id),
              ),
            ),
          ),
        ),
      ),
      Row(
        children: [
          IconButton(
            tooltip: 'Ảnh trước',
            onPressed: index < shown.length - 1 ? () => show(index + 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              '${railPhotoTime(photo.takenAt)}\n'
              'Ảnh ${shown.length - index}/${shown.length}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kHomeTextMain,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Ảnh sau',
            onPressed: index > 0 ? () => show(index - 1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      SizedBox(
        height: 68,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: shown.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => Semantics(
            button: true,
            selected: i == index,
            label: 'Ảnh lúc ${railPhotoTime(shown[i].takenAt)}',
            child: GestureDetector(
              onTap: () => show(i),
              child: Container(
                width: 88,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: i == index ? kHomePrimaryDark : kHomeBorder,
                    width: i == index ? 2 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _RailPhotoView(
                    key: ValueKey(shown[i].id),
                    load: () => _file(shown[i].id),
                    fit: BoxFit.cover,
                    cacheWidth: 240,
                    small: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  Future<void> _openFull(List<RailPhoto> shown, int index) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            _RailPhotoFullScreen(photos: shown, initial: index, file: _file),
      ),
    );
  }
}

/// Một ảnh tải từ máy chủ, có trạng thái đang tải và lỗi.
class _RailPhotoView extends StatefulWidget {
  const _RailPhotoView({
    required this.load,
    this.fit = BoxFit.contain,
    this.cacheWidth,
    this.small = false,
    super.key,
  });

  final Future<Uint8List> Function() load;
  final BoxFit fit;
  final int? cacheWidth;
  final bool small;

  @override
  State<_RailPhotoView> createState() => _RailPhotoViewState();
}

class _RailPhotoViewState extends State<_RailPhotoView> {
  late Future<Uint8List> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null) {
          return Image.memory(
            bytes,
            fit: widget.fit,
            width: double.infinity,
            height: double.infinity,
            cacheWidth: widget.cacheWidth,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _failed(),
          );
        }
        if (snapshot.hasError) return _failed();
        return const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: kHomePrimary,
            ),
          ),
        );
      },
    );
  }

  Widget _failed() {
    if (widget.small) {
      return const Center(
        child: Icon(Icons.broken_image_outlined, color: kHomeTextHint),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, color: Colors.white70),
          const Text(
            'Không tải được ảnh',
            style: TextStyle(color: Colors.white70),
          ),
          TextButton(
            onPressed: () => setState(() {
              _future = widget.load();
            }),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Thử lại'),
          ),
        ],
      ),
    );
  }
}

/// Xem toàn màn hình: vuốt đổi ảnh, chụm hai ngón để phóng to.
class _RailPhotoFullScreen extends StatefulWidget {
  const _RailPhotoFullScreen({
    required this.photos,
    required this.initial,
    required this.file,
  });

  final List<RailPhoto> photos;
  final int initial;
  final Future<Uint8List> Function(String id) file;

  @override
  State<_RailPhotoFullScreen> createState() => _RailPhotoFullScreenState();
}

class _RailPhotoFullScreenState extends State<_RailPhotoFullScreen> {
  // Trang 0 là ảnh cũ nhất để vuốt sang phải là về ảnh cũ hơn.
  late final PageController _pages = PageController(
    initialPage: widget.photos.length - 1 - widget.initial,
  );
  late int _index = widget.initial;

  /// Đang phóng to thì khóa vuốt đổi ảnh để kéo xem được ảnh.
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.photos.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(railPhotoTime(widget.photos[_index].takenAt)),
      ),
      body: PageView.builder(
        controller: _pages,
        physics: _zoomed
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(),
        itemCount: count,
        onPageChanged: (page) => setState(() {
          _index = count - 1 - page;
          _zoomed = false;
        }),
        itemBuilder: (_, page) {
          final photo = widget.photos[count - 1 - page];
          return _ZoomablePhoto(
            key: ValueKey(photo.id),
            load: () => widget.file(photo.id),
            onZoomChanged: (zoomed) {
              if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
            },
          );
        },
      ),
    );
  }
}

class _ZoomablePhoto extends StatefulWidget {
  const _ZoomablePhoto({
    required this.load,
    required this.onZoomChanged,
    super.key,
  });

  final Future<Uint8List> Function() load;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends State<_ZoomablePhoto> {
  final _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: _zoom,
      maxScale: 6,
      onInteractionEnd: (_) =>
          widget.onZoomChanged(_zoom.value.getMaxScaleOnAxis() > 1.01),
      child: _RailPhotoView(load: widget.load),
    );
  }
}
