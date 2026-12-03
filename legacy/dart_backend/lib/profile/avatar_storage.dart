import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

class StoredAvatar {
  const StoredAvatar({required this.filename, required this.photoUrl});

  final String filename;
  final String photoUrl;
}

class AvatarFile {
  const AvatarFile({required this.bytes, required this.contentType});

  final Uint8List bytes;
  final String contentType;
}

class AvatarStorage {
  AvatarStorage({required this.directory, Random? random})
    : _random = random ?? Random.secure();

  final Directory directory;
  final Random _random;

  static bool isSupportedContentType(String value) =>
      supportedContentTypes.contains(value.toLowerCase());

  static const maxBytes = 1024 * 1024;
  static const supportedContentTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/webp',
  };
  static const _mimeExtensions = <String, String>{
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
  };
  static final _filenamePattern = RegExp(r'^\d+-[a-f0-9]{12}\.(jpg|png|webp)$');

  String? extensionFor(String contentType, List<int> bytes) {
    final extension = _mimeExtensions[contentType.toLowerCase()];
    if (extension == null || bytes.isEmpty || bytes.length > maxBytes) {
      return null;
    }
    final validSignature = switch (contentType.toLowerCase()) {
      'image/jpeg' =>
        bytes.length >= 3 &&
            bytes[0] == 0xff &&
            bytes[1] == 0xd8 &&
            bytes[2] == 0xff,
      'image/png' =>
        bytes.length >= 8 &&
            bytes[0] == 0x89 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x4e &&
            bytes[3] == 0x47 &&
            bytes[4] == 0x0d &&
            bytes[5] == 0x0a &&
            bytes[6] == 0x1a &&
            bytes[7] == 0x0a,
      'image/webp' =>
        bytes.length >= 12 &&
            String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
            String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP',
      _ => false,
    };
    return validSignature ? extension : null;
  }

  Future<StoredAvatar> store(
    int userId,
    List<int> bytes,
    String extension,
  ) async {
    await directory.create(recursive: true);
    for (var attempt = 0; attempt < 5; attempt++) {
      final randomHex = List<int>.generate(
        6,
        (_) => _random.nextInt(256),
      ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
      final filename = '$userId-$randomHex.$extension';
      final file = File(_join(directory.path, filename));
      if (await file.exists()) continue;
      await file.writeAsBytes(bytes, flush: true);
      return StoredAvatar(
        filename: filename,
        photoUrl: '/uploads/avatars/$filename',
      );
    }
    throw StateError('Could not allocate a unique avatar filename.');
  }

  Future<void> delete(String? photoUrl) async {
    final filename = _filenameFromUrl(photoUrl);
    if (filename == null) return;
    final file = File(_join(directory.path, filename));
    if (await file.exists()) await file.delete();
  }

  Future<AvatarFile?> read(String filename) async {
    if (!_filenamePattern.hasMatch(filename)) return null;
    final file = File(_join(directory.path, filename));
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final extension = filename.substring(filename.lastIndexOf('.') + 1);
    final contentType = switch (extension) {
      'jpg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => throw StateError('Avatar extension did not match its filename.'),
    };
    return AvatarFile(bytes: bytes, contentType: contentType);
  }

  String? _filenameFromUrl(String? photoUrl) {
    const prefix = '/uploads/avatars/';
    if (photoUrl == null || !photoUrl.startsWith(prefix)) return null;
    final filename = photoUrl.substring(prefix.length);
    return _filenamePattern.hasMatch(filename) ? filename : null;
  }

  static String _join(String directory, String filename) =>
      '$directory${Platform.pathSeparator}$filename';
}
