/// About Pompedin (spec §7.1, library list updated for the Flutter build).
library;

import '../inspector/widgets.dart' show secondaryLabelColor;

import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import 'dialog_panel.dart';

/// A third-party component credited in the About panel.
class ThirdPartyNotice {
  const ThirdPartyNotice(this.name, this.description, this.license);
  final String name;
  final String description;
  final String license;
}

const thirdPartyNotices = [
  ThirdPartyNotice('Flutter', 'UI toolkit and engine', 'BSD-3-Clause — © The Flutter Authors'),
  ThirdPartyNotice('macos_ui', 'Native macOS widgets', 'MIT — © the macos_ui authors'),
  ThirdPartyNotice(
    'file_selector, path_provider, shared_preferences',
    'Flutter platform plugins',
    'BSD-3-Clause — © The Flutter Authors',
  ),
  ThirdPartyNotice('image', 'Image encoding and decoding', 'MIT — © Brendan Duncan'),
  ThirdPartyNotice('audioplayers', 'Soundtrack playback', 'MIT — © Blue Fire'),
  ThirdPartyNotice(
    'FFmpeg 9.0.2',
    'MP4 export and audio decoding',
    'LGPL 2.1+ — © the FFmpeg developers',
  ),
];

/// Shows the About panel. [openCrashReports] adds the diagnostics button.
Future<void> showAboutPompedin(
  BuildContext context, {
  required String version,
  VoidCallback? openCrashReports,
}) {
  return showPanel<void>(
    context,
    barrierDismissible: true,
    builder: (ctx) => _AboutPanel(version: version, openCrashReports: openCrashReports),
  );
}

class _AboutPanel extends StatelessWidget {
  const _AboutPanel({required this.version, this.openCrashReports});

  final String version;
  final VoidCallback? openCrashReports;

  @override
  Widget build(BuildContext context) {
    final typo = MacosTheme.of(context).typography;
    final muted = secondaryLabelColor(context);
    void close() => Navigator.of(context).pop();
    return DialogPanel(
      width: 380,
      onEscape: close,
      onEnter: close,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(size: 64),
            const SizedBox(height: 10),
            Text('Pompedin', style: typo.title2.copyWith(fontWeight: FontWeight.w700)),
            if (version.isNotEmpty)
              Text(
                'Version ${version.startsWith('v') ? version.substring(1) : version}',
                key: const Key('about.version'),
                style: typo.caption1.copyWith(color: muted),
              ),
            const SizedBox(height: 10),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(text: 'Created by '),
                  TextSpan(
                    text: 'Ethan / Nikolai "Cinemint" Hill',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: typo.body,
            ),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(text: 'Licensed under the '),
                  TextSpan(
                    text: 'BSD License',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              style: typo.body,
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'THIRD-PARTY SOFTWARE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: muted,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final n in thirdPartyNotices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n.name, style: typo.body.copyWith(fontWeight: FontWeight.w600)),
                            Text(
                              '${n.description} · ${n.license}',
                              style: typo.caption1.copyWith(color: muted),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (openCrashReports != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Crash reports are recorded to a local log; nothing is sent.',
                  style: typo.caption1.copyWith(color: muted),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: PushButton(
                  controlSize: ControlSize.regular,
                  secondary: true,
                  onPressed: openCrashReports,
                  child: const Text('Open Crash Reports Folder'),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: PushButton(
                key: const Key('about.close'),
                controlSize: ControlSize.large,
                onPressed: close,
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
