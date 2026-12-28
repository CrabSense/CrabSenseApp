import 'package:equatable/equatable.dart';

import '../../domain/entities/harvest.dart';

/// Base class for all Harvest BLoC states.
///
/// Requirements: 11.1–11.10
abstract class HarvestState extends Equatable {
  const HarvestState();

  @override
  List<Object?> get props => [];
}

/// Initial uninitialized state.
class HarvestInitial extends HarvestState {
  const HarvestInitial();
}

/// Active form state holding inputs, validation errors, and submission status.
class HarvestFormState extends HarvestState {
  HarvestFormState({
    required this.boxId,
    required this.farmId,
    this.farmLabel = '',
    required this.totalWeightText,
    required this.crabCountText,
    required this.qualityGrade,
    required this.harvestDate,
    this.notes,
    this.photoPaths = const [],
    this.isSoftshell = false,
    this.showDimensionErrors = false,
    this.crabId,
    this.boxGuid,
    this.lengthText = '',
    this.widthText = '',
    this.moltConfirmed = false,
    this.weightBefore,
    this.lengthBefore,
    this.widthBefore,
    this.boxIdError,
    this.weightError,
    this.crabCountError,
    this.dateError,
    this.isSubmitting = false,
    this.isSubmitted = false,
    this.isOffline = false,
    this.submissionError,
    this.createdHarvest,
  });

  final String boxId;
  final String farmId;
  final String farmLabel;
  final String totalWeightText;
  final String crabCountText;
  final QualityGrade qualityGrade;
  final DateTime harvestDate;
  final String? notes;
  final List<String> photoPaths;
  final bool isSoftshell;
  final bool showDimensionErrors;
  final String? crabId;
  final String? boxGuid;
  final String lengthText;
  final String widthText;
  final bool moltConfirmed;
  final double? weightBefore;
  final double? lengthBefore;
  final double? widthBefore;

  final String? boxIdError;
  final String? weightError;
  final String? crabCountError;
  final String? dateError;

  final bool isSubmitting;
  final bool isSubmitted;
  final bool isOffline;
  final String? submissionError;
  final Harvest? createdHarvest;

  /// Maximum allowed photos attached to a harvest record.
  static const int maxPhotos = 5;

  /// Returns `true` if max photos limit (5) has been reached.
  bool get photosAtLimit => photoPaths.length >= maxPhotos;

  /// Parsed total weight as `double`, or `null` if invalid.
  double? get parsedTotalWeight => _parse(totalWeightText);

  static double? _parse(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  // Cùng giới hạn số đo mai với backend.
  static double? _dimension(String text) {
    final mm = _parse(text);
    return mm != null && mm > 0 && mm <= 1000 ? mm : null;
  }

  double? get lengthMm => _dimension(lengthText);
  double? get widthMm => _dimension(widthText);
  bool get validDimensions => lengthMm != null && widthMm != null;
  String? get lengthError => showDimensionErrors && lengthMm == null
      ? 'Chiều dài phải lớn hơn 0 và không quá 1.000 mm'
      : null;
  String? get widthError => showDimensionErrors && widthMm == null
      ? 'Chiều rộng phải lớn hơn 0 và không quá 1.000 mm'
      : null;

  /// Parsed crab count as `int`, or `null` if invalid.
  int? get parsedCrabCount => int.tryParse(crabCountText.trim());

  /// Calculated average weight per crab in kilograms.
  double get averageWeightPerCrab {
    final weight = parsedTotalWeight;
    final count = parsedCrabCount;
    if (weight != null && weight > 0 && count != null && count > 0) {
      return weight / count;
    }
    return 0.0;
  }

  /// Creates a copy of [HarvestFormState] with modified properties.
  HarvestFormState copyWith({
    String? boxId,
    String? farmId,
    String? farmLabel,
    String? totalWeightText,
    String? crabCountText,
    QualityGrade? qualityGrade,
    DateTime? harvestDate,
    String? notes,
    List<String>? photoPaths,
    bool? isSoftshell,
    bool? showDimensionErrors,
    String? crabId,
    String? boxGuid,
    String? lengthText,
    String? widthText,
    bool? moltConfirmed,
    double? weightBefore,
    double? lengthBefore,
    double? widthBefore,
    String? boxIdError,
    String? weightError,
    String? crabCountError,
    String? dateError,
    bool? isSubmitting,
    bool? isSubmitted,
    bool? isOffline,
    String? submissionError,
    Harvest? createdHarvest,
    bool clearBoxIdError = false,
    bool clearWeightError = false,
    bool clearCrabCountError = false,
    bool clearDateError = false,
    bool clearSubmissionError = false,
  }) {
    return HarvestFormState(
      boxId: boxId ?? this.boxId,
      farmId: farmId ?? this.farmId,
      farmLabel: farmLabel ?? this.farmLabel,
      totalWeightText: totalWeightText ?? this.totalWeightText,
      crabCountText: crabCountText ?? this.crabCountText,
      qualityGrade: qualityGrade ?? this.qualityGrade,
      harvestDate: harvestDate ?? this.harvestDate,
      notes: notes ?? this.notes,
      photoPaths: photoPaths ?? this.photoPaths,
      isSoftshell: isSoftshell ?? this.isSoftshell,
      showDimensionErrors: showDimensionErrors ?? this.showDimensionErrors,
      crabId: crabId ?? this.crabId,
      boxGuid: boxGuid ?? this.boxGuid,
      lengthText: lengthText ?? this.lengthText,
      widthText: widthText ?? this.widthText,
      moltConfirmed: moltConfirmed ?? this.moltConfirmed,
      weightBefore: weightBefore ?? this.weightBefore,
      lengthBefore: lengthBefore ?? this.lengthBefore,
      widthBefore: widthBefore ?? this.widthBefore,
      boxIdError: clearBoxIdError ? null : (boxIdError ?? this.boxIdError),
      weightError: clearWeightError ? null : (weightError ?? this.weightError),
      crabCountError: clearCrabCountError
          ? null
          : (crabCountError ?? this.crabCountError),
      dateError: clearDateError ? null : (dateError ?? this.dateError),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isSubmitted: isSubmitted ?? this.isSubmitted,
      isOffline: isOffline ?? this.isOffline,
      submissionError: clearSubmissionError
          ? null
          : (submissionError ?? this.submissionError),
      createdHarvest: createdHarvest ?? this.createdHarvest,
    );
  }

  @override
  List<Object?> get props => [
    boxId,
    farmId,
    farmLabel,
    totalWeightText,
    crabCountText,
    qualityGrade,
    harvestDate,
    notes,
    photoPaths,
    isSoftshell,
    showDimensionErrors,
    crabId,
    boxGuid,
    lengthText,
    widthText,
    moltConfirmed,
    weightBefore,
    lengthBefore,
    widthBefore,
    boxIdError,
    weightError,
    crabCountError,
    dateError,
    isSubmitting,
    isSubmitted,
    isOffline,
    submissionError,
    createdHarvest,
  ];
}

/// Error state when form loading fails.
class HarvestErrorState extends HarvestState {
  const HarvestErrorState({required this.message});

  final String message;

  @override
  List<Object?> get props => [message];
}
