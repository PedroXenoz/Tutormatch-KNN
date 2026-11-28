import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import '../../../lib/auth/auth_principal.dart';
import '../../../lib/profile/avatar_storage.dart';
import '../../../lib/profile/profile_service.dart';

Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return Response(statusCode: HttpStatus.methodNotAllowed);
  }
  final contentType =
      context.request.headers[HttpHeaders.contentTypeHeader] ?? '';
  if (!contentType.toLowerCase().startsWith('multipart/form-data;')) {
    return _validation({'photo': 'Choose an image file.'});
  }
  final contentLength = int.tryParse(
    context.request.headers[HttpHeaders.contentLengthHeader] ?? '',
  );
  if (contentLength == null ||
      contentLength > AvatarStorage.maxBytes + 64 * 1024) {
    return _validation({'photo': 'Keep the image under 1 MB.'});
  }

  try {
    final form = await context.request.formData();
    final file = form.files['photo'];
    if (file == null || file.name.isEmpty) {
      return _validation({'photo': 'Choose an image file.'});
    }
    final bytes = await file.readAsBytes();
    final result = await context.read<ProfileService>().uploadAvatar(
      userId: context.read<AuthPrincipal>().userId,
      contentType: file.contentType.mimeType,
      bytes: bytes,
    );
    return Response.json(statusCode: result.statusCode, body: result.body);
  } on FormatException {
    return _validation({'photo': 'Choose a valid image file.'});
  } on StateError {
    return _validation({'photo': 'Choose a valid image file.'});
  }
}

Response _validation(Map<String, String> fields) => Response.json(
  statusCode: HttpStatus.badRequest,
  body: {
    'error': {
      'code': 'VALIDATION_ERROR',
      'message': 'Please check the highlighted fields.',
      'fields': fields,
    },
  },
);
