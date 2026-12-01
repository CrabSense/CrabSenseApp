import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/utils/app_back.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
// 2026-11-30 01:13 (+07): thêm mục ảnh chụp qua khung ray.
import '../widgets/box_rail_photos.dart';

/// Shows camera metadata / stream placeholder for a box, then its rail photos.
class BoxCameraScreen extends StatefulWidget {
  const BoxCameraScreen({required this.boxId, super.key});

  final String boxId;

  @override
  State<BoxCameraScreen> createState() => _BoxCameraScreenState();
}

class _BoxCameraScreenState extends State<BoxCameraScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = const {};
  // 2026-11-30 01:13 (+07): "Làm mới" tải lại cả danh sách ảnh.
  int _photosReload = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await sl<ApiClient>().safeGet<Map<String, dynamic>>(
      ApiConstants.boxCamera(widget.boxId),
    );
    if (!mounted) return;
    if (result.failure != null) {
      setState(() {
        _loading = false;
        _error = result.failure!.message;
      });
      return;
    }
    final body = result.data.data;
    Map<String, dynamic> data = {};
    if (body is Map<String, dynamic>) {
      if (body['data'] is Map<String, dynamic>) {
        data = body['data'] as Map<String, dynamic>;
      } else {
        data = body;
      }
    }
    setState(() {
      _loading = false;
      _data = data;
    });
  }

  void _refreshAll() {
    setState(() => _photosReload++);
    _load();
  }

  Future<void> _copyStream() async {
    final url = _data['streamUrl']?.toString();
    if (url == null || url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Đã sao chép địa chỉ video')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kHomeBg,
      appBar: AppBar(
        title: const Text(
          'CAMERA CỦA HỘP',
          style: TextStyle(
            color: kHomePrimaryDark,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
        backgroundColor: kHomeBg,
        foregroundColor: kHomeBlueLight,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => appBack(context, fallback: RoutePaths.boxes),
        ),
      ),
      // 2026-11-30 01:13 (+07): ảnh đã chụp vẫn xem được khi phần camera đang tải hoặc lỗi.
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ..._liveCamera(),
          const SizedBox(height: 16),
          BoxRailPhotos(
            key: ValueKey(widget.boxId),
            boxId: widget.boxId,
            reloadToken: _photosReload,
          ),
        ],
      ),
    );
  }

  List<Widget> _liveCamera() {
    if (_loading) {
      return const [
        SizedBox(
          height: 220,
          child: Center(child: CircularProgressIndicator(color: kHomeCyan)),
        ),
      ];
    }
    if (_error != null) {
      return [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: homeCardDecoration(radius: 16),
          child: Column(
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kHomeTextMain),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _refreshAll,
                style: FilledButton.styleFrom(backgroundColor: kHomeBlue),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      ];
    }
    final status = (_data['status'] ?? '').toString().toLowerCase();
    final message = (_data['message'] ?? '').toString();
    // 2026-12-01 10:18 (+07): chỉ coi là có camera trực tiếp khi hộp có thiết bị camera; ảnh đã lưu
    // không phải luồng video, đường dẫn tệp trên máy chủ không được hiện ra.
    final hasCamera = (_data['deviceId']?.toString() ?? '').isNotEmpty;
    final device = hasCamera
        ? (_data['deviceCode'] ?? '—').toString()
        : 'Chưa gắn camera';
    final address = hasCamera ? _data['streamUrl']?.toString() ?? '' : '';
    final stream = address.contains('://') ? address : '';
    final snapshot = _data['snapshotUrl']?.toString() ?? '';
    final online = hasCamera && status == 'online';
    final statusText = !hasCamera
        ? 'Chưa có camera trực tiếp'
        : switch (status) {
            'online' => 'Đang kết nối',
            'maintenance' => 'Đang bảo trì',
            'error' => 'Camera báo lỗi',
            _ => 'Mất kết nối',
          };
    return [
      Container(
        height: 220,
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kHomeBorderBlue.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(color: kHomeBlue.withValues(alpha: 0.18), blurRadius: 14),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: _buildPreview(online, hasCamera, snapshot, stream),
      ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: homeCardDecoration(radius: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _metaRow('Thiết bị', device),
            const SizedBox(height: 8),
            _metaRow('Trạng thái', statusText),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(message, style: TextStyle(color: const Color(0xFF5A7184))),
            ],
            if (stream.isNotEmpty) ...[
              const SizedBox(height: 12),
              SelectableText(
                stream,
                style: TextStyle(fontSize: 12, color: const Color(0xFF5A7184)),
              ),
            ],
          ],
        ),
      ),
      if (stream.isNotEmpty) ...[
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _copyStream,
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Sao chép địa chỉ video'),
          style: FilledButton.styleFrom(
            backgroundColor: kHomePrimaryDark,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(46),
          ),
        ),
      ],
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: _refreshAll,
        style: OutlinedButton.styleFrom(
          foregroundColor: kHomePrimaryDark,
          side: BorderSide(color: kHomePrimaryDark.withValues(alpha: 0.55)),
        ),
        child: const Text('Làm mới'),
      ),
    ];
  }

  Widget _metaRow(String label, String value) {
    return Row(
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            color: const Color(0xFF5A7184),
            fontWeight: FontWeight.w600,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: kHomeTextMain,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(
    bool online,
    bool hasCamera,
    String snapshot,
    String stream,
  ) {
    final imageUrl = snapshot.isNotEmpty
        ? snapshot
        : (stream.startsWith('http') &&
                  !stream.contains('stream.crabsense.local') &&
                  !stream.contains('.m3u8')
              ? stream
              : '');

    if (imageUrl.startsWith('http')) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            imageUrl,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _statusIcon(online, hasCamera),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white24),
              ),
              child: const Text(
                'Ảnh xem trước',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        ],
      );
    }
    return _statusIcon(online, hasCamera);
  }

  // 2026-12-01 10:18 (+07): chữ và biểu tượng sáng trên nền đen.
  Widget _statusIcon(bool online, bool hasCamera) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          online ? Icons.videocam : Icons.videocam_off,
          color: online ? Colors.white : Colors.white70,
          size: 48,
        ),
        const SizedBox(height: 8),
        Text(
          !hasCamera
              ? 'Chưa có camera trực tiếp'
              : online
              ? 'Camera đang kết nối'
              : 'Camera đang mất kết nối',
          style: const TextStyle(color: Colors.white),
        ),
      ],
    ),
  );
}
