import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;

Future<XFile?> captureHarvestPhoto(BuildContext context, {double? maxWidth}) {
  // Trên Web, ImagePicker dùng ô chọn tệp và Chrome máy tính có thể bỏ qua capture.
  if (kIsWeb) {
    return showDialog<XFile>(
      context: context,
      builder: (_) => const _HarvestCameraDialog(),
    );
  }
  return ImagePicker().pickImage(
    source: ImageSource.camera,
    imageQuality: 80,
    maxWidth: maxWidth,
  );
}

class _HarvestCameraDialog extends StatefulWidget {
  const _HarvestCameraDialog();

  @override
  State<_HarvestCameraDialog> createState() => _HarvestCameraDialogState();
}

class _HarvestCameraDialogState extends State<_HarvestCameraDialog> {
  CameraController? _camera;
  String? _error;
  bool _takingPhoto = false;

  @override
  void initState() {
    super.initState();
    unawaited(_startCamera());
  }

  Future<void> _startCamera() async {
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() => _error = 'Không tìm thấy camera trên thiết bị.');
        return;
      }
      final camera =
          cameras
              .where(
                (camera) => camera.lensDirection == CameraLensDirection.back,
              )
              .firstOrNull ??
          cameras.first;
      controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } catch (_) {
      if (controller != null) await controller.dispose();
      if (mounted) {
        setState(
          () => _error =
              'Không mở được camera. Hãy kiểm tra camera và quyền truy cập của trình duyệt.',
        );
      }
    }
  }

  Future<void> _takePhoto() async {
    final camera = _camera;
    if (camera == null || _takingPhoto) return;
    setState(() {
      _takingPhoto = true;
      _error = null;
    });
    try {
      final photo = await camera.takePicture();
      if (mounted) Navigator.pop(context, photo);
    } catch (_) {
      if (mounted) {
        setState(() {
          _takingPhoto = false;
          _error = 'Không chụp được ảnh. Hãy thử lại.';
        });
      }
    }
  }

  @override
  void dispose() {
    final camera = _camera;
    if (camera != null) unawaited(camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return AlertDialog(
      title: const Text('Chụp ảnh minh chứng'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (camera != null)
                CameraPreview(camera)
              else if (_error == null)
                const CircularProgressIndicator(),
              if (_error case final message?)
                Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _takingPhoto ? null : () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton.icon(
          onPressed: camera != null && !_takingPhoto ? _takePhoto : null,
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Chụp'),
        ),
      ],
    );
  }
}
