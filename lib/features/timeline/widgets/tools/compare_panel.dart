import 'package:flutter/cupertino.dart';

import '../../../../core/models/media_kind.dart';
import '../../../../core/media/media_classifier.dart';
import '../../../../core/timeline/timeline_project.dart';
import '../../../../l10n/l10n.dart';
import '../../timeline_controller.dart';
import '../../timeline_theme.dart';
import 'tool_controls.dart';

/// Shows the selected clip's unedited original in the movie: first and then
/// dissolving, under a moving divider, or beside the restored picture.
class ComparePanel extends StatelessWidget {
  const ComparePanel({
    super.key,
    required this.controller,
    required this.onMode,
  });

  final TimelineController controller;

  /// Called with the chosen mode; the page measures the clip's media first.
  final ValueChanged<ClipCompareMode> onMode;

  static bool _isRaw(TimelineClip clip) {
    try {
      return MediaClassifier.classify(clip.path) == MediaKind.rawPhoto;
    } on UnsupportedError {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final clip = controller.selectedClip;
    final compare = clip?.compare ?? ClipCompare.none;
    return ToolPanelBody(
      header: ToolHeader(
        title: l10n.toolCompare,
        subtitle: selectionName(l10n, controller),
      ),
      children: [
        if (clip == null || _isRaw(clip))
          ToolEmptyNote(
            clip == null ? l10n.selectClipToCompare : l10n.compareNotForRaw,
          )
        else ...[
          ToolSegmented<ClipCompareMode>(
            key: const Key('timeline_compare_mode'),
            value: compare.mode,
            options: {
              ClipCompareMode.none: l10n.compareOff,
              ClipCompareMode.reveal: l10n.compareReveal,
              ClipCompareMode.wipe: l10n.compareWipe,
              ClipCompareMode.split: l10n.beforeAfterSplit,
            },
            onChanged: onMode,
          ),
          if (compare.isEnabled)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.beforeAfterLabels,
                      style: const TextStyle(
                        color: TimelineColors.text,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  CupertinoSwitch(
                    key: const Key('timeline_compare_labels'),
                    value: compare.beforeLabel.isNotEmpty,
                    onChanged: (show) => controller.setCompare(
                      ClipCompare(
                        mode: compare.mode,
                        mediaAspect: compare.mediaAspect,
                        beforeLabel: show ? l10n.beforeLabel : '',
                        afterLabel: show ? l10n.afterLabel : '',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            switch (compare.mode) {
              ClipCompareMode.none => l10n.compareOffHint,
              ClipCompareMode.reveal => l10n.compareRevealHint,
              ClipCompareMode.wipe => l10n.compareWipeHint,
              ClipCompareMode.split => l10n.beforeAfterSplitHelp,
            },
            style: const TextStyle(
              color: TimelineColors.secondaryText,
              fontSize: 12,
            ),
          ),
        ],
      ],
    );
  }
}
