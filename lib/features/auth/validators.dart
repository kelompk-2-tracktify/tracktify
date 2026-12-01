String? validateName(String? v) =>
    (v == null || v.trim().isEmpty) ? 'Name is required' : null;

String? validateEmail(String? v) {
  if (v == null || v.trim().isEmpty) return 'Email is required';
  final ok = RegExp(r'^[^@\s]+@gmail\.com$', caseSensitive: false)
      .hasMatch(v.trim());
  return ok ? null : 'Only @gmail.com email addresses are accepted';
}

String? validatePassword(String? v) =>
    (v == null || v.length < 6) ? 'Password must be at least 6 characters' : null;