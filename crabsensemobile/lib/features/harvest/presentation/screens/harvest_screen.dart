import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../home/presentation/providers/home_provider.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/routes.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../../shared/widgets/local_file_image.dart';
import '../../../../app/theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/api_client.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../../../home/presentation/widgets/crab_hologram_painter.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../bloc/harvest_bloc.dart';
import '../bloc/harvest_event.dart';
import '../bloc/harvest_state.dart';
import '../utils/harvest_camera.dart';
import '../utils/harvest_size.dart';
import '../widgets/harvest_assignments_screen.dart';
import '../widgets/harvest_weight_review.dart';

part 'harvest_attachments.dart';

/// Screen for recording harvest data in CrabSense.
///
/// Captures harvest metrics including box ID, total weight, crab count,
/// quality grade, harvest date, photos, and optional notes.
///
/// Requirements: 11.1–11.10
class HarvestScreen extends StatelessWidget {
  const HarvestScreen({
    this.initialBoxId,
    this.initialFarmId,
    this.initialCrabId,
    this.initialBoxGuid,
    this.initialWeightBefore,
    this.initialLengthBefore,
    this.initialWidthBefore,
    this.operatorId,
    this.operatorName,
    this.userRole,
    super.key,
  });

  /// Optional box ID to pre-fill when navigating from box details context.
  final String? initialBoxId;

  /// Optional farm ID to pre-fill.
  final String? initialFarmId;

  final String? initialCrabId;
  final String? initialBoxGuid;
  final double? initialWeightBefore;
  final double? initialLengthBefore;
  final double? initialWidthBefore;

  /// Operator ID (if null, resolved from AuthBloc).
  final String? operatorId;

  /// Operator name (if null, resolved from AuthBloc).
  final String? operatorName;

  /// User role (if null, resolved from AuthBloc).
  final UserRole? userRole;

  @override
  Widget build(BuildContext context) {
    String resolvedOpId = operatorId ?? 'op-user';
    String resolvedOpName = operatorName ?? 'Field Operator';
    UserRole? resolvedRole = userRole;

    try {
      final authState = context.watch<AuthBloc>().state;
      if (authState is Authenticated) {
        resolvedOpId = authState.user.id;
        resolvedOpName = authState.user.fullName;
        resolvedRole ??= authState.user.role;
      }
    } catch (_) {
      // Handled in isolated widget testing environments
    }

    return BlocProvider<HarvestBloc>(
      create: (_) {
        final bloc = sl<HarvestBloc>()
          ..add(
            LoadHarvestForm(
              boxId: initialBoxId,
              boxGuid: initialBoxGuid ?? initialBoxId,
              weightBefore: initialWeightBefore,
              lengthBefore: initialLengthBefore,
              widthBefore: initialWidthBefore,
            ),
          );
        _resolveHarvestBox(bloc, initialBoxGuid ?? initialBoxId, initialCrabId);
        return bloc;
      },
      child: _HarvestView(
        operatorId: resolvedOpId,
        operatorName: resolvedOpName,
        userRole: resolvedRole,
      ),
    );
  }
}

