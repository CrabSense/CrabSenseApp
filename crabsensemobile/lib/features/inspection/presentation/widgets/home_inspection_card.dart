// 2026-12-01 10:18 (+07): thẻ trên trang chủ: việc kiểm tra đang chờ, sắp đến hạn và đã xong trong ngày.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../../data/box_inspection_api.dart';
import '../../data/models/box_inspection.dart';

class HomeInspectionCard extends StatefulWidget {
  const HomeInspectionCard({this.api, this.reloadToken, super.key});

  final BoxInspectionApi? api;

  /// Đổi giá trị này để tải lại, ví dụ khi trang chủ làm mới.
  final Object? reloadToken;

  @override
  State<HomeInspectionCard> createState() => _HomeInspectionCardState();
}

class _HomeInspectionCardState extends State<HomeInspectionCard> {
  late final BoxInspectionApi _api =
      widget.api ?? BoxInspectionApi(sl<ApiClient>());

  List<BoxInspection>? _items;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(HomeInspectionCard old) {
    super.didUpdateWidget(old);
    if (old.reloadToken != widget.reloadToken) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final items = await _api.list();
      if (!mounted || request != _request) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } on BoxInspectionError catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final now = DateTime.now();
    final summary = items == null
        ? (_error == null ? 'Đang tải...' : 'Chưa tải được. Bấm để thử lại.')
        : [
            'Đang chờ ${items.where((x) => x.isOpen).length}',
            'Sắp đến hạn ${items.where((x) => x.isDueSoon(now)).length}',
            'Quá hạn ${items.where((x) => x.isOverdue(now)).length}',
            'Xong hôm nay ${items.where((x) => x.isDoneOn(now)).length}',
          ].join(' · ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await context.push(RoutePaths.boxInspections);
          if (mounted) await _load();
        },
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: homeCardDecoration(radius: 16),
          child: Row(
            children: [
              const Icon(Icons.fact_check_outlined, color: kHomePrimaryDark),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Việc kiểm tra được giao',
                      style: TextStyle(
                        color: kHomeTextMain,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      summary,
                      style: const TextStyle(
                        color: kHomeTextSub,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: kHomeTextSub),
            ],
          ),
        ),
      ),
    );
  }
}
