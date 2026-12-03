import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:dotenv/dotenv.dart';

import '../lib/auth/auth_service.dart';
import '../lib/auth/auth_principal.dart';
import '../lib/auth/otp_mailer.dart';
import '../lib/analytics/analytics_service.dart';
import '../lib/db.dart';
import '../lib/interactions/interaction_service.dart';
import '../lib/profile/avatar_storage.dart';
import '../lib/profile/profile_service.dart';
import '../lib/safety/safety_service.dart';
import '../lib/search/search_service.dart';
import '../lib/sessions/session_service.dart';

late final AuthService _authService = _createAuthService();
late final ProfileService _profileService = _createProfileService();
late final SearchService _searchService = _createSearchService();
late final InteractionService _interactionService = _createInteractionService();
late final SessionService _sessionService = _createSessionService();
late final SafetyService _safetyService = _createSafetyService();
late final AnalyticsService _analyticsService = _createAnalyticsService();

Handler middleware(Handler handler) {
  return (context) async {
    final origin = _allowedOrigin(context.request.headers['origin']);
    final response = context.request.method == HttpMethod.options
        ? Response(statusCode: HttpStatus.noContent)
        : await _handleRequest(context, handler);
    return _withCorsHeaders(response, origin);
  };
}

Future<Response> _handleRequest(RequestContext context, Handler handler) async {
  final withAuth = context.provide<AuthService>(() => _authService);
  final withProfileService = withAuth.provide<ProfileService>(
    () => _profileService,
  );
  final withService = withProfileService.provide<SearchService>(
    () => _searchService,
  );
  final withInteractions = withService.provide<InteractionService>(
    () => _interactionService,
  );
  final withSessions = withInteractions.provide<SessionService>(
    () => _sessionService,
  );
  final withSafety = withSessions.provide<SafetyService>(() => _safetyService);
  final withAnalytics = withSafety.provide<AnalyticsService>(
    () => _analyticsService,
  );
  if (!_requiresAuthentication(context.request.uri.path)) {
    return handler(withAnalytics);
  }
  final authorization = context.request.headers['authorization'] ?? '';
  final match = RegExp(
    r'^Bearer\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(authorization);
  if (match == null) {
    return _unauthorized();
  }
  final principal = await _authService.authenticateAccessToken(
    match.group(1)!.trim(),
  );
  if (principal == null) return _unauthorized();
  final allowedRoles = _roleRequirements[context.request.uri.path];
  if (allowedRoles != null && !allowedRoles.contains(principal.role)) {
    final message = context.request.uri.path == '/api/search/tutors'
        ? 'Students search for tutors.'
        : context.request.uri.path == '/api/search/students'
        ? 'Tutors search for students.'
        : 'This action is not allowed.';
    return Response.json(
      statusCode: HttpStatus.forbidden,
      body: {
        'error': {'code': 'FORBIDDEN', 'message': message},
      },
    );
  }
  return handler(withAnalytics.provide<AuthPrincipal>(() => principal));
}

const _allowedMethods = 'GET, POST, PATCH, PUT, DELETE, OPTIONS';
const _allowedHeaders = 'Authorization, Content-Type';
final _allowedOriginPattern = RegExp(
  r'^http://(?:localhost|127\.0\.0\.1)(?::([0-9]{1,5}))?$',
  caseSensitive: false,
);

String? _allowedOrigin(String? origin) {
  if (origin == null) return null;
  final match = _allowedOriginPattern.firstMatch(origin);
  if (match == null) return null;
  final port = match.group(1);
  if (port != null && int.parse(port) > 65535) return null;
  return origin;
}

Response _withCorsHeaders(Response response, String? origin) {
  final headers = Map<String, Object?>.from(response.headers)
    ..removeWhere(
      (name, _) => name.toLowerCase() == 'access-control-allow-origin',
    )
    ..['access-control-allow-methods'] = _allowedMethods
    ..['access-control-allow-headers'] = _allowedHeaders;
  if (origin != null) {
    headers['access-control-allow-origin'] = origin;
  }

  final varyValues = headers.entries
      .where((entry) => entry.key.toLowerCase() == 'vary')
      .map((entry) => entry.value.toString())
      .toList();
  headers.removeWhere((name, _) => name.toLowerCase() == 'vary');
  final vary = varyValues.join(', ');
  headers['vary'] =
      vary.split(',').any((value) => value.trim().toLowerCase() == 'origin')
      ? vary
      : vary.isEmpty
      ? 'Origin'
      : '$vary, Origin';
  return response.copyWith(headers: headers);
}

bool _requiresAuthentication(String path) =>
    path == '/api/auth/me' ||
    path == '/api/auth/logout' ||
    path == '/api/session/ping' ||
    path == '/api/me/security-questions' ||
    path == '/api/me/profile' ||
    path == '/api/me/completeness' ||
    path == '/api/me/photo' ||
    (path.startsWith('/api/profiles/') && path.split('/').length == 4) ||
    path == '/api/requests' ||
    RegExp(r'^/api/requests/\d+$').hasMatch(path) ||
    path == '/api/conversations' ||
    RegExp(
      r'^/api/conversations/[^/]+(?:/(?:messages|read|report|block))?$',
    ).hasMatch(path) ||
    path == '/api/notifications' ||
    path == '/api/notifications/read-all' ||
    RegExp(r'^/api/notifications/\d+/read$').hasMatch(path) ||
    path == '/api/sessions' ||
    RegExp(r'^/api/sessions/[^/]+$').hasMatch(path) ||
    path == '/api/reports' ||
    path == '/api/blocks' ||
    RegExp(r'^/api/blocks/[^/]+$').hasMatch(path) ||
    path == '/api/events' ||
    path == '/api/analytics/summary' ||
    _roleRequirements.containsKey(path);

const _roleRequirements = <String, Set<String>>{
  '/api/search/tutors': {'student'},
  '/api/search/students': {'tutor'},
};

Response _unauthorized() => Response.json(
  statusCode: HttpStatus.unauthorized,
  body: {
    'error': {'code': 'UNAUTHORIZED', 'message': 'Please log in again.'},
  },
);

Response? roleGuard(RequestContext context, Set<String> allowedRoles) {
  final principal = context.read<AuthPrincipal>();
  if (allowedRoles.contains(principal.role)) return null;
  return Response.json(
    statusCode: HttpStatus.forbidden,
    body: {
      'error': {'code': 'FORBIDDEN', 'message': 'This action is not allowed.'},
    },
  );
}

AuthService _createAuthService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  final pepper = settings['OTP_PEPPER'];
  if (pepper == null || pepper.trim().isEmpty) {
    throw StateError('OTP_PEPPER is missing from backend/.env.');
  }
  final jwtSecret = settings['JWT_SECRET'];
  if (jwtSecret == null || jwtSecret.trim().isEmpty) {
    throw StateError('JWT_SECRET is missing from backend/.env.');
  }
  return AuthService(
    pool: pool,
    otpPepper: pepper,
    jwtSecret: jwtSecret,
    mailer: EnvironmentOtpMailer(
      environment: settings,
      backendDirectory: Directory.current,
    ),
  );
}

