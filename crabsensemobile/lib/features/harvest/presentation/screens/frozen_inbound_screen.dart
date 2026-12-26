import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../widgets/harvest_app_bar.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../widgets/frozen_area_dropdown.dart';
import '../widgets/inbound_transaction_detail.dart';
import '../widgets/harvest_inbound_confirmation_card.dart';

class FrozenInboundScreen extends StatefulWidget {
  const FrozenInboundScreen({
    super.key,
    this.initialTargetId,
    this.targetAreaId,
  });

  final String? initialTargetId;
  final String? targetAreaId;

  @override
  State<FrozenInboundScreen> createState() => _FrozenInboundScreenState();
}

class _FrozenInboundScreenState extends State<FrozenInboundScreen> {
  String? _areaId;

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    if (authState is! Authenticated ||
        authState.user.role != UserRole.farmStaff) {
      return const Scaffold(
        body: Center(child: Text('Chỉ Staff mới có quyền xác nhận nhập kho.')),
      );
    }

    final areaIds = authState.user.assignedFarmIds.toSet().toList()..sort();
    if (areaIds.isEmpty) {
      return Scaffold(
        appBar: buildHarvestAppBar(
          context,
          title: 'Xác nhận nhập kho đông lạnh',
        ),
        body: const Center(
          child: Text('Tài khoản chưa được phân công khu nuôi.'),
        ),
      );
    }

    final targetId = widget.initialTargetId;
    final targetAreaId = widget.targetAreaId;
    if (targetId != null && !areaIds.contains(targetAreaId)) {
      return Scaffold(
        appBar: buildHarvestAppBar(
          context,
          title: 'Xác nhận nhập kho đông lạnh',
        ),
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

    if (targetId != null) {
      return Scaffold(
        appBar: buildHarvestAppBar(
          context,
          title: 'Xác nhận nhập kho đông lạnh',
        ),
        body: InboundTransactionDetail(id: targetId, areaId: selectedAreaId),
      );
    }
    return Scaffold(
      appBar: buildHarvestAppBar(context, title: 'Xác nhận nhập kho đông lạnh'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Chọn phiếu thu hoạch để đối chiếu số cua hoặc xem trạng thái nhập kho.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          FrozenAreaDropdown(
            areaIds: areaIds,
            selectedAreaId: selectedAreaId,
            onChanged: (areaId) => setState(() => _areaId = areaId),
          ),
          const SizedBox(height: 12),
          HarvestInboundConfirmationCard(
            key: ValueKey('frozen-inbound-$selectedAreaId'),
            areaId: selectedAreaId,
          ),
        ],
      ),
    );
  }
}
