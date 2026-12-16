List<String> outboundSnapshot(String notes) {
  const prefix = '[FC snapshot] ';
  final last = notes.trim().split('\n').last;
  if (!last.startsWith(prefix)) return const [];
  final codes = last.substring(prefix.length).split(',');
  return codes.every((code) => RegExp(r'^FC-[A-Z0-9-]+$').hasMatch(code))
      ? codes
      : const [];
}
