import 'package:equatable/equatable.dart';

import '../../../../shared/services/notification_service.dart'
    show NotificationCategory;

/// Domain entity representing a single notification in the history center.
class NotificationHistoryItem extends Equatable {
  const NotificationHistoryItem({
    required this.id,
    required this.title,
    required this.message,
    required this.category,
    required this.receivedAt,
    this.deepLink,
    this.typeCode,
    this.isRead = false,
  });

  final String id;
  final String title;
  final String message;
  final String category;
  final DateTime receivedAt;
  final String? deepLink;
  final String? typeCode;
  final bool isRead;

  NotificationHistoryItem copyWith({
    String? id,
    String? title,
    String? message,
    String? category,
    DateTime? receivedAt,
    String? Function()? deepLink,
    String? typeCode,
    bool? isRead,
  }) => NotificationHistoryItem(
    id: id ?? this.id,
    title: title ?? this.title,
    message: message ?? this.message,
    category: category ?? this.category,
    receivedAt: receivedAt ?? this.receivedAt,
    deepLink: deepLink != null ? deepLink() : this.deepLink,
    typeCode: typeCode ?? this.typeCode,
    isRead: isRead ?? this.isRead,
  );

  @override
  List<Object?> get props => [
    id,
    title,
    message,
    category,
    receivedAt,
    deepLink,
    typeCode,
    isRead,
  ];
}
