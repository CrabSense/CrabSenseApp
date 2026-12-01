import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../widgets/harvest_inbound_confirmation_card.dart';

class FrozenInboundScreen extends StatefulWidget {
  const FrozenInboundScreen({super.key});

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
        appBar: AppBar(title: const Text('Xác nhận nhập kho đông lạnh')),
        body: const Center(
          child: Text('Tài khoản chưa được phân công khu nuôi.'),
        ),
      );
    }

    final selectedAreaId = areaIds.contains(_areaId) ? _areaId! : areaIds.first;

    return Scaffold(
      appBar: AppBar(title: const Text('Xác nhận nhập kho đông lạnh')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Chọn Voucher thu hoạch đã hoàn tất và lô đang mở nhận hàng. '
            'Backend sẽ tính số lượng, trọng lượng và barcode.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: selectedAreaId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Khu nuôi'),
            items: [
              for (final areaId in areaIds)
                DropdownMenuItem(value: areaId, child: Text(areaId)),
            ],
            onChanged: (areaId) {
              if (areaId != null) {
                setState(() => _areaId = areaId);
              }
            },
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
