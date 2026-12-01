import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../widgets/frozen_outbound_card.dart';

class FrozenOutboundScreen extends StatefulWidget {
  const FrozenOutboundScreen({super.key});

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
        appBar: AppBar(title: const Text('Xuất kho đông lạnh')),
        body: const Center(
          child: Text('Tài khoản chưa được phân công khu nuôi.'),
        ),
      );
    }

    final selectedAreaId = areaIds.contains(_areaId) ? _areaId! : areaIds.first;

    return Scaffold(
      appBar: AppBar(title: const Text('Xuất kho đông lạnh')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Lập phiếu xuất toàn bộ lô, theo dõi Manager duyệt và xác nhận giao. '
            'Các bước này độc lập với Assignment thu hoạch.',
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
          FrozenOutboundCard(
            key: ValueKey('frozen-outbound-$selectedAreaId'),
            areaId: selectedAreaId,
          ),
        ],
      ),
    );
  }
}
