import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../widgets/frozen_area_dropdown.dart';
import '../widgets/harvest_app_bar.dart';
import '../widgets/frozen_outbound_card.dart';
import '../widgets/frozen_dispatch_card.dart';

class FrozenOutboundScreen extends StatefulWidget {
  const FrozenOutboundScreen({
    super.key,
    this.initialTargetId,
    this.targetAreaId,
    this.dispatchTarget = false,
  });

  final String? initialTargetId;
  final String? targetAreaId;
  final bool dispatchTarget;

  @override
  State<FrozenOutboundScreen> createState() => _FrozenOutboundScreenState();
}

class _FrozenOutboundScreenState extends State<FrozenOutboundScreen> {
  String? _areaId;

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    if (authState is! Authenticated ||
        authState.user.role != UserRole.farmStaff) {
      return const Scaffold(
        body: Center(
          child: Text('Chỉ Staff mới có quyền truy cập màn hình xuất kho.'),
        ),
      );
    }

    final areaIds = authState.user.assignedFarmIds.toSet().toList()..sort();
    if (areaIds.isEmpty) {
      return Scaffold(
        appBar: buildHarvestAppBar(context, title: 'Xuất kho đông lạnh'),
        body: const Center(
          child: Text('Tài khoản chưa được phân công khu nuôi.'),
        ),
      );
    }

    final targetId = widget.initialTargetId;
    final targetAreaId = widget.targetAreaId;
    if (targetId != null && !areaIds.contains(targetAreaId)) {
      return Scaffold(
        appBar: buildHarvestAppBar(context, title: 'Xuất kho đông lạnh'),
        body: const Center(
          child: Text('Bạn không có quyền truy cập khu nuôi này.'),
        ),
      );
    }
    final selectedAreaId = targetId != null
        ? targetAreaId!
        : areaIds.contains(_areaId)
        ? _areaId!
        : areaIds.first;

    return Scaffold(
      appBar: buildHarvestAppBar(context, title: 'Xuất kho đông lạnh'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Mở yêu cầu Manager giao và kiểm tra cua theo từng lô trước khi xác nhận giao.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          FrozenAreaDropdown(
            areaIds: areaIds,
            selectedAreaId: selectedAreaId,
            onChanged: (areaId) => setState(() => _areaId = areaId),
          ),
          const SizedBox(height: 12),
          if (targetId == null || widget.dispatchTarget)
            FrozenDispatchCard(
              key: ValueKey('dispatch-$selectedAreaId'),
              areaId: selectedAreaId,
              targetId: targetId,
            ),
          if (!widget.dispatchTarget)
            FrozenOutboundCard(
              key: ValueKey('frozen-outbound-$selectedAreaId'),
              areaId: selectedAreaId,
              initialTargetId: targetId,
              showLegacyCreation: false,
            ),
        ],
      ),
    );
  }
}
