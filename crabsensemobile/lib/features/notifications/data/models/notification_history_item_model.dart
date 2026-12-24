import '../../../../shared/services/workflow_notification_route.dart';
import '../../domain/entities/notification_history_item.dart';

/// Data Transfer Object for [NotificationHistoryItem].
class NotificationHistoryItemModel extends NotificationHistoryItem {
  const NotificationHistoryItemModel({
    required super.id,
    required super.title,
    required super.message,
    required super.category,
    required super.receivedAt,
    super.deepLink,
    super.typeCode,
    super.isRead,
  });

  factory NotificationHistoryItemModel.fromJson(Map<String, dynamic> json) =>
      NotificationHistoryItemModel(
        id: json['id'] as String,
        title: json['title'] as String,
        message: json['message'] as String,
        category: json['category'] as String,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(
          json['receivedAt'] as int,
        ),
        deepLink: json['deepLink'] as String?,
        typeCode: json['typeCode'] as String?,
        isRead: (json['isRead'] as bool?) ?? false,
      );

  factory NotificationHistoryItemModel.fromEntity(
    NotificationHistoryItem entity,
  ) => NotificationHistoryItemModel(
    id: entity.id,
    title: entity.title,
    message: entity.message,
    category: entity.category,
    receivedAt: entity.receivedAt,
    deepLink: entity.deepLink,
    typeCode: entity.typeCode,
    isRead: entity.isRead,
  );

  /// Maps the API DTO to the in-app model and derives a safe work destination
  /// for staff inspection assignments.
  factory NotificationHistoryItemModel.fromApi(Map<String, dynamic> json) {
    String str(Object? raw) => raw?.toString() ?? '';

    final created = DateTime.tryParse(
      str(json['createdAt'] ?? json['CreatedAt']),
    )?.toLocal();
    final title = str(json['title'] ?? json['Title']);
    final message = str(json['body'] ?? json['Body']);
    final typeCode = str(json['typeCode'] ?? json['TypeCode']);
    final serverDeepLink = str(json['deepLink'] ?? json['DeepLink']);
    final stockingLocation = assignedStockingLocation({
      ...json,
      'body': message,
      'typeCode': typeCode,
    });

    return NotificationHistoryItemModel(
      id: str(json['id'] ?? json['Id']),
      title:
          stockingLocation != null &&
              !stockingLocation.contains('?assignmentId=')
          ? 'Phân công thả cua'
          : title,
      message: message,
      category: str(json['channel'] ?? json['Channel'] ?? 'in_app'),
      receivedAt: created ?? DateTime.now(),
      deepLink:
          stockingLocation ??
          (str(json['targetType'] ?? json['TargetType']) ==
                  'crab_lot_area_inspection'
              ? workflowNotificationLocation(json)
              : null) ??
          rejectedInspectionLocation({
            ...json,
            'body': message,
            'typeCode': typeCode,
          }) ??
          workflowNotificationLocation(json) ??
          (serverDeepLink.isNotEmpty
              ? serverDeepLink
              : _workDestination(typeCode, message)),
      typeCode: typeCode.isEmpty ? null : typeCode,
      isRead: (json['isRead'] ?? json['IsRead']) == true,
    );
  }

  static String? _workDestination(String typeCode, String message) {
    if (typeCode != 'assignment_assigned' && typeCode != 'assignment_changed') {
      return null;
    }

    final lotCode = RegExp(
      r'(?:Mã lô|Lot code):\s*([A-Za-z0-9_-]+)',
      caseSensitive: false,
    ).firstMatch(message)?.group(1);
    if (lotCode == null) return '/work/inbound-tasks';

    return Uri(
      path: '/work/crab-lot-inspection',
      queryParameters: {'lotCode': lotCode},
    ).toString();
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'message': message,
    'category': category,
    'receivedAt': receivedAt.millisecondsSinceEpoch,
    'deepLink': deepLink,
    'typeCode': typeCode,
    'isRead': isRead,
  };

  NotificationHistoryItem toEntity() => NotificationHistoryItem(
    id: id,
    title: title,
    message: message,
    category: category,
    receivedAt: receivedAt,
    deepLink: deepLink,
    typeCode: typeCode,
    isRead: isRead,
  );
}
