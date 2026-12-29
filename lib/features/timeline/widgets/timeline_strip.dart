import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../core/timeline/timeline_project.dart';
import '../timeline_controller.dart';
import '../timeline_theme.dart';
import 'tools/transition_panel.dart';
import 'track_options_sheet.dart';
import '../../../shared/widgets/app_tooltip.dart';
import '../../../shared/widgets/mouse_drag_scroll.dart';
import '../../../l10n/timeline_labels.dart';
import '../../../l10n/l10n.dart';

/// Pixels per second of the timeline, shared by the strip and the zoom
/// buttons in the transport row.
class TimelineZoom extends ValueNotifier<double> {
  TimelineZoom([super.value = 56]);

  static const min = 12.0;
  static const max = 320.0;

  void zoomIn() => value = (value * 1.5).clamp(min, max);
  void zoomOut() => value = (value / 1.5).clamp(min, max);
  bool get canZoomIn => value < max - .01;
  bool get canZoomOut => value > min + .01;
}

/// The multi-lane timeline. The playhead stays fixed in the centre and
/// everything scrolls under it, which keeps scrubbing one-handed on a phone.
///
/// From the top: the ruler, overlay lanes (the highest layer on top, as in
/// iMovie), the magnetic main track with transition buttons between clips
/// and an Add button at its end, then audio lanes. A tap selects an item;
/// the selected overlay or sound moves with a drag (snapping to the playhead
/// and other edges, vertically to another lane), and every selected item
/// has trim handles. Touch and hold a main clip to reorder it. Pinch, or
/// the zoom buttons, change the scale. Lanes shrink to thin bars when
/// [compact].
class TimelineStrip extends StatefulWidget {
  const TimelineStrip({
    super.key,
    required this.controller,
    this.zoom,
    this.compact = false,
    this.onScrubStart,
    this.onAdd,
    this.onAddText,
    this.onAddOverlay,
    this.onAddAudio,
    this.onJunction,
    this.activeJunction,
    this.viewportHeight,
    this.onAddMediaToTrack,
    this.onAddTitleToTrack,
    this.onAddAudioToTrack,
    this.onMoveClipToTrack,
  });

  final TimelineController controller;
  final TimelineZoom? zoom;
  final bool compact;
  final VoidCallback? onScrubStart;

  /// The "+" at the end of the main track.
  final VoidCallback? onAdd;

  /// The buttons in the empty lane above the overlays and below the sounds,
  /// which keep the extra tracks visible before anything is on them.
  final VoidCallback? onAddText;
  final VoidCallback? onAddOverlay;
  final VoidCallback? onAddAudio;

  /// A tap on the transition button before clip `index`.
  final ValueChanged<int>? onJunction;

  /// The junction whose Transition panel is open.
  final int? activeJunction;

  /// Height the strip may take. When its tracks need more, it scrolls
  /// vertically instead of shrinking to the thin overview.
  final double? viewportHeight;

  /// "Add media here", "Add text here", and "Add audio here" in a track's
  /// menu, with the track's lane.
  final ValueChanged<int>? onAddMediaToTrack;
  final ValueChanged<int>? onAddTitleToTrack;
  final ValueChanged<int>? onAddAudioToTrack;

  /// A main clip dropped onto a video track lane (or past the last one for
  /// a new track) at timeline time `start`. Without it the strip moves the
  /// clip itself, assuming 16:9 media.
  final void Function(String clipId, int lane, double start)? onMoveClipToTrack;

  /// Smallest height that shows the full strip with no extra tracks; below
  /// it only the thin overview fits.
  static double get minFullHeight => heightFor(overlayLanes: 0, audioLanes: 0);
  static const rulerHeight = 22.0;
  static const mainHeight = 56.0;
  static const overlayHeight = 36.0;
  static const audioHeight = 30.0;
  static const compactHeight = 8.0;
  static const leadingWidth = 40.0;

  static double _gap(bool compact) => compact ? 3 : 4;

  /// Height of a strip with these lanes.
  static double heightFor({
    required int overlayLanes,
    required int audioLanes,
    bool compact = false,
  }) {
    // A full strip keeps one empty lane on each side for adding to.
    if (!compact) {
      overlayLanes++;
      audioLanes++;
    }
    final gap = _gap(compact);
    final o = compact ? compactHeight : overlayHeight;
    final a = compact ? compactHeight : audioHeight;
    return rulerHeight +
        overlayLanes * (o + gap) +
        mainHeight +
        6 +
        audioLanes * (a + gap) +
        6;
  }

  /// Height for [project]'s lanes.
  static double heightOf(TimelineProject project, {bool compact = false}) =>
      heightFor(
        overlayLanes: project.videoTracks.length,
        audioLanes: project.audioTracks.length,
        compact: compact,
      );

  @override
  State<TimelineStrip> createState() => _TimelineStripState();
}

/// A pan that starts at the touch slop rather than the larger pan slop, so
/// dragging a selected item wins over scrolling the timeline.
class _ItemDragRecognizer extends PanGestureRecognizer {
  _ItemDragRecognizer({super.debugOwner});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      globalDistanceMoved.abs() >
      computeHitSlop(pointerDeviceKind, gestureSettings);
}

enum _ItemKind { clip, overlay, audio }

class _Item {
  const _Item({
    required this.id,
    required this.kind,
    required this.start,
    required this.duration,
    required this.lane,
  });

  final String id;
  final _ItemKind kind;
  final double start;
  final double duration;
  final int lane;

  double get end => start + duration;
}

class _TimelineStripState extends State<TimelineStrip> {
  final _scroll = ScrollController();
  final _contentKey = GlobalKey();
  late TimelineZoom _zoom = widget.zoom ?? TimelineZoom();
  double _scaleStart = 56;
  bool _userScrolling = false;

  // Moving an overlay or sound.
  String? _moveId;
  double _moveStart = 0;
  Offset _moveOrigin = Offset.zero;
  double? _snappedTo;
  bool _dropNewLane = false;

