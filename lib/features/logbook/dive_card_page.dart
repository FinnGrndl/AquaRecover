import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/logbook/dive_log.dart';
import '../../core/platform/share_service.dart';
import '../../l10n/l10n.dart';
import '../../l10n/model_labels.dart';
import '../../shared/widgets/app_dialog.dart';
import '../timeline/timeline_theme.dart';
import 'dive_card.dart';
import 'logbook_media.dart';
import 'logbook_widgets.dart';

/// Shows a dive's [DiveCard], lets the person choose its photo, and shares
/// or saves it as a PNG.
class DiveCardPage extends StatefulWidget {
  const DiveCardPage({
    super.key,
    required this.dive,
    this.site,
    this.media = const LogbookMedia(),
    this.shareService = const ShareService(),
  });

  final Dive dive;
  final DiveSite? site;
  final LogbookMedia media;
  final ShareService shareService;

  @override
  State<DiveCardPage> createState() => _DiveCardPageState();
}

class _DiveCardPageState extends State<DiveCardPage> {
  final _card = GlobalKey();
  late final List<DiveMedia> _photos = [
    for (final m in widget.dive.media)
      if (!m.isVideo) m,
  ];
  late final Map<String, Future<Uint8List?>> _thumbnails = {
    for (final m in _photos) m.key: widget.media.thumbnail(m),
  };

  /// Key of the chosen photo, `null` for none.
  String? _chosen;
  Uint8List? _photo;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_photos.isNotEmpty) _choose(_photos.first);
  }

  Future<void> _choose(DiveMedia? media) async {
    setState(() {
      _chosen = media?.key;
      if (media == null) _photo = null;
    });
    if (media == null) return;
    final bytes = await widget.media.cardPhoto(media);
    if (!mounted || _chosen != media.key) return;
    // A file that is gone or cannot be drawn leaves the card without one.
    var usable = bytes != null;
    if (bytes != null) {
      await precacheImage(
        MemoryImage(bytes),
        context,
        onError: (_, _) => usable = false,
      );
    }
    if (!mounted || _chosen != media.key) return;
    setState(() {
      _photo = usable ? bytes : null;
      if (!usable) _chosen = null;
    });
  }

  Future<Uint8List> _render() async {
    final boundary =
        _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: DiveCard.pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  String get _fileName =>
      'aquarecover-${widget.dive.start.toIso8601String().substring(0, 10)}'
      '${widget.dive.number > 0 ? '-${widget.dive.number}' : ''}.png';

  Future<void> _run(Future<void> Function(Uint8List png) action) async {
    setState(() => _busy = true);
    try {
      await action(await _render());
    } on Object catch (error) {
      if (!mounted) return;
      final l10n = context.l10n;
      await showAppDialog<void>(
        context: context,
        builder: (dialog) => CupertinoAlertDialog(
          title: Text(l10n.somethingWentWrong),
          content: Text(localizedErrorMessage(l10n, error)),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(l10n.ok),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(Rect? origin) => _run((png) async {
    final folder = Directory(
      p.join((await getTemporaryDirectory()).path, 'dive_card'),
    );
    await folder.create(recursive: true);
    final file = File(p.join(folder.path, _fileName));
    await file.writeAsBytes(png, flush: true);
    await widget.shareService.shareFiles([file.path], origin: origin);
  });

  Future<void> _save() => _run(
    (png) => widget.media.saveFile(_fileName, png, mimeType: 'image/png'),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TimelineTheme(
      child: CupertinoPageScaffold(
        backgroundColor: TimelineColors.background,
        navigationBar: CupertinoNavigationBar(
          backgroundColor: TimelineColors.background,
          middle: Text(l10n.shareDive),
        ),
        child: SafeArea(
          // Not a lazy list: the card must exist to be drawn even when it is
          // scrolled away.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        border: Border.all(color: TimelineColors.stroke),
                      ),
                      child: FittedBox(
                        child: RepaintBoundary(
                          key: _card,
                          child: DiveCard(
                            key: const Key('dive_card'),
                            dive: widget.dive,
                            site: widget.site,
                            photo: _photo,
                          ),
                        ),
                      ),
                    ),
                    if (_photos.isNotEmpty) ...[
                      LogbookHeading(l10n.cardPhoto),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _choice(null, l10n.cardNoPhoto),
                          for (final (i, m) in _photos.indexed)
                            _choice(
                              m,
                              l10n.cardPhotoNumber(i + 1, _photos.length),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        if (widget.shareService.isAvailable)
                          Builder(
                            builder: (button) => LogbookActionButton(
                              key: const Key('dive_card_share'),
                              icon: CupertinoIcons.share,
                              label: l10n.share,
                              primary: true,
                              onPressed: _busy
                                  ? null
                                  : () => _share(shareOriginOf(button)),
                            ),
                          ),
                        LogbookActionButton(
                          key: const Key('dive_card_save'),
                          icon: CupertinoIcons.arrow_down_to_line,
                          label: l10n.saveAsFile,
                          primary: !widget.shareService.isAvailable,
                          onPressed: _busy ? null : _save,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.cardPrivacyNote,
                      style: const TextStyle(
                        color: TimelineColors.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(DiveMedia? media, String label) {
    final selected = _chosen == media?.key;
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('dive_card_photo_${media?.key ?? 'none'}'),
        onTap: _busy ? null : () => _choose(media),
        child: Container(
          width: 64,
          height: 64,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? TimelineColors.text : TimelineColors.stroke,
              width: selected ? 2 : 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ColoredBox(
              color: TimelineColors.fill,
              child: media == null
                  ? const Icon(
                      CupertinoIcons.nosign,
                      color: TimelineColors.secondaryText,
                    )
                  : FutureBuilder<Uint8List?>(
                      future: _thumbnails[media.key],
                      builder: (context, snapshot) => snapshot.data == null
                          ? const Icon(
                              CupertinoIcons.photo,
                              color: TimelineColors.secondaryText,
                            )
                          : Image.memory(
                              snapshot.data!,
                              fit: BoxFit.cover,
                              cacheWidth: 200,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
