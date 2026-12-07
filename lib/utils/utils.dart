String friendlyApiError(Object error) {
  final raw = error.toString().replaceFirst('Exception: ', '').trim();
  final match = RegExp(r'"error"\s*:\s*"([^"]+)"').firstMatch(raw);
  if (match != null) {
    return match.group(1)!;
  }

  final lower = raw.toLowerCase();
  if (lower.contains('request timed out') ||
      lower.contains('cannot connect') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable') ||
      lower.contains('socketexception')) {
    return 'Phone cannot reach the PC backend.\n'
        'Tap "Fix connection", paste your PC Wi-Fi IP '
        '(from backend console "Phone: http://192.168.../api"), '
        'then Test -> Save -> Sign in again.';
  }

  return raw;
}

bool isConnectionError(Object error) {
  final lower = error.toString().toLowerCase();
  return lower.contains('request timed out') ||
      lower.contains('cannot connect') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable') ||
      lower.contains('socketexception') ||
      lower.contains('backend not reachable') ||
      lower.contains('phone cannot reach');
}

bool isValidEmail(String value) {
  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
}
