import 'package:flutter/material.dart';

import '../../../../app/routes.dart';
import '../../../../core/utils/app_back.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../widgets/box_rail_photos.dart';

/// Ảnh hộp do cam trên khung ray chụp. Không còn cam gắn một hộp.
class BoxCameraScreen extends StatefulWidget {
  const BoxCameraScreen({required this.boxId, super.key});

  final String boxId;

  @override
  State<BoxCameraScreen> createState() => _BoxCameraScreenState();
}

class _BoxCameraScreenState extends State<BoxCameraScreen> {
  int _photosReload = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kHomeBg,
      appBar: AppBar(
        title: const Text(
          'ẢNH KHUNG RAY',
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
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Cam trên thanh ray chạy tới hộp rồi chụp. Không còn cam gắn một hộp.',
            style: TextStyle(color: const Color(0xFF5A7184), height: 1.4),
          ),
          const SizedBox(height: 16),
          BoxRailPhotos(
            key: ValueKey(widget.boxId),
            boxId: widget.boxId,
            reloadToken: _photosReload,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => setState(() => _photosReload++),
            style: OutlinedButton.styleFrom(
              foregroundColor: kHomeCyan,
              side: BorderSide(color: kHomeCyan.withValues(alpha: 0.55)),
            ),
            child: const Text('Làm mới'),
          ),
        ],
      ),
    );
  }
}
