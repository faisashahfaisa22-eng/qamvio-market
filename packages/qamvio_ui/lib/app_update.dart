import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdate {
  const AppUpdate({
    required this.appName,
    required this.currentVersion,
    required this.latestVersion,
    required this.minimumSupportedVersion,
    required this.downloadUri,
    required this.releaseNotes,
    required this.isRequired,
  });

  final String appName;
  final String currentVersion;
  final String latestVersion;
  final String minimumSupportedVersion;
  final Uri downloadUri;
  final String releaseNotes;
  final bool isRequired;
}

class AppUpdateService {
  AppUpdateService._();

  static const _manifestUrl =
      'https://raw.githubusercontent.com/faisashahfaisa22-eng/qamvio-market/main/app_updates.json';

  /// Compares numeric version segments, so 1.0.10 is newer than 1.0.9.
  /// Build metadata (for example +13) is ignored.
  static int compareVersions(String left, String right) {
    final leftParts = _versionParts(left);
    final rightParts = _versionParts(right);
    if (leftParts == null || rightParts == null) return 0;

    final length = leftParts.length > rightParts.length
        ? leftParts.length
        : rightParts.length;
    for (var index = 0; index < length; index++) {
      final a = index < leftParts.length ? leftParts[index] : 0;
      final b = index < rightParts.length ? rightParts[index] : 0;
      if (a != b) return a.compareTo(b);
    }
    return 0;
  }

  static List<int>? _versionParts(String value) {
    final core = value.trim().split('+').first.split('-').first;
    final parts = core.split('.');
    if (parts.isEmpty || parts.length > 4) return null;
    final numbers = <int>[];
    for (final part in parts) {
      final number = int.tryParse(part);
      if (number == null || number < 0) return null;
      numbers.add(number);
    }
    return numbers;
  }

  static Future<AppUpdate?> check(String appId) async {
    if (appId != 'buyer' && appId != 'seller') return null;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);

    try {
      final manifestUri = Uri.parse(_manifestUrl).replace(
        queryParameters: {
          'cache_bust': DateTime.now().millisecondsSinceEpoch.toString(),
        },
      );
      final request = await client
          .getUrl(manifestUri)
          .timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');

      final response =
          await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != HttpStatus.ok) return null;

      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['schemaVersion'] != 1) return null;

      final apps = decoded['apps'];
      if (apps is! Map) return null;
      final config = apps[appId];
      if (config is! Map) return null;

      final latestVersion = config['latestVersion'];
      if (latestVersion is! String || _versionParts(latestVersion) == null) {
        return null;
      }

      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      if (_versionParts(currentVersion) == null ||
          compareVersions(latestVersion, currentVersion) <= 0) {
        return null;
      }

      final minimumValue = config['minimumSupportedVersion'];
      final minimumVersion = minimumValue is String &&
              _versionParts(minimumValue) != null
          ? minimumValue
          : currentVersion;
      if (compareVersions(latestVersion, minimumVersion) < 0) return null;

      final downloadValue = config['downloadUrl'];
      if (downloadValue is! String) return null;
      final downloadUri = Uri.tryParse(downloadValue);
      final assetName =
          appId == 'buyer' ? 'qamvio-market.apk' : 'qamvio-seller.apk';
      final expectedPath =
          '/faisashahfaisa22-eng/qamvio-market/releases/latest/download/$assetName';
      if (downloadUri == null ||
          downloadUri.scheme != 'https' ||
          downloadUri.host != 'github.com' ||
          downloadUri.path != expectedPath) {
        return null;
      }

      final notes = config['releaseNotes'];
      return AppUpdate(
        appName: appId == 'buyer' ? 'QAMVIO MARKET' : 'QAMVIO SELLER',
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        minimumSupportedVersion: minimumVersion,
        downloadUri: downloadUri,
        releaseNotes: notes is String ? notes.trim() : '',
        isRequired: config['forceUpdate'] == true ||
            compareVersions(currentVersion, minimumVersion) < 0,
      );
    } catch (_) {
      // An unavailable update server must never prevent the app from opening.
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

class AppUpdateGate extends StatefulWidget {
  const AppUpdateGate({
    super.key,
    required this.appId,
    required this.child,
  });

  final String appId;
  final Widget child;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate> {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted) unawaited(_checkForUpdate());
      });
    });
  }

  Future<void> _checkForUpdate() async {
    if (_checked) return;
    _checked = true;

    final update = await AppUpdateService.check(widget.appId);
    if (!mounted || update == null) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: !update.isRequired,
      builder: (dialogContext) => PopScope(
        canPop: !update.isRequired,
        child: AlertDialog(
          title: Text(update.isRequired
              ? 'اړین اپډېټ'
              : 'د ${update.appName} نوی اپډېټ'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('اوسنۍ نسخه: ${update.currentVersion}'),
              Text('نوې نسخه: ${update.latestVersion}'),
              if (update.releaseNotes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(update.releaseNotes),
              ],
              const SizedBox(height: 12),
              const Text(
                'له ډاونلوډ وروسته د Android د Install تڼۍ کېکاږه.',
              ),
            ],
          ),
          actions: [
            if (!update.isRequired)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('وروسته'),
              ),
            FilledButton(
              onPressed: () async {
                try {
                  final opened = await launchUrl(
                    update.downloadUri,
                    mode: LaunchMode.externalApplication,
                  );
                  if (!opened && mounted) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text('د اپډېټ لینک پرانیستل نه شول.'),
                      ),
                    );
                  } else if (opened &&
                      !update.isRequired &&
                      dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                } catch (_) {
                  if (mounted) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text('د اپډېټ ډاونلوډ پیل نه شو. بیا هڅه وکړه.'),
                      ),
                    );
                  }
                }
              },
              child: const Text('اوس اپډېټ کړه'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
