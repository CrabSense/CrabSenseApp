import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/theme.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../bloc/harvest_bloc.dart';
import '../bloc/harvest_event.dart';
import '../bloc/harvest_state.dart';

/// 2026-12-01 13:50 (+07): hộp đang có cua trong khu được phân công. Chọn hộp thì
/// phiếu tự lấy đúng cua của hộp, vì máy chủ ghi thu hoạch theo mã cua.
class HarvestBoxPicker extends StatefulWidget {
  const HarvestBoxPicker({
    required this.state,
    required this.decoration,
    required this.onScan,
    super.key,
  });

  final HarvestFormState state;
  final InputDecoration decoration;
  final VoidCallback onScan;

  @override
  State<HarvestBoxPicker> createState() => _HarvestBoxPickerState();
}

class _HarvestBoxPickerState extends State<HarvestBoxPicker> {
  List<Map<String, dynamic>> _boxes = [];
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String _text(Map<String, dynamic> map, String key) =>
      map[key]?.toString() ?? '';

  static double? _number(dynamic value) {
    final parsed = value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  /// Hộp đang chọn trong phiếu: mở từ màn khác có thể đưa mã hộp hoặc Id hộp.
  Map<String, dynamic>? get _current {
    final keys = [widget.state.boxGuid, widget.state.boxId]
        .whereType<String>()
        .map((k) => k.trim().toLowerCase())
        .where((k) => k.isNotEmpty)
        .toSet();
    for (final box in _boxes) {
      if (keys.contains(_text(box, 'id').toLowerCase()) ||
          keys.contains(_text(box, 'code').toLowerCase())) {
        return box;
      }
    }
    return null;
  }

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
          .where((box) => (_number(box['crabCount']) ?? 0) > 0)
          .toList();
    });
    final box = _current;
    if (box != null &&
        ((widget.state.crabId ?? '').isEmpty ||
            widget.state.boxId != _text(box, 'code'))) {
      await _select(box, keepCrab: (widget.state.crabId ?? '').isNotEmpty);
    }
  }

  Future<void> _select(Map<String, dynamic> box, {bool keepCrab = false}) async {
    final request = ++_request;
    final bloc = context.read<HarvestBloc>();
    final id = _text(box, 'id');
    final farm = _text(box, 'farmName').isNotEmpty
        ? _text(box, 'farmName')
        : _text(box, 'areaName');
    var crabId = keepCrab ? widget.state.crabId : null;
    var weight = keepCrab ? widget.state.weightBefore : null;
    var length = keepCrab ? widget.state.lengthBefore : null;
    var width = keepCrab ? widget.state.widthBefore : null;

    void apply() => bloc.add(HarvestBoxSelected(
          boxCode: _text(box, 'code'),
          boxGuid: id,
          farmId: farm,
          crabId: crabId,
          weightBefore: weight,
          lengthBefore: length,
          widthBefore: width,
        ));

    apply(); // đổi hộp ngay để không gửi nhầm cua của hộp trước
    if (keepCrab) return;
    setState(() => _error = null);
    final res = await sl<ApiClient>().safeGet<dynamic>(ApiConstants.boxCrabs(id));
    if (!mounted || request != _request) return;
    final body = res.failure == null ? res.data.data : null;
    final list = body is Map ? body['data'] : null;
    if (list is! List || list.isEmpty || list.first is! Map) {
      setState(() => _error =
          res.failure?.message ?? 'Hộp này chưa có cua để thu hoạch.');
      return;
    }
    final crab = Map<String, dynamic>.from(list.first as Map);
    crabId = _text(crab, 'id');
    weight = _number(crab['weightGram']);
    length = _number(crab['carapaceLengthMm']);
    width = _number(crab['carapaceWidthMm']);
    apply();
  }

  String _label(Map<String, dynamic> box) {
    const conditions = {
      'premolt': 'sắp lột',
      'molting': 'đang lột',
      'softshell': 'vỏ mềm',
    };
    final row = _text(box, 'rowName');
    final condition = conditions[_text(box, 'crabCondition').toLowerCase()];
    return [
      _text(box, 'code'),
      if (row.isNotEmpty) row,
      if (condition != null) condition,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    // Không tải được danh sách vẫn thấy hộp được mở sẵn từ màn trước.
    final prefilled = current == null ? widget.state.boxId.trim() : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('box-${current?['id']}-$prefilled-${_boxes.length}'),
                initialValue: current != null
                    ? _text(current, 'id')
                    : (prefilled.isEmpty ? null : prefilled),
                isExpanded: true,
                dropdownColor: kHomeBg,
                style: const TextStyle(color: CrabSenseColors.textPrimary),
                decoration: widget.decoration,
                items: [
                  if (prefilled.isNotEmpty)
                    DropdownMenuItem(value: prefilled, child: Text(prefilled)),
                  for (final box in _boxes)
                    DropdownMenuItem(
                      value: _text(box, 'id'),
                      child: Text(_label(box), overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) {
                  for (final box in _boxes) {
                    if (_text(box, 'id') == id) _select(box);
                  }
                },
              ),
            ),
            IconButton(
              tooltip: 'Quét QR hộp',
              onPressed: widget.onScan,
              icon: const Icon(Icons.qr_code_scanner_rounded, color: kHomeBlueLight),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        if (!_loading && _error == null && _boxes.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Chưa có hộp nào đang nuôi cua trong khu của bạn.',
              style: TextStyle(color: CrabSenseColors.textSecondary),
            ),
          ),
        if (_error != null)
          Row(
            children: [
              Expanded(
                child: Text(_error!, style: const TextStyle(color: CrabSenseColors.error)),
              ),
              TextButton(onPressed: _load, child: const Text('Tải lại')),
            ],
          ),
      ],
    );
  }
}
