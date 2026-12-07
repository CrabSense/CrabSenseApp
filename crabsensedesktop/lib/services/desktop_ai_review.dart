import 'package:flutter/foundation.dart';

/// Review feedback for detections that have no backend notification.
class DesktopAiReview extends ChangeNotifier {
  static final instance = DesktopAiReview();

  final _dismissed = <(String, String)>{};
  final _read = <(String, String)>{};

  bool isDismissed(String userId, String detectionId) =>
      _dismissed.contains((userId, detectionId));

  bool isRead(String userId, String detectionId) =>
      _read.contains((userId, detectionId));

  void dismiss(String userId, String detectionId) {
    if (_dismissed.add((userId, detectionId))) notifyListeners();
  }

  void markRead(String userId, String detectionId) {
    if (_read.add((userId, detectionId))) notifyListeners();
  }

  static String value(Map<String, dynamic> row, String key) {
    final wireKey = key[0].toUpperCase() + key.substring(1);
    return (row[key] ?? row[wireKey] ?? '').toString().trim();
  }

  static String label(Map<String, dynamic> row) =>
      value(row, 'detectionType').toLowerCase();
}
