class AuthPrincipal {
  const AuthPrincipal({
    required this.userId,
    required this.role,
    required this.name,
    required this.email,
    required this.sessionVersion,
    required this.refreshJti,
  });

  final int userId;
  final String role;
  final String name;
  final String email;
  final int sessionVersion;
  final String? refreshJti;

  bool hasRole(String role) => this.role == role;
}