Future<void> _resolveHarvestBox(
  HarvestBloc bloc,
  String? box,
  String? expected,
) async {
  if (box == null || box.isEmpty) return;
  try {
    final api = sl<ApiClient>();
    final details = (await api.get<dynamic>(ApiConstants.boxDetails(box))).data;
    final raw = details['data'] ?? details;
    final farm = raw['farmingAreaId']?.toString() ?? '';
    final occupants = (await api.get<dynamic>(ApiConstants.boxCrabs(box))).data;
    final rows = occupants is Map ? occupants['data'] : occupants;
    if (rows is! List || rows.length != 1 || farm.isEmpty)
      throw const FormatException();
    final crab = rows.single['id']?.toString() ?? '';
    if (crab.isEmpty ||
        rows.single['boxId'] != box ||
        (expected != null && expected.isNotEmpty && crab != expected)) {
      throw const FormatException();
    }
    if (bloc.isClosed) return;
    bloc.add(
      HarvestFarmIdChanged(
        farmId: farm,
        farmLabel: raw['areaName']?.toString() ?? farm,
        crabId: crab,
        boxCode: raw['code']?.toString(),
      ),
    );
  } catch (_) {
    if (!bloc.isClosed)
      bloc.add(
        const HarvestFarmIdChanged(
          farmId: '',
          farmLabel: 'Không xác minh được cua trong hộp. Vui lòng chọn lại.',
        ),
      );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Field decoration (đồng bộ phong cách navy + viền xanh của trang home)
// ─────────────────────────────────────────────────────────────────────────────

InputDecoration _fieldDecoration({
  String? label,
  String? hint,
  String? errorText,
  String? suffixText,
  Widget? prefixIcon,
}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: errorText,
    suffixText: suffixText,
    prefixIcon: prefixIcon,
    labelStyle: const TextStyle(color: CrabSenseColors.textSecondary),
    hintStyle: const TextStyle(
      color: CrabSenseColors.textDisabled,
      fontSize: 13,
    ),
    suffixStyle: const TextStyle(color: CrabSenseColors.textSecondary),
    filled: true,
    fillColor: kHomeBg.withValues(alpha: 0.75),
    enabledBorder: border(kHomeBorderBlue.withValues(alpha: 0.4)),
    focusedBorder: border(kHomeBlue, 1.5),
    errorBorder: border(CrabSenseColors.error.withValues(alpha: 0.6)),
    focusedErrorBorder: border(CrabSenseColors.error),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// View
// ─────────────────────────────────────────────────────────────────────────────

class _HarvestView extends ConsumerStatefulWidget {
  const _HarvestView({
    required this.operatorId,
    required this.operatorName,
    this.userRole,
  });

  final String operatorId;
  final String operatorName;
  final UserRole? userRole;

  @override
  ConsumerState<_HarvestView> createState() => _HarvestViewState();
}

class _HarvestViewState extends ConsumerState<_HarvestView> {
  final _weightInput = TextEditingController();
  final _notesInput = TextEditingController();
  String? _farmId;
  Future<FarmHarvestSizeConfig>? _sizeConfig;
  String get operatorId => widget.operatorId;
  String get operatorName => widget.operatorName;
  UserRole? get userRole => widget.userRole;

  @override
  void dispose() {
    _weightInput.dispose();
    _notesInput.dispose();
    super.dispose();
  }

  void _updateInput(TextEditingController controller, String text) {
    if (controller.text != text) {
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  Future<FarmHarvestSizeConfig>? _configFor(String farmId) {
    if (farmId != _farmId) {
      _farmId = farmId;
      _sizeConfig = farmId.isEmpty
          ? null
          : FarmHarvestSizeConfig.load(sl<ApiClient>(), farmId);
    }
    return _sizeConfig;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: CrabSenseColors.textPrimary,
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [kHomeSurface, kHomeBg, kHomeBg],
            ),
            border: Border(
              bottom: BorderSide(
                color: kHomeBorderBlue.withValues(alpha: 0.45),
              ),
            ),
          ),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_rounded,
              size: 18,
              color: kHomeBlueLight,
              shadows: [
                Shadow(
                  color: kHomeBlueLight.withValues(alpha: 0.8),
                  blurRadius: 10,
                ),
              ],
            ),
            const SizedBox(width: 8),
            const Text(
              'GHI NHẬN LỘT / THU HOẠCH',
              style: TextStyle(
                color: kHomePrimaryDark,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
                fontSize: 14,
              ),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          if (userRole == UserRole.farmStaff)
            IconButton(
              tooltip: 'Nhiệm vụ thu hoạch',
              icon: const Icon(Icons.assignment_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const HarvestAssignmentsScreen(),
                ),
              ),
            ),
        ],
      ),
      body: BlocConsumer<HarvestBloc, HarvestState>(
        listener: (context, state) {
          if (state is HarvestFormState) {
            _updateInput(_weightInput, state.totalWeightText);
            _updateInput(_notesInput, state.notes ?? '');
            if (state.isSubmitted) {
              ref.invalidate(homeStateProvider);
              final pending =
                  !state.keepRaising && state.createdHarvest?.isSynced == false;
              final message = state.keepRaising
                  ? 'Đã ghi nhận lột — cua ở lại hộp nuôi tiếp.'
                  : pending
                  ? 'Đã ghi phiếu. Ảnh chưa đồng bộ, cần kiểm tra lại.'
                  : 'Đã ghi nhận thu hoạch.';
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(message),
                  backgroundColor: pending
                      ? CrabSenseColors.warning
                      : CrabSenseColors.success,
                ),
              );
              Navigator.of(context).pop(state.createdHarvest);
            } else if (state.submissionError != null) {
              if (state.submissionError!.contains(harvestSizeChangedMessage)) {
                setState(() => _farmId = null);
              }
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.submissionError!),
                  backgroundColor: CrabSenseColors.error,
                ),
              );
            }
          }
        },
        builder: (context, state) {
          if (state is! HarvestFormState) {
            return const Center(
              child: CircularProgressIndicator(color: kHomeBlue),
            );
          }

          if (state.crabId == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    state.farmLabel.isNotEmpty
                        ? state.farmLabel
                        : state.boxGuid == null
                        ? 'Chọn hộp có cua để ghi thu hoạch.'
                        : 'Đang kiểm tra cua trong hộp…',
                  ),
                  TextButton(
                    onPressed: () => context.push(RoutePaths.boxes),
                    child: const Text('Chọn hộp nuôi'),
                  ),
                ],
              ),
            );
          }
          return FutureBuilder<FarmHarvestSizeConfig>(
            future: _configFor(state.farmId),
            builder: (context, snapshot) {
              final config = snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : null;
              return Stack(
                children: [
                  // Họa tiết lưới khay nuôi + cua (đồng bộ trang home)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: CrabHologramPainter(
                          color: kHomeBlueLight.withValues(alpha: 0.05),
                          trayExtent: 30,
                        ),
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader('HỘP & VỊ TRÍ'),
                        const SizedBox(height: 8),
                        _buildBoxAndFarmInputs(context, state),
                        if (_beforeLabel(state) != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _beforeLabel(state)!,
                            style: const TextStyle(
                              color: CrabSenseColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),

                        _buildSectionHeader('CHỈ SỐ SAU LỘT (1 CON)'),
                        const SizedBox(height: 8),
                        _buildMetricsInputs(context, state),
                        const SizedBox(height: 20),

                        if (!state.keepRaising) ...[
                          InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Cỡ (tự tính theo cân nặng)',
                            ),
                            child: Text(
                              config == null
                                  ? 'Chưa có bảng phân cỡ'
                                  : harvestSizeCode(
                                          state.parsedTotalWeight,
                                          config.limits,
                                        ) ??
                                        'Nhập cân nặng để tính cỡ',
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],

                        _buildSectionHeader('NGÀY & GIỜ THU HOẠCH'),
                        const SizedBox(height: 8),
                        _buildDatePickerButton(context, state),
                        const SizedBox(height: 20),

                        _buildSectionHeader('HÌNH ẢNH MINH CHỨNG'),
                        const SizedBox(height: 8),
                        _PhotoSection(state: state),
                        const SizedBox(height: 20),

                        _buildSectionHeader('GHI CHÚ & QUAN SÁT'),
                        const SizedBox(height: 8),
                        _buildNotesInput(context, state),
                        const SizedBox(height: 20),

                        _buildSectionHeader('SAU LỘT'),
                        const SizedBox(height: 8),
                        _buildOutcomeSelector(context, state),
                        if (!state.keepRaising)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Xác nhận cua đã lột'),
                            subtitle: const Text(
                              'Ghi nhận sự kiện lột xác trong hồ sơ cua.',
                            ),
                            value: state.moltConfirmed,
                            onChanged: (value) =>
                                context.read<HarvestBloc>().add(
                                  HarvestMoltConfirmedChanged(
                                    moltConfirmed: value,
                                  ),
                                ),
                          ),
                        const SizedBox(height: 16),

                        if (!state.keepRaising && snapshot.hasError)
                          TextButton(
                            onPressed: () => setState(() => _farmId = null),
                            child: const Text('Tải lại bảng cỡ'),
                          ),
                        _SubmitButton(
                          state: state,
                          sizeConfigVersion: config?.version,
                          operatorId: operatorId,
                          operatorName: operatorName,
                          userRole: userRole,
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  String? _beforeLabel(HarvestFormState state) {
    final parts = <String>[
      if (state.weightBefore != null && state.weightBefore! > 0)
        '${state.weightBefore!.toStringAsFixed(1)} g',
      if (state.lengthBefore != null && state.lengthBefore! > 0)
        'dài ${state.lengthBefore!.toStringAsFixed(1)} mm',
      if (state.widthBefore != null && state.widthBefore! > 0)
        'rộng ${state.widthBefore!.toStringAsFixed(1)} mm',
    ];
    if (parts.isEmpty) return null;
    return 'Trước lột: ${parts.join(' · ')}';
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: kHomePrimaryDark,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
      ),
    );
  }

  Widget _buildBoxAndFarmInputs(BuildContext context, HarvestFormState state) {
    return Column(
      children: [
        TextFormField(
          initialValue: state.boxId,
          style: const TextStyle(color: CrabSenseColors.textPrimary),
          decoration: _fieldDecoration(
            label: 'Mã hộp *',
            hint: 'VD: BOX-101',
            errorText: state.boxIdError,
            prefixIcon: const Icon(
              Icons.grid_view_rounded,
              color: kHomeBlueLight,
            ),
          ),
          readOnly: true,
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey('farm-${state.farmId}-${state.farmLabel}'),
          initialValue: state.farmLabel,
          readOnly: true,
          style: const TextStyle(color: CrabSenseColors.textPrimary),
          decoration: _fieldDecoration(
            label: 'Khu nuôi',
            hint: state.farmLabel.isEmpty ? 'Đang lấy từ hộp…' : null,
            prefixIcon: const Icon(
              Icons.agriculture_rounded,
              color: kHomeBlueLight,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOutcomeSelector(BuildContext context, HarvestFormState state) {
    Widget chip({
      required bool selected,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              color: selected
                  ? kHomeBlue.withValues(alpha: 0.18)
                  : kHomeBg.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? kHomeBlue.withValues(alpha: 0.9)
                    : kHomeBorderBlue.withValues(alpha: 0.4),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: kHomePrimaryDark,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: CrabSenseColors.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip(
          selected: state.keepRaising,
          title: 'Nuôi tiếp',
          subtitle: 'Cua ở lại hộp',
          onTap: () => context.read<HarvestBloc>().add(
            const HarvestKeepRaisingChanged(keepRaising: true),
          ),
        ),
        const SizedBox(width: 8),
        chip(
          selected: !state.keepRaising,
          title: 'Thu hoạch',
          subtitle: 'Xuất khỏi hộp',
          onTap: () => context.read<HarvestBloc>().add(
            const HarvestKeepRaisingChanged(keepRaising: false),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsInputs(BuildContext context, HarvestFormState state) {
    final dimensionFormatter = TextInputFormatter.withFunction(
      (oldValue, newValue) => RegExp(r'^\d*(?:[.,]\d*)?$').hasMatch(newValue.text)
          ? newValue
          : oldValue,
    );
    return Column(
      children: [
        TextFormField(
          controller: _weightInput,
          style: const TextStyle(color: CrabSenseColors.textPrimary),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
          ],
          decoration: _fieldDecoration(
            label: 'Cân nặng sau lột *',
            hint: 'VD: 220',
            suffixText: 'g',
            errorText: state.weightError,
            prefixIcon: const Icon(Icons.scale_rounded, color: kHomeBlueLight),
          ),
          onChanged: (val) {
            context.read<HarvestBloc>().add(
              HarvestWeightChanged(weightText: val),
            );
            context.read<HarvestBloc>().add(
              const HarvestCrabCountChanged(crabCountText: '1'),
            );
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          style: const TextStyle(color: CrabSenseColors.textPrimary),
          decoration: _fieldDecoration(
            label: 'Chiều dài mai sau lột',
            hint: 'Nhập chiều dài',
            suffixText: 'mm',
            prefixIcon: const Icon(
              Icons.straighten_rounded,
              color: kHomeBlueLight,
            ),
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [dimensionFormatter],
          onChanged: (val) => context.read<HarvestBloc>().add(
            HarvestLengthChanged(lengthText: val),
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          style: const TextStyle(color: CrabSenseColors.textPrimary),
          decoration: _fieldDecoration(
            label: 'Chiều rộng mai sau lột',
            hint: 'Nhập chiều rộng',
            suffixText: 'mm',
            prefixIcon: const Icon(
              Icons.swap_horiz_rounded,
              color: kHomeBlueLight,
            ),
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [dimensionFormatter],
          onChanged: (val) => context.read<HarvestBloc>().add(
            HarvestWidthChanged(widthText: val),
          ),
        ),
      ],
    );
  }

  Widget _buildDatePickerButton(BuildContext context, HarvestFormState state) {
    final dateFormat = DateFormat('yyyy-MM-dd  HH:mm');
    final formattedDate = dateFormat.format(state.harvestDate);

    return InkWell(
      onTap: () async {
        final pickedDate = await showDatePicker(
          context: context,
          initialDate: state.harvestDate,
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(minutes: 5)),
          builder: (context, child) {
            return Theme(
              data: Theme.of(context).copyWith(
                colorScheme: const ColorScheme.dark(
                  primary: kHomeBlue,
                  onPrimary: Colors.white,
                  surface: kHomeBg,
                  onSurface: CrabSenseColors.textPrimary,
                ),
              ),
              child: child!,
            );
          },
        );

        if (pickedDate != null && context.mounted) {
          final pickedTime = await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(state.harvestDate),
            builder: (context, child) {
              return Theme(
                data: Theme.of(context).copyWith(
                  colorScheme: const ColorScheme.dark(
                    primary: kHomeBlue,
                    onPrimary: Colors.white,
                    surface: kHomeBg,
                    onSurface: CrabSenseColors.textPrimary,
                  ),
                ),
                child: child!,
              );
            },
          );

          if (pickedTime != null && context.mounted) {
            final combinedDateTime = DateTime(
              pickedDate.year,
              pickedDate.month,
              pickedDate.day,
              pickedTime.hour,
              pickedTime.minute,
            );
            context.read<HarvestBloc>().add(
              HarvestDateChanged(harvestDate: combinedDateTime),
            );
          }
        }
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: kHomeBg.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: state.dateError != null
                ? CrabSenseColors.error
                : kHomeBorderBlue.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.calendar_today_rounded,
                  color: kHomeBlueLight,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Text(
                  formattedDate,
                  style: const TextStyle(
                    color: CrabSenseColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const Icon(
              Icons.edit_rounded,
              color: CrabSenseColors.textSecondary,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotesInput(BuildContext context, HarvestFormState state) {
    return TextFormField(
      controller: _notesInput,
      maxLines: 3,
      style: const TextStyle(color: CrabSenseColors.textPrimary),
      decoration: _fieldDecoration(
        hint: 'Ghi chú thu hoạch, tình trạng cua hoặc nhận xét...',
      ),
      onChanged: (val) =>
          context.read<HarvestBloc>().add(HarvestNotesChanged(notes: val)),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Photo Section
// ─────────────────────────────────────────────────────────────────────────────
