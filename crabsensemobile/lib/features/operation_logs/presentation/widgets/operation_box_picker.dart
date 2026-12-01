// 2026-12-01 13:57 (+07): chọn hộp bằng danh sách có sẵn thay cho ô gõ mã (máy chủ chỉ nhận Id hộp).
import 'package:flutter/material.dart';

import '../../../../app/theme.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../home/presentation/widgets/home_palette.dart';

class OperationBoxPicker extends StatefulWidget {
  const OperationBoxPicker({
    required this.value,
    required this.decoration,
    required this.onChanged,
    super.key,
  });

  /// Các Id hộp đã chọn, cách nhau bằng dấu phẩy.
  final String value;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;

  @override
  State<OperationBoxPicker> createState() => _OperationBoxPickerState();
}

class _OperationBoxPickerState extends State<OperationBoxPicker> {
  List<Map<String, dynamic>> _boxes = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String _text(Map<String, dynamic> map, String key) =>
      map[key]?.toString() ?? '';

  List<String> get _selected => widget.value
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Map<String, dynamic>? _find(String key) {
    final wanted = key.toLowerCase();
    for (final box in _boxes) {
      if (_text(box, 'id').toLowerCase() == wanted ||
          _text(box, 'code').toLowerCase() == wanted) {
        return box;
      }
    }
    return null;
  }

  String _label(Map<String, dynamic> box) => [
        _text(box, 'code'),
        if (_text(box, 'rowName').isNotEmpty) _text(box, 'rowName'),
        if (_text(box, 'areaName').isNotEmpty) _text(box, 'areaName'),
      ].join(' · ');

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await sl<ApiClient>().safeGet<dynamic>(ApiConstants.boxesOverview);
    if (!mounted) return;
    final body = res.failure == null ? res.data.data : null;
    final data = body is Map ? body['data'] : null;
    final items = data is Map ? data['items'] : null;
    setState(() {
      _loading = false;
      if (items is! List) {
        _error = res.failure?.message ?? 'Không đọc được danh sách hộp.';
        return;
      }
      _boxes = items
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    });
    // Màn trước có thể đưa mã hộp: đổi sang Id để máy chủ nhận.
    final ids = _selected
        .map((key) => _find(key) == null ? key : _text(_find(key)!, 'id'))
        .join(',');
    if (ids != _selected.join(',')) widget.onChanged(ids);
  }

  Future<void> _open() async {
    final picked = {..._selected};
    var search = '';
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kHomeBg,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) {
          final shown = _boxes
              .where((box) => _label(box).toLowerCase().contains(search))
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheet).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(sheet).size.height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Tìm theo mã hộp hoặc dãy',
                      ),
                      onChanged: (v) =>
                          update(() => search = v.trim().toLowerCase()),
                    ),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? const Center(child: Text('Không có hộp phù hợp.'))
                        : ListView.builder(
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final id = _text(shown[i], 'id');
                              return CheckboxListTile(
                                value: picked.contains(id),
                                title: Text(_label(shown[i])),
                                onChanged: (on) => update(() {
                                  if (on ?? false) {
                                    picked.add(id);
                                  } else {
                                    picked.remove(id);
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheet, true),
                        child: Text('Xong · ${picked.length} hộp'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (done == true && mounted) widget.onChanged(picked.join(','));
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: _boxes.isEmpty ? null : _open,
          child: InputDecorator(
            decoration: widget.decoration.copyWith(
              suffixIcon: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const Icon(Icons.checklist_rounded, color: kHomeBlueLight),
            ),
            child: selected.isEmpty
                ? const Text(
                    'Chọn hộp',
                    style: TextStyle(color: CrabSenseColors.textDisabled),
                  )
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final key in selected)
                        InputChip(
                          label: Text(
                            _find(key) == null ? key : _text(_find(key)!, 'code'),
                          ),
                          onDeleted: () => widget.onChanged(
                            selected.where((e) => e != key).join(','),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        if (_error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  _error!,
                  style: const TextStyle(color: CrabSenseColors.error, fontSize: 12),
                ),
              ),
              TextButton(onPressed: _load, child: const Text('Tải lại')),
            ],
          ),
      ],
    );
  }
}
