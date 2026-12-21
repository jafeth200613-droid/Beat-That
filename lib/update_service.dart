import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

class AppRelease {
  const AppRelease({required this.version, required this.apkUrl});

  final String version;
  final String apkUrl;
}

class UpdateService {
  static const _latestReleaseUrl =
      'https://api.github.com/repos/jafeth200613-droid/Beat-That/releases/latest';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 10),
      headers: const {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'BeatThat-Android',
      },
    ),
  );

  Future<AppRelease?> fetchLatestRelease() async {
    try {
      final response = await _dio.get<Object?>(_latestReleaseUrl);
      final data = response.data;
      if (data is! Map<String, dynamic>) return null;

      final tag = data['tag_name'];
      final assets = data['assets'];
      if (tag is! String || assets is! List<dynamic>) return null;

      for (final asset in assets) {
        if (asset is! Map<String, dynamic>) continue;
        final name = asset['name'];
        final url = asset['browser_download_url'];
        if (name is! String ||
            !name.toLowerCase().endsWith('.apk') ||
            url is! String) {
          continue;
        }

        final uri = Uri.tryParse(url);
        if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
          continue;
        }

        final version = tag.trim().replaceFirst(RegExp(r'^[vV]'), '');
        if (version.isEmpty) return null;
        return AppRelease(version: version, apkUrl: url);
      }
      return null;
    } on DioException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<String> downloadApk(
    AppRelease release, {
    required void Function(int received, int total) onProgress,
  }) async {
    final temporaryDirectory = await getTemporaryDirectory();
    final safeVersion = release.version.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    final filePath =
        '${temporaryDirectory.path}${Platform.pathSeparator}beat_that_$safeVersion.apk';

    await _dio.download(
      release.apkUrl,
      filePath,
      onReceiveProgress: onProgress,
      deleteOnError: true,
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );

    final file = File(filePath);
    if (!await file.exists() || await file.length() < 2) {
      throw const FormatException('El archivo APK está vacío o incompleto.');
    }
    final signature = await file.openRead(0, 2).first;
    if (signature.length != 2 || signature[0] != 0x50 || signature[1] != 0x4b) {
      throw const FormatException('El archivo descargado no es un APK válido.');
    }
    return filePath;
  }

  static bool isNewerVersion(String latest, String current) {
    final latestVersion = _parseVersion(latest);
    final currentVersion = _parseVersion(current);
    if (latestVersion == null || currentVersion == null) return false;

    final componentCount =
        latestVersion.core.length > currentVersion.core.length
        ? latestVersion.core.length
        : currentVersion.core.length;
    for (var index = 0; index < componentCount; index++) {
      final latestComponent = index < latestVersion.core.length
          ? latestVersion.core[index]
          : '0';
      final currentComponent = index < currentVersion.core.length
          ? currentVersion.core[index]
          : '0';
      final comparison = _compareNumericIdentifiers(
        latestComponent,
        currentComponent,
      );
      if (comparison != 0) {
        return comparison > 0;
      }
    }

    final latestPrerelease = latestVersion.prereleaseIdentifiers;
    final currentPrerelease = currentVersion.prereleaseIdentifiers;
    if (latestPrerelease == null) return currentPrerelease != null;
    if (currentPrerelease == null) return false;

    final identifierCount = latestPrerelease.length > currentPrerelease.length
        ? latestPrerelease.length
        : currentPrerelease.length;
    for (var index = 0; index < identifierCount; index++) {
      if (index >= latestPrerelease.length) return false;
      if (index >= currentPrerelease.length) return true;

      final latestIdentifier = latestPrerelease[index];
      final currentIdentifier = currentPrerelease[index];
      if (latestIdentifier == currentIdentifier) continue;

      final latestIsNumeric = RegExp(r'^\d+$').hasMatch(latestIdentifier);
      final currentIsNumeric = RegExp(r'^\d+$').hasMatch(currentIdentifier);
      if (latestIsNumeric && currentIsNumeric) {
        return _compareNumericIdentifiers(latestIdentifier, currentIdentifier) >
            0;
      }
      if (latestIsNumeric != currentIsNumeric) return !latestIsNumeric;
      return latestIdentifier.compareTo(currentIdentifier) > 0;
    }

    return false;
  }

  static int _compareNumericIdentifiers(String left, String right) {
    if (left.length != right.length) {
      return left.length.compareTo(right.length);
    }
    return left.compareTo(right);
  }

  static _ParsedVersion? _parseVersion(String value) {
    final normalized = value.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final withoutBuild = normalized.split('+').first;
    final prereleaseSeparator = withoutBuild.indexOf('-');
    final coreText = prereleaseSeparator == -1
        ? withoutBuild
        : withoutBuild.substring(0, prereleaseSeparator);
    final prereleaseText = prereleaseSeparator == -1
        ? null
        : withoutBuild.substring(prereleaseSeparator + 1);
    final core = coreText.split('.');
    if (core.isEmpty ||
        core.any(
          (part) =>
              !RegExp(r'^\d+$').hasMatch(part) ||
              (part.length > 1 && part.startsWith('0')),
        )) {
      return null;
    }

    List<String>? prereleaseIdentifiers;
    if (prereleaseText != null) {
      if (!RegExp(r'^[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*$')
          .hasMatch(prereleaseText)) {
        return null;
      }
      prereleaseIdentifiers = prereleaseText.split('.');
      if (prereleaseIdentifiers.any(
        (identifier) =>
            RegExp(r'^\d+$').hasMatch(identifier) &&
            identifier.length > 1 &&
            identifier.startsWith('0'),
      )) {
        return null;
      }
    }

    return _ParsedVersion(core, prereleaseIdentifiers);
  }
}

class _ParsedVersion {
  const _ParsedVersion(this.core, this.prereleaseIdentifiers);

  final List<String> core;
  final List<String>? prereleaseIdentifiers;
}
