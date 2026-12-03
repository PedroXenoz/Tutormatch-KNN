import 'package:postgres/postgres.dart';

class DatabaseConfig {
  const DatabaseConfig({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}

SslMode sslModeFromEnvironment(String? value) {
  if (value == null || value.isEmpty) return SslMode.disable;
  if (value == 'disable') return SslMode.disable;
  if (value == 'require') return SslMode.require;
  throw ArgumentError.value(
    value,
    'DB_SSLMODE',
    'Expected "disable" or "require"',
  );
}

class DatabasePool {
  DatabasePool(this.config)
    : pool = Pool.withEndpoints([
        Endpoint(
          host: config.host,
          port: config.port,
          database: config.database,
          username: config.username,
          password: config.password,
        ),
      ], settings: PoolSettings(sslMode: config.sslMode));

  final DatabaseConfig config;
  final Pool<Object?> pool;

  Future<void> close() => pool.close();
}

DatabaseConfig databaseConfigFromEnvironment(
  Map<String, String> environment, {
  String databaseKey = 'DB_NAME',
  String userKey = 'DB_USER',
  String passwordKey = 'DB_PASSWORD',
  String hostKey = 'DB_HOST',
  String portKey = 'DB_PORT',
  String sslModeKey = 'DB_SSLMODE',
}) {
  final database = environment[databaseKey];
  final username = environment[userKey];
  final password = environment[passwordKey];
  if (database == null || username == null || password == null) {
    throw StateError(
      'Database configuration requires $databaseKey, $userKey, and $passwordKey.',
    );
  }
  return DatabaseConfig(
    host: environment[hostKey] ?? 'localhost',
    port: int.tryParse(environment[portKey] ?? '5432') ?? 5432,
    database: database,
    username: username,
    password: password,
    sslMode: sslModeFromEnvironment(environment[sslModeKey]),
  );
}
