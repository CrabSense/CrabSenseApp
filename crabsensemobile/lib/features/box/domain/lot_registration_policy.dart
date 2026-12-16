/// Preliminary lot selection only.
///
/// Backend retains final authority over registration permissions,
/// stocking assignments, workflow provenance and available capacity.
bool canRegisterInLot(Map<dynamic, dynamic> lot, String areaId) {
  if (areaId.trim().isEmpty) return false;

  final areas = lot['farmingAreaIds'];
  if (areas is! List || !areas.any((id) => id.toString() == areaId)) {
    return false;
  }

  final displayStatus = _normalizeRegistrationStatus(lot['status']);

  // Closed is a lifecycle display value, not a workflow status.
  if (lot['closedAt'] != null || displayStatus == 'closed') {
    return false;
  }

  // A display-level cancellation must never be ignored.
  if (displayStatus == 'cancelled') return false;

  final partial = lot['isPartialScope'] == true;

  // Scoped responses cannot establish the full-lot workflow state.
  // Use the scoped display only as a selection hint.
  if (partial) {
    return _isRegistrationCandidateStatus(displayStatus);
  }

  // Explicit workflow data is authoritative.
  // Only older payloads without the field may use display fallback.
  final workflowStatus = lot.containsKey('workflowStatus')
      ? _normalizeRegistrationStatus(lot['workflowStatus'])
      : displayStatus;

  if (!_isRegistrationCandidateStatus(workflowStatus)) {
    return false;
  }

  // Prefer the server-authoritative remaining live target.
  // An explicit null must not fall back to declared quantities.
  if (lot.containsKey('remainingQuantity')) {
    final remaining = lot['remainingQuantity'];

    return remaining is int && remaining > 0;
  }

  // Do not infer declared capacity from incomplete modern DTOs.
  if (lot.containsKey('workflowStatus') ||
      lot.containsKey('registrationTargetQuantity') ||
      lot.containsKey('registeredQuantity')) {
    return false;
  }

  // Legacy payload compatibility only.
  final quantity = num.tryParse('${lot['quantity'] ?? ''}');
  final placed = num.tryParse('${lot['placedCount'] ?? ''}');
  final dead = num.tryParse('${lot['deadOnArrival'] ?? 0}');

  if (quantity == null ||
      placed == null ||
      dead == null ||
      !quantity.isFinite ||
      !placed.isFinite ||
      !dead.isFinite ||
      quantity <= 0 ||
      placed < 0 ||
      dead < 0) {
    return false;
  }

  return quantity - placed - dead > 0;
}

bool _isRegistrationCandidateStatus(String status) =>
    status == 'pending' || status == 'allocating';

String _normalizeRegistrationStatus(dynamic raw) {
  if (raw is! String) return '';

  final key = raw.trim().toLowerCase();

  return switch (key) {
    'pending' => 'pending',
    'allocating' || 'inprogress' => 'allocating',
    'pendingapproval' => 'pendingapproval',
    'completed' || 'done' => 'completed',
    'cancelled' || 'canceled' => 'cancelled',
    'closed' => 'closed',
    _ => '',
  };
}
