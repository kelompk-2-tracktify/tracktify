String? validateName(String? v) =>
    (v == null || v.trim().isEmpty) ? 'Nama wajib diisi' : null;

String? validateEmail(String? v) {
  if (v == null || v.trim().isEmpty) return 'Email wajib diisi';
  final ok = RegExp(r'^[^@\s]+@gmail\.com$', caseSensitive: false)
      .hasMatch(v.trim());
  return ok ? null : 'Hanya email @gmail.com yang diterima';
}

String? validatePassword(String? v) =>
    (v == null || v.length < 6) ? 'Minimal 6 karakter' : null;