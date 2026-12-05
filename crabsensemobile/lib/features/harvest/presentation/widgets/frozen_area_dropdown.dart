import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

class FrozenAreaDropdown extends StatefulWidget {
  const FrozenAreaDropdown({
    super.key,
    required this.areaIds,
    required this.selectedAreaId,
    required this.onChanged,
  });

  final List<String> areaIds;
  final String selectedAreaId;
  final ValueChanged<String> onChanged;

  @override
  State<FrozenAreaDropdown> createState() => _FrozenAreaDropdownState();
}

class _FrozenAreaDropdownState extends State<FrozenAreaDropdown> {
  final _api = sl<ApiClient>();
  final Map<String, String> _names = {};
  int _failedLookups = 0;

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  @override
  void didUpdateWidget(covariant FrozenAreaDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.areaIds
            .toSet()
            .difference(widget.areaIds.toSet())
            .isNotEmpty ||
        widget.areaIds
            .toSet()
            .difference(oldWidget.areaIds.toSet())
            .isNotEmpty) {
      _loadNames();
    }
  }

  Future<void> _loadNames() async {
    final missingIds = widget.areaIds
        .toSet()
        .where((id) => !_names.containsKey(id))
        .toList();
    if (missingIds.isEmpty) {
      return;
    }

    final names = <String, String>{};
    var failedLookups = 0;
    await Future.wait(
      missingIds.map((id) async {
        try {
          final response = await _api.get<dynamic>('/farming-areas/$id');
          final body = response.data;
          if (body is! Map || (body['success'] ?? body['Success']) == false) {
            throw StateError('Không nhận được thông tin tên khu.');
          }
          final data = body['data'] ?? body['Data'];
          if (data is! Map) {
            throw StateError('Không nhận được thông tin tên khu.');
          }
          final name =
              (data['name'] ?? data['Name'] ?? data['code'] ?? data['Code'])
                  ?.toString()
                  .trim();
          if (name == null || name.isEmpty) {
            throw StateError('API không trả về tên khu.');
          }
          names[id] = name;
        } on Object {
          failedLookups++;
        }
      }),
    );

    if (!mounted) {
      return;
    }
    setState(() {
      _names.addAll(names);
      _failedLookups = failedLookups;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<String>(
        initialValue: widget.selectedAreaId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Khu nuôi'),
        items: [
          for (final areaId in widget.areaIds)
            DropdownMenuItem(
              value: areaId,
              child: Text(
                _names[areaId] ??
                    (_failedLookups > 0
                        ? 'Tên khu chưa tải được'
                        : 'Đang tải tên khu...'),
              ),
            ),
        ],
        onChanged: (areaId) {
          if (areaId != null) {
            widget.onChanged(areaId);
          }
        },
      ),
      if (_failedLookups > 0)
        Row(
          children: [
            Expanded(
              child: Text(
                'Không tải được tên của $_failedLookups khu nuôi.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            TextButton(onPressed: _loadNames, child: const Text('Thử lại')),
          ],
        ),
    ],
  );
}
