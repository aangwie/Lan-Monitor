/// Pengaturan akun admin router untuk fitur blokir otomatis.
class RouterSettings {
  const RouterSettings({
    this.username = '',
    this.password = '',
    this.rememberPassword = true,
  });

  final String username;
  final String password;

  /// Bila false, kata sandi tidak ditulis ke berkas penyimpanan.
  final bool rememberPassword;

  bool get hasCredentials =>
      username.trim().isNotEmpty && password.isNotEmpty;

  RouterSettings copyWith({
    String? username,
    String? password,
    bool? rememberPassword,
  }) {
    return RouterSettings(
      username: username ?? this.username,
      password: password ?? this.password,
      rememberPassword: rememberPassword ?? this.rememberPassword,
    );
  }

  Map<String, dynamic> toJson() => {
        'username': username,
        'password': password,
        'rememberPassword': rememberPassword,
      };

  factory RouterSettings.fromJson(Map<String, dynamic> json) {
    final username = json['username'];
    final password = json['password'];
    final remember = json['rememberPassword'];
    return RouterSettings(
      username: username is String ? username : '',
      password: password is String ? password : '',
      rememberPassword: remember is bool ? remember : true,
    );
  }
}
