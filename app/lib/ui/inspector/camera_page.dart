import 'package:flutter/cupertino.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../core/model/project.dart';
import '../../core/model/resolve.dart';
import '../../editor/editor.dart';
import 'widgets.dart';

/// Camera position/zoom/rotation at the current frame, with key buttons.
class CameraPage extends StatelessWidget {
  const CameraPage({super.key, required this.editor});

  final Editor editor;

  @override
  Widget build(BuildContext context) {
    final doc = editor.doc;
    final p = editor.project;
    final f = doc.frame;
    final cam = p.cameraAt(f);
    final hasKey = p.camera.containsKey(f);

    /// One undo step per committed field edit.
    void write(CameraKey c) => doc.setCameraKey(f, c);

    final status = hasKey
        ? 'Keyframe at frame ${f + 1}'
        : p.camera.isEmpty
        ? 'No camera keys — default framing'
        : 'Interpolated at frame ${f + 1}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Camera · Frame ${f + 1}', first: true),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              Icon(
                hasKey ? CupertinoIcons.suit_diamond_fill : CupertinoIcons.suit_diamond,
                size: 11,
                color: hasKey
                    ? MacosColors.systemGreenColor.resolveFrom(context)
                    : secondaryLabelColor(context),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  status,
                  key: const Key('camera.status'),
                  style: inspectorTextStyle(context, color: secondaryLabelColor(context)),
                ),
              ),
            ],
          ),
        ),
        LabeledRow(
          label: 'X',
          child: NumberField(
            key: const Key('camera.x'),
            value: cam.x,
            decimals: 1,
            width: 72,
            onChanged: (v) => write(cam.copyWith(x: v)),
          ),
        ),
        LabeledRow(
          label: 'Y',
          child: NumberField(
            key: const Key('camera.y'),
            value: cam.y,
            decimals: 1,
            width: 72,
            onChanged: (v) => write(cam.copyWith(y: v)),
          ),
        ),
        LabeledRow(
          label: 'Zoom',
          child: NumberField(
            key: const Key('camera.zoom'),
            value: (cam.zoom * 100).roundToDouble(),
            min: 5,
            max: 2000,
            step: 5,
            width: 72,
            suffix: '%',
            onChanged: (v) => write(cam.copyWith(zoom: (v / 100).clamp(0.05, 20).toDouble())),
          ),
        ),
        LabeledRow(
          label: 'Rotation',
          child: NumberField(
            key: const Key('camera.rotation'),
            value: cam.rotation,
            min: -36000,
            max: 36000,
            decimals: 1,
            width: 72,
            suffix: '°',
            onChanged: (v) => write(cam.copyWith(rotation: v)),
          ),
        ),
        const SectionHeader('Keys'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            InspectorPushButton(
              key: const Key('camera.setKey'),
              label: hasKey ? 'Update Key' : 'Set Key',
              icon: CupertinoIcons.suit_diamond_fill,
              primary: true,
              color: hasKey ? MacosColors.systemGreenColor.resolveFrom(context) : null,
              onPressed: () => write(cam),
            ),
            InspectorPushButton(
              key: const Key('camera.deleteKey'),
              label: 'Delete Key',
              onPressed: hasKey ? () => doc.deleteCameraKey(f) : null,
            ),
            InspectorPushButton(
              key: const Key('camera.reset'),
              label: 'Reset',
              onPressed: () => write(p.defaultCamera),
            ),
            InspectorPushButton(
              key: const Key('camera.clear'),
              label: 'Clear All',
              onPressed: p.camera.isEmpty ? null : doc.clearCamera,
            ),
          ],
        ),
      ],
    );
  }
}
