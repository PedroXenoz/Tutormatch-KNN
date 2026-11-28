import 'dart:io';

import 'package:dotenv/dotenv.dart';

/// Loads backend settings from `.env` and platform environment variables.
DotEnv loadEnv() {
  final env = DotEnv(includePlatformEnvironment: true);
  final file = File('.env');
  if (file.existsSync()) {
    env.load([file.path]);
  }
  return env;
}
