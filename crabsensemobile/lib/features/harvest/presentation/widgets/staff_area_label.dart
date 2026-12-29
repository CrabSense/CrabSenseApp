import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

class StaffAreaLabel extends StatefulWidget {
  const StaffAreaLabel({super.key, required this.areaId});

  final String areaId;

  @override
  State<StaffAreaLabel> createState() => _StaffAreaLabelState();
}

class _StaffAreaLabelState extends State<StaffAreaLabel> {
  late Future<String> _name = _loadName();

  @override
  void didUpdateWidget(covariant StaffAreaLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.areaId != oldWidget.areaId) _name = _loadName();
  }

  Future<String> _loadName() async {
    final response = await sl<ApiClient>().get<dynamic>(
      '/farming-areas/${widget.areaId}',
    );
    final body = response.data;
    final data = body is Map && (body['success'] ?? body['Success']) != false
        ? body['data'] ?? body['Data']
        : null;
    if (data is Map) {
      for (final key in ['name', 'Name', 'code', 'Code']) {
        final value = data[key]?.toString().trim() ?? '';
        if (value.isNotEmpty) return value;
      }
    }
    throw StateError('Không tải được tên khu nuôi.');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _name,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      final label = loading
          ? 'Đang tải tên khu…'
          : snapshot.data ?? 'Tên khu chưa tải được';
      return Row(
        children: [
          Expanded(
            child: Text('Khu nuôi: $label',
                style: Theme.of(context).textTheme.titleSmall),
          ),
          if (!loading && snapshot.hasError)
            TextButton(
              onPressed: () => setState(() => _name = _loadName()),
              child: const Text('Thử lại'),
            ),
        ],
      );
    },
  );
}
