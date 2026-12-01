import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

/// Uses existing authenticated, camera/box-linked media; never fabricates a
/// detection or infers runtime health from historical results.
class AiInferenceJobsDialog extends StatefulWidget {
  const AiInferenceJobsDialog({super.key});

  @override
  State<AiInferenceJobsDialog> createState() => _AiInferenceJobsDialogState();
}

class _AiInferenceJobsDialogState extends State<AiInferenceJobsDialog> {
  // 2026-12-01 13:48 (+07): chọn ảnh và dịch vụ AI từ danh sách của hệ thống, không gõ mã.
  final _form = GlobalKey<FormState>();
  List<Map<String, dynamic>> _images = [];
  String? _mediaId;
  String? _serviceId;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _jobs = [];
  Map<String, dynamic>? _selected;
  Map<String, dynamic>? _detection;
  static const _endpoint = '/ai/inference/jobs';
  static final _guid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _data(dynamic body) {
    if (body is! Map || body['success'] == false || body['data'] is! Map) {
      throw Exception('Phản hồi AI không hợp lệ');
    }
    return Map<String, dynamic>.from(body['data'] as Map);
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await operation();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    await _fetchImages();
    await _fetchJobs();
  });

  Future<void> _fetchImages() async {
    final res = await sl<ApiClient>().safeGet<dynamic>('$_endpoint/options');
    if (res.failure != null) throw Exception(res.failure!.message);
    final items = _data(res.data.data)['images'];
    if (items is! List) throw Exception('Thiếu danh sách ảnh cho AI');
    if (!mounted) return;
    setState(() {
      _images = items.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList();
      _pickImage(_images.any((i) => i['mediaId'] == _mediaId) ? _mediaId : null);
    });
  }

  List<Map<String, dynamic>> _servicesOf(String? mediaId) {
    for (final image in _images) {
      if (image['mediaId'] != mediaId) continue;
      final services = image['services'];
      if (services is! List) break;
      return services.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList();
    }
    return [];
  }

  /// Chỉ một dịch vụ sẵn sàng thì chọn luôn.
  void _pickImage(String? mediaId) {
    _mediaId = mediaId;
    final services = _servicesOf(mediaId);
    if (services.any((s) => s['id'] == _serviceId)) return;
    _serviceId = services.length == 1 ? services.first['id'].toString() : null;
  }

  String _imageLabel(Map<String, dynamic> image) {
    final taken = DateTime.tryParse(image['createdAt']?.toString() ?? '');
    final when = taken == null ? '' : ' · ${DateFormat('dd/MM HH:mm').format(taken.toLocal())}';
    return 'Hộp ${image['boxCode']} · ${image['deviceCode']}$when';
  }

  Future<void> _fetchJobs() async {
    final res = await sl<ApiClient>().safeGet<dynamic>(
      _endpoint, queryParameters: {'pageSize': 25},
    );
    if (res.failure != null) throw Exception(res.failure!.message);
    final data = _data(res.data.data);
    final items = data['items'];
    if (items is! List) throw Exception('Thiếu danh sách job AI');
    if (!mounted) return;
    setState(() => _jobs = items.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList());
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await _run(() async {
      final res = await sl<ApiClient>().safePost<dynamic>(
        _endpoint,
        data: {
          'mediaId': _mediaId,
          if (_serviceId != null) 'aiServiceId': _serviceId,
        },
      );
      if (res.failure != null) throw Exception(res.failure!.message);
      final job = _data(res.data.data);
      if (!mounted) return;
      setState(() { _selected = job; _detection = null; });
      await _fetchJobs();
    });
  }

  Future<void> _detail(String id) => _run(() async {
    if (!_guid.hasMatch(id)) throw Exception('Job ID không hợp lệ');
    final res = await sl<ApiClient>().safeGet<dynamic>('$_endpoint/$id');
    if (res.failure != null) throw Exception(res.failure!.message);
    final data = _data(res.data.data);
    final job = data['job'];
    if (job is! Map) throw Exception('Thiếu thông tin job AI');
    if (!mounted) return;
    setState(() {
      _selected = Map<String, dynamic>.from(job);
      final detection = data['detection'];
      _detection = detection is Map ? Map<String, dynamic>.from(detection) : null;
    });
  });

  @override
  Widget build(BuildContext context) {
    final job = _selected;
    final detection = _detection;
    final services = _servicesOf(_mediaId);
    return AlertDialog(
      title: const Text('Phân tích AI từ ảnh'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Chọn ảnh đã chụp của một hộp trong khu bạn phụ trách.'),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('image-$_mediaId-${_images.length}'),
                  initialValue: _mediaId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ảnh cần phân tích'),
                  items: [
                    for (final image in _images)
                      DropdownMenuItem(
                        value: image['mediaId'].toString(),
                        child: Text(_imageLabel(image), overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _busy ? null : (id) => setState(() => _pickImage(id)),
                  validator: (id) => id == null ? 'Chọn ảnh' : null,
                ),
                if (!_busy && _images.isEmpty && _error == null)
                  const Text('Chưa có ảnh nào gắn với hộp và camera.'),
                if (services.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey('service-$_mediaId-$_serviceId'),
                    initialValue: _serviceId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Dịch vụ AI'),
                    items: [
                      for (final service in services)
                        DropdownMenuItem(
                          value: service['id'].toString(),
                          child: Text(service['name'].toString(), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _busy ? null : (id) => setState(() => _serviceId = id),
                    validator: (id) => id == null ? 'Chọn dịch vụ AI' : null,
                  ),
                if (_mediaId != null && services.isEmpty)
                  const Text('Chưa có dịch vụ AI sẵn sàng cho camera của ảnh này. Báo Quản trị hệ thống.'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy || services.isEmpty ? null : _submit,
                  child: const Text('Gửi yêu cầu'),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                if (job != null) ...[
                  const SizedBox(height: 12),
                  Text('Job: ${job['id']}'),
                  Text('Trạng thái: ${job['status']} · Model: ${job['modelVersion']}'),
                  if (job['error'] != null) Text(job['error'].toString()),
                  if (detection != null)
                    Text('Kết quả: ${detection['detectionType']} · Confidence: ${detection['confidence']}'),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _detail(job['id'].toString()),
                    child: const Text('Cập nhật kết quả job'),
                  ),
                ],
                const Divider(),
                Text('Job gần đây (${_jobs.length})'),
                for (final item in _jobs)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${item['status']} · ${item['modelVersion']}'),
                    subtitle: Text(item['id'].toString()),
                    onTap: _busy ? null : () => _detail(item['id'].toString()),
                  ),
                if (!_busy && _jobs.isEmpty) const Text('Chưa có job.'),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : _load, child: const Text('Làm mới')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng')),
      ],
    );
  }
}
