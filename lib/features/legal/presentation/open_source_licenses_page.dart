import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class OpenSourceLicensesPage extends StatelessWidget {
  const OpenSourceLicensesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Open-source licenses')),
      body: ListView(
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.article_outlined),
            title: const Text('Flutter and Dart packages'),
            subtitle: const Text('View licenses registered by resolved packages'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Connectly',
              applicationVersion: '2.1.0',
            ),
          ),
          _LicenseAssetTile(
            title: 'Resolved package license inventory',
            subtitle: 'Generated notices for the locked Dart and Flutter packages',
            assetPath: 'assets/licenses/dependencies/LICENSE_INDEX.md',
          ),
          _LicenseAssetTile(
            title: 'Third-party licence release audit',
            subtitle: 'Declared dependency inventory and outstanding distribution checks',
            assetPath: 'assets/legal/THIRD_PARTY_LICENSE_AUDIT.md',
          ),
          _LicenseAssetTile(
            title: 'Third-party licence release audit',
            subtitle: 'Declared dependency inventory and outstanding distribution checks',
            assetPath: 'assets/legal/THIRD_PARTY_LICENSE_AUDIT.md',
          ),
          const Divider(),
          const ListTile(
            title: Text('FFmpegKit'),
            subtitle: Text('FFmpeg 8.1.2 — Full non-GPL variant, package 2.5.8'),
          ),
          _LicenseAssetTile(
            title: 'FFmpegKit native notices',
            subtitle: 'Android, iOS, macOS, Windows and Linux third-party notices',
            assetPath: 'assets/licenses/THIRD_PARTY_NOTICES.md',
          ),
          _LicenseAssetTile(
            title: 'GNU LGPL 3.0',
            subtitle: 'FFmpegKit library license',
            assetPath: 'assets/licenses/ffmpeg/LGPL-3.0.txt',
          ),
          _LicenseAssetTile(
            title: 'GNU GPL 3.0',
            subtitle: 'License text accompanying the LGPLv3 notice',
            assetPath: 'assets/licenses/ffmpeg/GPL-3.0.txt',
          ),
          for (final platform in <String>[
            'android',
            'ios',
            'macos',
            'windows',
            'linux',
          ])
            _LicenseAssetTile(
              title: '${platform.toUpperCase()} native notice',
              subtitle: 'Exact native FFmpegKit NOTICE.txt',
              assetPath: 'assets/licenses/ffmpeg/native/$platform/NOTICE.txt',
            ),
        ],
      ),
    );
  }
}

class _LicenseAssetTile extends StatelessWidget {
  const _LicenseAssetTile({
    required this.title,
    required this.subtitle,
    required this.assetPath,
  });

  final String title;
  final String subtitle;
  final String assetPath;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.description_outlined),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        try {
          final content = await rootBundle.loadString(assetPath);
          if (!context.mounted) return;
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => _LicenseTextPage(title: title, content: content),
            ),
          );
        } catch (_) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This license notice has not been bundled yet.'),
            ),
          );
        }
      },
    );
  }
}

class _LicenseTextPage extends StatelessWidget {
  const _LicenseTextPage({required this.title, required this.content});

  final String title;
  final String content;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SelectionArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: SelectableText(
            content,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  height: 1.45,
                ),
          ),
        ),
      ),
    );
  }
}