  // Trimming.
  String? _trimId;
  double _trimEdgeTime = 0;
  Offset _trimOrigin = Offset.zero;

  // Reordering the main track.
  int? _reorderFrom;
  double _reorderX = 0;
  double _reorderY = 0;
  int? _reorderTo;

  /// While a main clip is dragged off the main track: the video lane it
  /// would land on (`_overlayLanes` for a new track).
  int? _clipToLane;

  /// While an overlay is dragged onto the main track: where it would go.
  int? _toMainIndex;

  final _vertical = ScrollController();
  bool _verticalPlaced = false;

  TimelineController get _controller => widget.controller;
  double get _pps => _zoom.value;
  bool get _compact => widget.compact;
  double get _overlayH =>
      _compact ? TimelineStrip.compactHeight : TimelineStrip.overlayHeight;
  double get _audioH =>
      _compact ? TimelineStrip.compactHeight : TimelineStrip.audioHeight;
  double get _gap => TimelineStrip._gap(_compact);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncToPlayhead);
    _zoom.addListener(_onZoom);
  }

  @override
  void didUpdateWidget(TimelineStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncToPlayhead);
      widget.controller.addListener(_syncToPlayhead);
    }
    if (widget.zoom != null && widget.zoom != _zoom) {
      _zoom.removeListener(_onZoom);
      if (oldWidget.zoom == null) _zoom.dispose();
      _zoom = widget.zoom!..addListener(_onZoom);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncToPlayhead);
    _zoom.removeListener(_onZoom);
    if (widget.zoom == null) _zoom.dispose();
    _scroll.dispose();
    _vertical.dispose();
    super.dispose();
  }

  void _onZoom() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncToPlayhead());
  }

  void _syncToPlayhead() {
    if (_userScrolling || !_scroll.hasClients) return;
    final target = _controller.playhead * _pps;
    if ((_scroll.offset - target).abs() > 0.5) {
      _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScrolling = true;
      widget.onScrubStart?.call();
    }
    if (_userScrolling && notification is ScrollUpdateNotification) {
      _controller.seek(_scroll.offset / _pps);
    }
    if (notification is ScrollEndNotification) {
      _userScrolling = false;
    }
    return false;
  }

  // -------------------------------------------------------------------
  // Geometry
  // -------------------------------------------------------------------

  int get _overlayLanes => _controller.project.videoTracks.length;
  int get _audioLanes => _controller.project.audioTracks.length;

  /// Overlay rows, counting the empty lane a full strip keeps on top.
  int get _overlaySlots => _overlayLanes + (_compact ? 0 : 1);

  double _overlayTop(int lane) =>
      TimelineStrip.rulerHeight +
      (_overlaySlots - 1 - lane) * (_overlayH + _gap);

  double get _mainTop =>
      TimelineStrip.rulerHeight + _overlaySlots * (_overlayH + _gap);

  double _audioTop(int lane) =>
      _mainTop + TimelineStrip.mainHeight + 6 + lane * (_audioH + _gap);

  Offset _local(Offset global) {
    final box = _contentKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  // -------------------------------------------------------------------
  // Moving overlays and sounds
  // -------------------------------------------------------------------

  void _moveStartGesture(_Item item, DragStartDetails details) {
    widget.onScrubStart?.call();
    _moveId = item.id;
    _moveStart = item.start;
    _moveOrigin = details.globalPosition;
    _snappedTo = null;
    _controller.beginGesture();
  }

  void _moveUpdate(_Item item, DragUpdateDetails details) {
    if (_moveId != item.id) return;
    final dx = (details.globalPosition.dx - _moveOrigin.dx) / _pps;
    final snap = _controller.snapStart(
      _moveStart + dx,
      item.duration,
      exclude: item.id,
      tolerance: 10 / _pps,
    );
    if (snap.snappedTo != null && snap.snappedTo != _snappedTo) {
      HapticFeedback.selectionClick();
    }
    _snappedTo = snap.snappedTo;
    final y = _local(details.globalPosition).dy;
    int lane;
    var newLane = false;
    // Over the main track, a photo or video asks to join it.
    final overMain =
        item.kind == _ItemKind.overlay &&
        y >= _mainTop &&
        y <= _mainTop + TimelineStrip.mainHeight &&
        _controller.canMoveToMain(item.id);
    final toMain = overMain
        ? _insertionIndex(_local(details.globalPosition).dx, _half)
        : null;
    if (toMain != _toMainIndex) setState(() => _toMainIndex = toMain);
    if (overMain) {
      _controller.moveItem(item.id, start: snap.start, resolveConflicts: false);
      return;
    }
    if (item.kind == _ItemKind.overlay) {
      final n = _overlayLanes;
      final row = ((y - TimelineStrip.rulerHeight) / (_overlayH + _gap))
          .floor();
      final slot = _overlaySlots - 1 - row;
      if (row < 0 || slot >= n) {
        lane = n;
        newLane = true;
      } else {
        lane = slot.clamp(0, n - 1);
      }
    } else {
      final m = _audioLanes;
      final row = ((y - _audioTop(0)) / (_audioH + _gap)).floor();
      if (row >= m) {
        lane = m;
        newLane = true;
      } else {
        lane = row.clamp(0, m - 1);
      }
    }
    setState(() {
      _dropNewLane = newLane;
    });
    _controller.moveItem(
      item.id,
      start: snap.start,
      // A lane past the last one makes a new lane once the drag ends.
      lane: newLane ? 1 << 20 : lane,
      resolveConflicts: false,
    );
  }

  void _moveEnd() {
    final id = _moveId;
    if (id == null) return;
    final toMain = _toMainIndex;
    if (toMain != null) {
      _controller.moveOverlayToMain(id, toMain);
    } else {
      _controller.moveItem(id);
    }
    _controller.endGesture();
    setState(() {
      _moveId = null;
      _snappedTo = null;
      _dropNewLane = false;
      _toMainIndex = null;
    });
  }

  double _half = 0;

  /// The video lane at strip height [y], `_overlayLanes` above the top
  /// track, or `null` when [y] is not above the main track.
  int? _videoLaneAt(double y) {
    if (y >= _mainTop - 2) return null;
    final row = ((y - TimelineStrip.rulerHeight) / (_overlayH + _gap)).floor();
    final slot = _overlaySlots - 1 - row;
    if (row < 0 || slot >= _overlayLanes) return _overlayLanes;
    return slot.clamp(0, _overlayLanes);
  }

  // -------------------------------------------------------------------
  // Trimming
  // -------------------------------------------------------------------

  void _trimStart(_Item item, TrimEdge edge, DragStartDetails details) {
    widget.onScrubStart?.call();
    _trimId = item.id;
    _trimEdgeTime = edge == TrimEdge.start ? item.start : item.end;
    _trimOrigin = details.globalPosition;
    _snappedTo = null;
    _controller.beginGesture();
  }

  void _trimUpdate(_Item item, TrimEdge edge, DragUpdateDetails details) {
    if (_trimId != item.id) return;
    var delta = (details.globalPosition.dx - _trimOrigin.dx) / _pps;
    if (item.kind != _ItemKind.clip) {
      final snap = _controller.snapTime(
        _trimEdgeTime + delta,
        exclude: item.id,
        tolerance: 10 / _pps,
      );
      if (snap.snappedTo != null && snap.snappedTo != _snappedTo) {
        HapticFeedback.selectionClick();
      }
      _snappedTo = snap.snappedTo;
      delta = snap.time - _trimEdgeTime;
    }
    _controller.trimItem(item.id, edge, delta);
  }

  void _trimEnd() {
    if (_trimId == null) return;
    _trimId = null;
    _snappedTo = null;
    _controller.endGesture();
  }

  // -------------------------------------------------------------------
  // Reordering
  // -------------------------------------------------------------------

  int _insertionIndex(double localX, double half) {
    final t = (localX - half) / _pps;
    final entries = _controller.layout.entries;
    var index = 0;
    for (final entry in entries) {
      if (entry.index == _reorderFrom) continue;
      if ((entry.start + entry.end) / 2 < t) index++;
    }
    return index;
  }

  // -------------------------------------------------------------------
  // Building
  // -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => LayoutBuilder(builder: _build),
    );
  }

  Widget _build(BuildContext context, BoxConstraints constraints) {
    final project = _controller.project;
    final layout = _controller.layout;
    final half = constraints.maxWidth / 2;
    _half = half;
    final contentWidth = layout.duration * _pps;
    final height = TimelineStrip.heightOf(project, compact: _compact);
    final selection = _controller.selection;
    final children = <Widget>[];
    final handles = <Widget>[];

    children.add(
      Positioned(
        left: half,
        width: contentWidth,
        top: 0,
        height: 18,
        child: CustomPaint(
          painter: _RulerPainter(
            pixelsPerSecond: _pps,
            duration: layout.duration,
            labelStyle: const TextStyle(
              color: TimelineColors.secondaryText,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );

    // A faint band per track, so an empty track still shows where it is.
    // One child for all bands, so adding or dropping a track mid-drag does
    // not shift the items' places in the stack and lose the gesture.
    if (!_compact) {
      // The track's name sits at the band's start, where items leave room.
      // A tap on the band, beside the items, opens the track's menu.
      // A name peeking out from behind a lane's first item reads as a
      // stray clip, so only empty lanes show it; the header still names it.
      bool used(TrackKind kind, int lane) => kind == TrackKind.video
          ? project.overlays.any((o) => o.lane == lane)
          : project.audioClips.any((a) => a.lane == lane);
      Widget band(
        double top,
        double h,
        bool dim,
        String label,
        TrackKind kind,
        int lane,
      ) {
        final name = used(kind, lane) ? '' : label;
        return Positioned(
          left: half,
          // On to where the strip stops scrolling, so the empty room after
          // a short movie opens the menu too.
          width: math.max(contentWidth + half, 1),
          top: top,
          height: h,
          child: GestureDetector(
            key: Key('timeline_band_${kind.name}_$lane'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _trackMenu(kind, lane),
            onLongPress: () => _trackMenu(kind, lane),
            onSecondaryTap: () => _trackMenu(kind, lane),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: dim ? const Color(0x06ffffff) : const Color(0x0dffffff),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: const TextStyle(
                        color: Color(0x66ffffff),
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      children.add(
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _moveId != null || _reorderFrom != null,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var lane = 0; lane < _overlayLanes; lane++)
                  band(
                    _overlayTop(lane),
                    _overlayH,
                    project.videoTrack(lane).hidden ||
                        project.videoTrack(lane).locked,
                    trackLabel(
                      context,
                      TrackKind.video,
                      lane,
                      project.videoTrack(lane),
                      project.videoTracks,
                    ),
                    TrackKind.video,
                    lane,
                  ),
                for (var lane = 0; lane < _audioLanes; lane++)
                  band(
                    _audioTop(lane),
                    _audioH,
                    project.audioTrack(lane).muted ||
                        project.audioTrack(lane).locked,
                    trackLabel(
                      context,
                      TrackKind.audio,
                      lane,
                      project.audioTrack(lane),
                      project.audioTracks,
                    ),
                    TrackKind.audio,
                    lane,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    // Main track.
    for (final entry in layout.entries) {
      final item = _Item(
        id: entry.clip.id,
        kind: _ItemKind.clip,
        start: entry.start,
        duration: entry.duration,
        lane: 0,
      );
      final selected = selection == TimelineSelection.clip(entry.clip.id);
      final lifted = _reorderFrom == entry.index;
      final left = half + entry.start * _pps;
      final width = math.max(8.0, entry.duration * _pps);
      final liftedTop = lifted && _clipToLane != null
          ? _reorderY - TimelineStrip.mainHeight / 2
          : _mainTop;
      children.add(
        Positioned(
          key: ValueKey('clip:${entry.index}'),
          left: lifted ? left + (_reorderX - (left + width / 2)) : left,
          width: width,
          top: liftedTop,
          height: TimelineStrip.mainHeight,
          child: Opacity(
            opacity: lifted ? .75 : 1,
            child: GestureDetector(
              onTap: () => _controller.select(entry.clip.id),
              onLongPressStart: (d) {
                HapticFeedback.mediumImpact();
                widget.onScrubStart?.call();
                setState(() {
                  _reorderFrom = entry.index;
                  _reorderX = _local(d.globalPosition).dx;
                  _reorderY = _local(d.globalPosition).dy;
                  _reorderTo = entry.index;
                  _clipToLane = null;
                });
              },
              onLongPressMoveUpdate: (d) => setState(() {
                _reorderX = _local(d.globalPosition).dx;
                _reorderY = _local(d.globalPosition).dy;
                // Dragged up onto a video track, the clip leaves the main
                // track there.
                _clipToLane =
                    _compact || !_controller.canMoveClipToTrack(entry.clip.id)
                    ? null
                    : _videoLaneAt(_reorderY);
                _reorderTo = _clipToLane != null
                    ? entry.index
                    : _insertionIndex(_reorderX, half);
              }),
              onLongPressEnd: (_) {
                final from = _reorderFrom, to = _reorderTo;
                final lane = _clipToLane;
                final start = math.max(
                  0.0,
                  (_reorderX - width / 2 - half) / _pps,
                );
                setState(() {
                  _reorderFrom = _reorderTo = null;
                  _clipToLane = null;
                });
                if (lane != null) {
                  final move = widget.onMoveClipToTrack;
                  if (move != null) {
                    move(entry.clip.id, lane, start);
                  } else {
                    _controller.moveClipToTrack(entry.clip.id, lane, start);
                  }
                } else if (from != null && to != null && from != to) {
                  _controller.reorder(from, to);
                }
              },
              child: _ClipTile(
                key: Key('timeline_clip_${entry.clip.id}'),
                entry: entry,
                selected: selected,
                overlapWidth: entry.overlapIn * _pps,
              ),
            ),
          ),
        ),
      );
      if (selected && _reorderFrom == null) {
        handles.addAll(
          _handles(item, left, width, _mainTop, TimelineStrip.mainHeight),
        );
      }
    }

    // Reorder insertion marker.
    // Where a lifted clip lands on a video track.
    if (_reorderFrom != null && _clipToLane != null) {
      final lane = _clipToLane!;
      children.add(
        Positioned(
          left: half - 2000,
          right: 0,
          top: lane >= _overlayLanes ? 2 : _overlayTop(lane),
          height: lane >= _overlayLanes ? 16 : _overlayH,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0x1fffffff),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0x99ffffff), width: .5),
              ),
            ),
          ),
        ),
      );
    }

    // Where an overlay dropped on the main track goes.
    if (_toMainIndex != null) {
      final entries = layout.entries;
      final t = _toMainIndex! >= entries.length
          ? (entries.isEmpty ? 0.0 : entries.last.end)
          : entries[_toMainIndex!].start;
      children.add(
        Positioned(
          left: half + t * _pps - 1.5,
          width: 3,
          top: _mainTop - 4,
          height: TimelineStrip.mainHeight + 8,
          child: const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: CupertinoColors.white,
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
            ),
          ),
        ),
      );
    }

    if (_reorderFrom != null && _reorderTo != null && _clipToLane == null) {
      final others = [
        for (final e in layout.entries)
          if (e.index != _reorderFrom) e,
      ];
      final t = _reorderTo! >= others.length
          ? (others.isEmpty ? 0.0 : others.last.end)
          : others[_reorderTo!].start;
      children.add(
        Positioned(
          left: half + t * _pps - 1.5,
          width: 3,
          top: _mainTop - 4,
          height: TimelineStrip.mainHeight + 8,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: CupertinoColors.white,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
        ),
      );
    }

    // Overlays.
    for (final overlay in project.overlays) {
      final start = math.max(0.0, overlay.start);
      final item = _Item(
        id: overlay.id,
        kind: _ItemKind.overlay,
        start: start,
        duration: overlay.duration,
        lane: overlay.lane,
      );
      final selected = selection == TimelineSelection.overlay(overlay.id);
      final track = project.videoTrack(overlay.lane);
      final left = half + start * _pps;
      final width = math.max(10.0, overlay.duration * _pps);
      final top = _overlayTop(overlay.lane);
      // Keyed, so markers added mid-drag cannot hand the dragged item's
      // gesture to another element.
      children.add(
        Positioned(
          key: ValueKey('overlay:${overlay.id}'),
          left: left,
          width: width,
          top: top,
          height: _overlayH,
          child: _movable(
            item,
            selected,
            locked: track.locked,
            dimmed: track.hidden,
            _LaneItem(
              key: Key('timeline_overlay_${overlay.id}'),
              color: overlay.kind == OverlayKind.text
                  ? TimelineColors.titleItem
                  : track.fullFrame
                  ? TimelineColors.videoTrackItem
                  : TimelineColors.overlayItem,
              icon: switch (overlay.kind) {
                OverlayKind.text => CupertinoIcons.textformat,
                OverlayKind.video => CupertinoIcons.film,
                OverlayKind.image => CupertinoIcons.photo,
              },
              label: _overlayLabel(context.l10n, overlay),
              semanticLabel: _describe(
                context.l10n,
                _overlayKindName(context.l10n, overlay),
                _overlayLabel(context.l10n, overlay),
                start,
                overlay.duration,
              ),
              selected: selected,
              compact: _compact,
              muted: overlay.isVideo && (overlay.gain <= 0 || track.muted),
              locked: track.locked,
            ),
          ),
        ),
      );
      if (selected && !_compact) {
        handles.addAll(_handles(item, left, width, top, _overlayH));
      }
    }

    // Audio.
    for (final audio in project.audioClips) {
      final start = math.max(0.0, audio.start);
      final item = _Item(
        id: audio.id,
        kind: _ItemKind.audio,
        start: start,
        duration: audio.duration,
        lane: audio.lane,
      );
      final selected = selection == TimelineSelection.audio(audio.id);
      final track = project.audioTrack(audio.lane);
      final left = half + start * _pps;
      final width = math.max(10.0, audio.duration * _pps);
      final top = _audioTop(audio.lane);
      final name = audio.name.isEmpty
          ? p.basenameWithoutExtension(audio.path)
          : audio.name;
      children.add(
        Positioned(
          key: ValueKey('audio:${audio.id}'),
          left: left,
          width: width,
          top: top,
          height: _audioH,
          child: _movable(
            item,
            selected,
            locked: track.locked,
            dimmed: track.muted,
            _LaneItem(
              key: Key('timeline_audio_${audio.id}'),
              color: TimelineColors.audioItem,
              icon: audio.role == AudioRole.extracted
                  ? CupertinoIcons.waveform
                  : CupertinoIcons.music_note,
              label: name,
              semanticLabel: _describe(
                context.l10n,
                audio.role.labelIn(context.l10n),
                name,
                start,
                audio.duration,
              ),
              selected: selected,
              compact: _compact,
              muted: audio.volume <= 0 || track.muted,
              locked: track.locked,
            ),
          ),
        ),
      );
      if (selected && !_compact) {
        handles.addAll(_handles(item, left, width, top, _audioH));
      }
    }

    // Transition buttons between clips.
    {
      for (final entry in layout.entries.skip(1)) {
        final x = half + (entry.start + entry.overlapIn / 2) * _pps;
        children.add(
          Positioned(
            left: x - 22,
            top: _mainTop + TimelineStrip.mainHeight / 2 - 22,
            width: 44,
            height: 44,
            child: _JunctionButton(
              key: Key('timeline_junction_${entry.index}'),
              transition: entry.clip.transition,
              index: entry.index,
              active: widget.activeJunction == entry.index,
              onPressed: widget.onJunction == null
                  ? null
                  : () => widget.onJunction!(entry.index),
            ),
          ),
        );
      }
    }

    if (!_compact) {
      Widget addRow(double top, double height, List<Widget> buttons) =>
          Positioned(
            left: half,
            top: top + height / 2 - 22,
            height: 44,
            child: Row(children: buttons),
          );
      children
        ..add(
          addRow(_overlayTop(_overlayLanes), _overlayH, [
            _AddLaneButton(
              key: const Key('timeline_add_text'),
              icon: CupertinoIcons.textformat,
              label: context.l10n.toolText,
              semanticLabel: context.l10n.addText,
              onPressed: widget.onAddText,
            ),
            const SizedBox(width: 8),
            _AddLaneButton(
              key: const Key('timeline_add_overlay'),
              icon: CupertinoIcons.square_on_square,
              label: context.l10n.toolOverlay,
              semanticLabel: context.l10n.addOverlayHint,
              onPressed: widget.onAddOverlay,
            ),
          ]),
        )
        ..add(
          addRow(_audioTop(_audioLanes), _audioH, [
            _AddLaneButton(
              key: const Key('timeline_add_audio'),
              icon: CupertinoIcons.music_note,
              label: context.l10n.toolAudio,
              semanticLabel: context.l10n.addMusicOrSound,
              onPressed: widget.onAddAudio,
            ),
          ]),
        );
    }

    if (widget.onAdd != null && project.clips.isNotEmpty) {
      children.add(
        Positioned(
          left: half + contentWidth + 6,
          top: _mainTop + TimelineStrip.mainHeight / 2 - 22,
          width: 44,
          height: 44,
          child: AppTooltip(
            message: context.l10n.addPhotosAndClips,
            child: Semantics(
              button: true,
              label: context.l10n.addPhotosAndClips,
              excludeSemantics: true,
              child: CupertinoButton(
                key: const Key('timeline_add'),
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: widget.onAdd,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: CupertinoColors.white,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    CupertinoIcons.add,
                    size: 20,
                    color: CupertinoColors.black,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Where a dragged item goes when it leaves the existing lanes.
    if (_moveId != null && _dropNewLane) {
      final isOverlay = _controller.overlayById(_moveId!) != null;
      children.add(
        Positioned(
          left: half - 2000,
          right: 0,
          top: isOverlay ? 2 : height - 5,
          height: isOverlay ? 16 : 3,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0x1fffffff),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0x99ffffff), width: .5),
              ),
            ),
          ),
        ),
      );
    }

    final content = SizedBox(
      key: _contentKey,
      width: contentWidth + half * 2,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [...children, ...handles],
      ),
    );

    final strip = GestureDetector(
      onScaleStart: (_) => _scaleStart = _pps,
      onScaleUpdate: (details) {
        if (details.pointerCount < 2) return;
        _zoom.value = (_scaleStart * details.horizontalScale).clamp(
          TimelineZoom.min,
          TimelineZoom.max,
        );
      },
      child: Semantics(
        container: true,
        label: context.l10n.timelineLabel,
        customSemanticsActions: {
          CustomSemanticsAction(label: context.l10n.zoomIn): _zoom.zoomIn,
          CustomSemanticsAction(label: context.l10n.zoomOut): _zoom.zoomOut,
        },
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    colors: const [
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xff000000),
                    ],
                    stops: [
                      0,
                      (TimelineStrip.leadingWidth - 6) / bounds.width,
                      (TimelineStrip.leadingWidth + 22) / bounds.width,
                    ],
                  ).createShader(bounds),
                  child: MouseDragScroll(
                    child: SingleChildScrollView(
                      key: const Key('timeline_strip_scroll'),
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      physics: const ClampingScrollPhysics(),
                      child: content,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: TimelineStrip.leadingWidth,
                child: _leadingColumn(),
              ),
              Positioned(
                left: half - 6,
                top: 16,
                bottom: 0,
                width: 12,
                child: const IgnorePointer(child: _Playhead()),
              ),
            ],
          ),
        ),
      ),
    );
    final viewport = widget.viewportHeight;
    if (viewport == null || viewport + 0.5 >= height || _compact) {
      _verticalPlaced = false;
      return strip;
    }
    // More tracks than room: scroll up and down, starting with the main
    // track in view.
    if (!_verticalPlaced) {
      _verticalPlaced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_vertical.hasClients) return;
        final target = _mainTop + TimelineStrip.mainHeight / 2 - viewport / 2;
        _vertical.jumpTo(
          target.clamp(0.0, _vertical.position.maxScrollExtent).toDouble(),
        );
      });
    }
    return SizedBox(
      height: viewport,
      child: SingleChildScrollView(
        key: const Key('timeline_strip_vertical'),
        controller: _vertical,
        physics: const ClampingScrollPhysics(),
        child: strip,
      ),
    );
  }

  Widget _movable(
    _Item item,
    bool selected,
    Widget child, {
    bool locked = false,
    bool dimmed = false,
  }) {
    Widget result = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: locked ? null : () => _controller.select(item.id),
      child: child,
    );
    if (dimmed || locked) {
      result = Opacity(opacity: dimmed ? .4 : .65, child: result);
    }
    if (selected && !_compact && !locked) {
      result = RawGestureDetector(
        gestures: {
          _ItemDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_ItemDragRecognizer>(
                () => _ItemDragRecognizer(debugOwner: this),
                (r) => r
                  // The item follows the finger from where it touched down.
                  ..dragStartBehavior = DragStartBehavior.down
                  ..onStart = ((d) => _moveStartGesture(item, d))
                  ..onUpdate = ((d) => _moveUpdate(item, d))
                  ..onEnd = ((_) => _moveEnd())
                  ..onCancel = _moveEnd,
              ),
        },
        child: result,
      );
    }
    return result;
  }

  List<Widget> _handles(
    _Item item,
    double left,
    double width,
    double top,
    double height,
  ) {
    final hitHeight = math.max(44.0, height);
    Widget handle(TrimEdge edge) {
      final atStart = edge == TrimEdge.start;
      final x = atStart ? left : left + width;
      return Positioned(
        key: Key('timeline_trim_${edge.name}'),
        left: x - 22,
        width: 44,
        top: top + height / 2 - hitHeight / 2,
        height: hitHeight,
        child: Semantics(
          label: atStart ? context.l10n.trimStart : context.l10n.trimEnd,
          hint: context.l10n.dragSideways,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              _ItemDragRecognizer:
                  GestureRecognizerFactoryWithHandlers<_ItemDragRecognizer>(
                    () => _ItemDragRecognizer(debugOwner: this),
                    (r) => r
                      ..dragStartBehavior = DragStartBehavior.down
                      ..onStart = ((d) => _trimStart(item, edge, d))
                      ..onUpdate = ((d) => _trimUpdate(item, edge, d))
                      ..onEnd = ((_) => _trimEnd())
                      ..onCancel = _trimEnd,
                  ),
            },
            child: Align(
              alignment: atStart
                  ? const Alignment(0.45, 0)
                  : const Alignment(-0.45, 0),
              child: _TrimHandle(height: height, start: atStart),
            ),
          ),
        ),
      );
    }

    return [handle(TrimEdge.start), handle(TrimEdge.end)];
  }

  Widget _leadingColumn() {
    final project = _controller.project;
    final hasVideo = project.clips.any((c) => c.isVideo);
    final muted = _controller.clipAudioMuted;
    Widget lane(double top, double height, TrackKind kind, int index) {
      final track = _controller.trackAt(kind, index);
      final name = trackLabel(
        context,
        kind,
        index,
        track,
        _controller.tracksOf(kind),
      );
      final l10n = context.l10n;
      final state = [
        if (track.muted) l10n.trackStateMuted,
        if (track.hidden) l10n.trackStateHidden,
        if (track.locked) l10n.trackStateLocked,
      ];
      return Positioned(
        left: 0,
        right: 0,
        top: top + height / 2 - math.max(height, 36) / 2,
        height: math.max(height, 36),
        child: AppTooltip(
          message: name,
          child: Semantics(
            button: true,
            enabled: true,
            onTap: () => _trackMenu(kind, index),
            label: [name, ...state].join(', '),
            hint: l10n.trackOptionsHint,
            excludeSemantics: true,
            child: CupertinoButton(
              key: Key('timeline_track_${kind.name}_$index'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(36, 36),
              onPressed: () => _trackMenu(kind, index),
              child: Icon(
                trackIcon(kind, track),
                size: 15,
                color: trackIconColor(track),
              ),
            ),
          ),
        ),
      );
    }

    // The "+" beside the empty lane on each side adds an empty track there.
    Widget addTrack(double top, double height, TrackKind kind) {
      final label = kind == TrackKind.video
          ? context.l10n.addVideoTrack
          : context.l10n.addAudioTrack;
      return Positioned(
        left: 0,
        right: 0,
        top: top + height / 2 - 18,
        height: 36,
        child: AppTooltip(
          message: label,
          child: Semantics(
            button: true,
            enabled: true,
            onTap: () => kind == TrackKind.video
                ? _chooseVideoTrack(context)
                : _controller.addTrack(kind),
            label: label,
            excludeSemantics: true,
            child: CupertinoButton(
              key: Key('timeline_add_${kind.name}_track'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(36, 36),
              onPressed: () => kind == TrackKind.video
                  ? _chooseVideoTrack(context)
                  : _controller.addTrack(kind),
              child: Container(
                width: 26,
                height: 22,
                decoration: BoxDecoration(
                  color: TimelineColors.fill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: TimelineColors.stroke),
                ),
                child: const Icon(
                  CupertinoIcons.add,
                  size: 14,
                  color: TimelineColors.secondaryText,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final overlays = _overlayLanes;
    final audios = _audioLanes;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (!_compact) ...[
          for (var lane0 = 0; lane0 < overlays; lane0++)
            lane(_overlayTop(lane0), _overlayH, TrackKind.video, lane0),
          for (var lane0 = 0; lane0 < audios; lane0++)
            lane(_audioTop(lane0), _audioH, TrackKind.audio, lane0),
          addTrack(_overlayTop(overlays), _overlayH, TrackKind.video),
          addTrack(_audioTop(audios), _audioH, TrackKind.audio),
        ],
        Positioned(
          left: -6,
          width: 44,
          top: _mainTop + TimelineStrip.mainHeight / 2 - 22,
          height: 44,
          child: hasVideo
              ? AppTooltip(
                  message: muted
                      ? context.l10n.unmuteClipAudio
                      : context.l10n.muteClipAudio,
                  child: Semantics(
                    button: true,
                    toggled: muted,
                    label: context.l10n.muteClipAudio,
                    excludeSemantics: true,
                    child: CupertinoButton(
                      key: const Key('timeline_mute_clips'),
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: _controller.toggleClipAudio,
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: muted
                              ? CupertinoColors.white
                              : TimelineColors.fill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          muted
                              ? CupertinoIcons.speaker_slash_fill
                              : CupertinoIcons.speaker_2_fill,
                          size: 14,
                          color: muted
                              ? CupertinoColors.black
                              : TimelineColors.text,
                        ),
                      ),
                    ),
                  ),
                )
              : Semantics(
                  label: context.l10n.mainTrack,
                  child: const Icon(
                    CupertinoIcons.film,
                    size: 15,
                    color: TimelineColors.secondaryText,
                  ),
                ),
        ),
      ],
    );
  }

  void _trackMenu(TrackKind kind, int lane) => showTrackOptions(
    context,
    _controller,
    kind,
    lane,
    onAddMedia: widget.onAddMediaToTrack,
    onAddTitle: widget.onAddTitleToTrack,
    onAddAudio: widget.onAddAudioToTrack,
  );

  /// The top "+": a video track whose clips fill the frame, or an overlay
  /// track for pictures in the picture.
  Future<void> _chooseVideoTrack(BuildContext context) =>
      chooseVideoTrackKind(context).then((fullFrame) {
        if (fullFrame != null) {
          _controller.addTrack(TrackKind.video, fullFrame: fullFrame);
        }
      });

  static String _overlayKindName(
    AppLocalizations l10n,
    TimelineOverlay overlay,
  ) => switch (overlay.kind) {
    OverlayKind.text => l10n.selectionTitle,
    OverlayKind.video => l10n.videoOverlay,
    OverlayKind.image => l10n.photoOverlay,
  };

  static String _overlayLabel(AppLocalizations l10n, TimelineOverlay overlay) {
    final title = overlay.title;
    if (title != null) {
      final text = title.text.split('\n').first.trim();
      return text.isEmpty ? l10n.selectionTitle : text;
    }
    final path = overlay.path;
    return path == null
        ? l10n.overlayFallback
        : p.basenameWithoutExtension(path);
  }

  static String _describe(
    AppLocalizations l10n,
    String kind,
    String name,
    double start,
    double duration,
  ) => l10n.timelineItemDescription(
    kind,
    name,
    formatTimecode(start),
    l10n.decimal(duration),
  );
}

class _TrimHandle extends StatelessWidget {
  const _TrimHandle({required this.height, required this.start});

  final double height;
  final bool start;

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(6);
    return Container(
      width: 10,
      height: height,
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: start
            ? const BorderRadius.horizontal(left: radius)
            : const BorderRadius.horizontal(right: radius),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 2,
        height: math.min(14, height * .4),
        decoration: BoxDecoration(
          color: const Color(0x99000000),
          borderRadius: BorderRadius.circular(1),
        ),
      ),
    );
  }
}

class _JunctionButton extends StatelessWidget {
  const _JunctionButton({
    super.key,
    required this.transition,
    required this.index,
    required this.active,
    required this.onPressed,
  });

  final ClipTransition transition;
  final int index;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final set = transition != ClipTransition.cut;
    final filled = set || active;
    return AppTooltip(
      message: set
          ? l10n.transitionNamed(TransitionPanel.labelOf(l10n, transition))
          : l10n.addTransition,
      child: Semantics(
        button: true,
        selected: active,
        label: l10n.transitionBeforeClip(index + 1),
        value: TransitionPanel.labelOf(l10n, transition),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Center(
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: filled ? CupertinoColors.white : const Color(0xe61c1c1e),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: filled
                      ? const Color(0x99000000)
                      : const Color(0x99ffffff),
                  width: active ? 2 : .7,
                ),
              ),
              child: Icon(
                set ? TransitionPanel.iconOf(transition) : CupertinoIcons.minus,
                size: 12,
                color: filled ? CupertinoColors.black : CupertinoColors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// White playhead line, as in Photos and iMovie, over a slightly wider dark
/// stroke like the crop overlay's lines, so it stays crisp on bright
/// thumbnails without a blurred shadow.
class _Playhead extends StatelessWidget {
  const _Playhead();

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(painter: _PlayheadPainter());
  }
}

class _PlayheadPainter extends CustomPainter {
  const _PlayheadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final top = Offset(size.width / 2, 1);
    final bottom = Offset(size.width / 2, size.height - 1);
    canvas.drawLine(
      top,
      bottom,
      Paint()
        ..color = CupertinoColors.black.withValues(alpha: .5)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      top,
      bottom,
      Paint()
        ..color = TimelineColors.playhead
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_PlayheadPainter oldDelegate) => false;
}

/// An overlay, title, or sound on its lane: a rounded capsule tinted by
/// kind, with a symbol and a name. Selection adds a white outline (the trim
/// handles are drawn separately), so it never depends on colour alone.
class _LaneItem extends StatelessWidget {
  const _LaneItem({
    super.key,
    required this.color,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.compact,
    this.muted = false,
    this.locked = false,
  });

  final Color color;
  final IconData icon;
  final String label;
  final String semanticLabel;
  final bool selected;
  final bool compact;
  final bool muted;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: .5),
        padding: compact
            ? null
            : EdgeInsets.symmetric(horizontal: selected ? 14 : 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .9),
          borderRadius: BorderRadius.circular(compact ? 3 : 8),
          border: selected
              ? Border.all(color: CupertinoColors.white, width: 2)
              : null,
        ),
        clipBehavior: Clip.hardEdge,
        child: compact
            ? null
            : Row(
                children: [
                  Icon(icon, size: 13, color: TimelineColors.text),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: TimelineColors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (muted)
                    const Icon(
                      CupertinoIcons.speaker_slash,
                      size: 12,
                      color: TimelineColors.text,
                    ),
                  if (locked)
                    const Icon(
                      CupertinoIcons.lock_fill,
                      size: 11,
                      color: TimelineColors.text,
                    ),
                ],
              ),
      ),
    );
  }
}

