class ApiHealth {
  const ApiHealth({required this.status, required this.time});

  factory ApiHealth.fromJson(Map<String, Object?> json) {
    return ApiHealth(
      status: json['status'] as String,
      time: json['time'] as String,
    );
  }

  final String status;
  final String time;
}