ProfileService _createProfileService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  final avatarDirectory = Directory(
    '${Directory.current.path}${Platform.pathSeparator}uploads'
    '${Platform.pathSeparator}avatars',
  );
  return ProfileService(
    pool: pool,
    avatars: AvatarStorage(directory: avatarDirectory),
  );
}

SearchService _createSearchService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  return SearchService(pool: pool);
}

InteractionService _createInteractionService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  return InteractionService(pool: pool);
}

SessionService _createSessionService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  return SessionService(pool: pool);
}

SafetyService _createSafetyService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  return SafetyService(pool: pool);
}

AnalyticsService _createAnalyticsService() {
  final settings = _environmentSettings();
  final pool = DatabasePool(databaseConfigFromEnvironment(settings)).pool;
  return AnalyticsService(pool: pool);
}

Map<String, String> _environmentSettings() {
  final environment = DotEnv(includePlatformEnvironment: true);
  final envFile = File('.env');
  if (envFile.existsSync()) environment.load([envFile.path]);
  environment.addAll(Platform.environment);
  const keys = [
    'DB_HOST',
    'DB_PORT',
    'DB_NAME',
    'DB_USER',
    'DB_PASSWORD',
    'DB_SSLMODE',
    'OTP_PEPPER',
    'JWT_SECRET',
    'MAIL_DEV_MODE',
    'MAIL_SERVER',
    'MAIL_PORT',
    'MAIL_USE_SSL',
    'MAIL_USERNAME',
    'MAIL_PASSWORD',
    'MAIL_SENDER_NAME',
  ];
  final settings = {
    for (final key in keys)
      if (environment[key] != null) key: environment[key]!,
  };
  return settings;
}