class _ClipTile extends StatelessWidget {
  const _ClipTile({
    super.key,
    required this.entry,
    required this.selected,
    required this.overlapWidth,
  });

  final TimelineEntry entry;
  final bool selected;
  final double overlapWidth;

  @override
  Widget build(BuildContext context) {
    final clip = entry.clip;
    final base = clip.isVideo
        ? TimelineColors.videoClip
        : TimelineColors.photoClip;
    final speed = clip.playbackSpeed;
    final l10n = context.l10n;
    return Semantics(
      button: true,
      selected: selected,
      label: [
        clip.isVideo
            ? l10n.selectionClip(entry.index + 1)
            : l10n.selectionPhoto(entry.index + 1),
        formatTimecode(clip.duration),
        if (speed != 1) l10n.clipSpeedSemantics(l10n.compactDecimal(speed)),
        if (clip.effects.isNotEmpty)
          l10n.clipEffectsSemantics(clip.effects.length),
      ].join(', '),
      hint: l10n.touchAndHoldToMove,
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 1),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? CupertinoColors.white : TimelineColors.stroke,
            width: selected ? 2 : .7,
          ),
        ),
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(9),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!clip.isVideo)
              Image.file(
                File(clip.path),
                fit: BoxFit.cover,
                cacheHeight: 120,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            // Keeps the labels readable on bright photos.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x66000000),
                    Color(0x00000000),
                    Color(0x99000000),
                  ],
                  stops: [0, .4, 1],
                ),
              ),
            ),
            if (overlapWidth > 1)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: overlapWidth,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xcc000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            Padding(
              // Selected clips keep their label clear of the trim handles.
              padding: EdgeInsets.fromLTRB(
                selected ? 14 : 6,
                4,
                selected ? 14 : 6,
                4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        clip.isVideo
                            ? CupertinoIcons.film
                            : CupertinoIcons.photo,
                        size: 12,
                        color: TimelineColors.text,
                      ),
                      if (speed != 1) ...[
                        const SizedBox(width: 3),
                        Text(
                          l10n.speedValue(l10n.compactDecimal(speed)),
                          style: const TextStyle(
                            color: TimelineColors.text,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (clip.motion != ClipMotion.none) ...[
                        const SizedBox(width: 3),
                        const Icon(
                          CupertinoIcons.zoom_in,
                          size: 12,
                          color: TimelineColors.text,
                        ),
                      ],
                      if (clip.compare.isEnabled) ...[
                        const SizedBox(width: 3),
                        const Icon(
                          CupertinoIcons.square_split_2x1,
                          size: 12,
                          color: TimelineColors.text,
                        ),
                      ],
                      if (clip.effects.isNotEmpty) ...[
                        const SizedBox(width: 3),
                        const Icon(
                          CupertinoIcons.sparkles,
                          size: 12,
                          color: TimelineColors.text,
                        ),
                      ],
                      if (clip.isVideo && clip.gain <= 0) ...[
                        const SizedBox(width: 3),
                        const Icon(
                          CupertinoIcons.speaker_slash,
                          size: 12,
                          color: TimelineColors.text,
                        ),
                      ],
                    ],
                  ),
                  const Spacer(),
                  Text(
                    p.basenameWithoutExtension(clip.path),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(
                      color: TimelineColors.text,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    formatTimecode(entry.duration),
                    key: Key('timeline_clip_duration_${clip.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(
                      color: TimelineColors.secondaryText,
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.pixelsPerSecond,
    required this.duration,
    required this.labelStyle,
  });

  final double pixelsPerSecond;
  final double duration;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final tick = Paint()
      ..color = TimelineColors.secondaryText
      ..strokeWidth = 1;
    final step = pixelsPerSecond >= 40
        ? 1
        : pixelsPerSecond >= 15
        ? 5
        : 10;
    for (var s = 0; s <= duration + 0.001; s++) {
      final x = s * pixelsPerSecond;
      final major = s % step == 0;
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x, size.height - (major ? 7 : 3)),
        tick,
      );
      if (major) {
        final text = TextPainter(
          text: TextSpan(
            text: formatTimecode(s.toDouble(), tenths: false),
            style: labelStyle,
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, Offset(x + 2, 0));
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.pixelsPerSecond != pixelsPerSecond ||
      old.duration != duration ||
      old.labelStyle != labelStyle;
}

/// A "+ Text" style button in one of the empty lanes.
class _AddLaneButton extends StatelessWidget {
  const _AddLaneButton({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    label: semanticLabel,
    excludeSemantics: true,
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: onPressed,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: TimelineColors.fill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: TimelineColors.stroke),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              CupertinoIcons.add,
              size: 14,
              color: TimelineColors.secondaryText,
            ),
            const SizedBox(width: 4),
            Icon(icon, size: 15, color: TimelineColors.secondaryText),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: TimelineColors.secondaryText,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
