String digitsOnly(String phone) => phone.replaceAll(RegExp(r'\D'), '');

/// Lookup keys for a stored client number. Last 10 digits cover +91 mobiles.
List<String> phoneLookupKeys(String phone) {
  final digits = digitsOnly(phone);
  if (digits.isEmpty) return const [];
  final keys = <String>{digits};
  if (digits.length >= 10) keys.add(digits.substring(digits.length - 10));
  if (digits.length >= 8) keys.add(digits.substring(digits.length - 8));
  return keys.toList();
}

class CallerDirectoryEntry {
  const CallerDirectoryEntry({
    required this.keys,
    required this.name,
    this.project = '',
  });

  final List<String> keys;
  final String name;
  final String project;
}

CallerDirectoryEntry? matchCaller(String incoming, Iterable<CallerDirectoryEntry> directory) {
  final needles = phoneLookupKeys(incoming).toSet();
  if (needles.isEmpty) return null;
  for (final entry in directory) {
    if (entry.name.trim().isEmpty) continue;
    for (final key in entry.keys) {
      if (needles.contains(key)) return entry;
    }
  }
  return null;
}
