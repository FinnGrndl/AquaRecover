import 'package:flutter/cupertino.dart';

import '../../core/logbook/dive_log.dart';
import '../../l10n/l10n.dart';
import '../../l10n/model_labels.dart';
import '../timeline/timeline_theme.dart';
import 'logbook_controller.dart';
import 'logbook_widgets.dart';
import '../../shared/widgets/sheet_width.dart';
import '../../shared/widgets/app_dialog.dart';

/// Adds a dive by hand or edits one.
class DiveEditPage extends StatefulWidget {
  const DiveEditPage({
    super.key,
    required this.controller,
    required this.dive,
    this.site,
    this.onDeleted,
  });

  final LogbookController controller;
  final Dive dive;
  final DiveSite? site;

  /// Called after the dive was deleted and this page closed.
  final VoidCallback? onDeleted;

  @override
  State<DiveEditPage> createState() => _DiveEditPageState();
}

class _DiveEditPageState extends State<DiveEditPage> {
  late DateTime _start = widget.dive.start;
  late final _number = _text(widget.dive.number.toString());
  late final _site = _text(widget.site?.name);
  late final _lat = _text(widget.site?.latitude?.toString());
  late final _lon = _text(widget.site?.longitude?.toString());
  late final _depth = _text(widget.dive.maxDepth?.toString());
  late final _minutes = _text(_minutesOf(widget.dive.duration));
  late final _temp = _text(widget.dive.waterTemperature?.toString());
  late final _buddy = _text(widget.dive.buddy);
  late final _notes = _text(widget.dive.notes);
  late final _tank = _text(_plain(widget.dive.tankVolume));
  late final _oxygen = _text(_plain(widget.dive.oxygenPercent));
  late final _startBar = _text(_plain(widget.dive.startPressure));
  late final _endBar = _text(_plain(widget.dive.endPressure));
  late final _visibility = _text(_plain(widget.dive.visibility));
  late final _weight = _text(_plain(widget.dive.weight));
  late final _sightings = _text(widget.dive.sightings.join(', '));
  late int _rating = widget.dive.rating;

  /// 12 rather than 12.0.
  static String? _plain(double? value) =>
      value == null || value != value.roundToDouble()
      ? value?.toString()
      : value.toStringAsFixed(0);

  static TextEditingController _text(String? value) =>
      TextEditingController(text: value ?? '');

  /// Whole minutes, or with the seconds as a fraction when there are any.
  static String? _minutesOf(Duration? duration) {
    if (duration == null) return null;
    final minutes = duration.inSeconds / 60;
    return minutes == minutes.roundToDouble()
        ? duration.inMinutes.toString()
        : minutes.toStringAsFixed(2);
  }

  bool get _positionEdited =>
      _num(_lat) != widget.site?.latitude ||
      _num(_lon) != widget.site?.longitude;

  bool get _exists => widget.controller.dive(widget.dive.id) != null;

  @override
  void dispose() {
    for (final c in [
      _number,
      _site,
      _lat,
      _lon,
      _depth,
      _minutes,
      _temp,
      _buddy,
      _notes,
      _tank,
      _oxygen,
      _startBar,
      _endBar,
      _visibility,
      _weight,
      _sightings,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TimelineTheme(
      child: CupertinoPageScaffold(
        backgroundColor: TimelineColors.background,
        navigationBar: CupertinoNavigationBar(
          backgroundColor: TimelineColors.background,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          middle: Text(_exists ? l10n.editDive : l10n.newDive),
          trailing: CupertinoButton(
            key: const Key('dive_save'),
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: _save,
            child: Text(
              l10n.save,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _field(l10n.diveNumber, _number, numeric: true),
                      _dateRow(),
                      _field(l10n.site, _site),
                      _field(l10n.latitude, _lat, numeric: true, signed: true),
                      _field(l10n.longitude, _lon, numeric: true, signed: true),
                      _field(l10n.maxDepthMeters, _depth, numeric: true),
                      _field(l10n.durationMinutes, _minutes, numeric: true),
                      _field(
                        l10n.waterTemperatureCelsius,
                        _temp,
                        numeric: true,
                        signed: true,
                      ),
                      _field(l10n.buddy, _buddy),
                      _field(
                        l10n.sightings,
                        _sightings,
                        placeholder: l10n.sightingsHint,
                      ),
                      _field(l10n.notes, _notes, lines: 4),
                      _ratingRow(),
                      LogbookHeading(l10n.moreDetails),
                      _field(l10n.visibilityMeters, _visibility, numeric: true),
                      _field(l10n.weightKilograms, _weight, numeric: true),
                      _field(l10n.tankVolumeLiters, _tank, numeric: true),
                      _field(l10n.oxygenPercentLabel, _oxygen, numeric: true),
                      _field(l10n.startPressureBar, _startBar, numeric: true),
                      _field(l10n.endPressureBar, _endBar, numeric: true),
                      if (_exists) ...[
                        const SizedBox(height: 24),
                        CupertinoButton(
                          minimumSize: const Size(44, 44),
                          onPressed: _delete,
                          child: Text(
                            l10n.deleteDive,
                            style: const TextStyle(
                              color: TimelineColors.danger,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(color: TimelineColors.secondaryText, fontSize: 13),
    ),
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    bool numeric = false,
    bool signed = false,
    int lines = 1,
    String? placeholder,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(child: _label(label)),
      Semantics(
        label: label,
        textField: true,
        child: CupertinoTextField(
          controller: controller,
          placeholder: placeholder,
          minLines: lines,
          maxLines: lines,
          padding: const EdgeInsets.all(12),
          style: const TextStyle(color: TimelineColors.text, fontSize: 17),
          keyboardType: numeric
              ? TextInputType.numberWithOptions(decimal: true, signed: signed)
              : (lines > 1 ? TextInputType.multiline : TextInputType.text),
          decoration: BoxDecoration(
            color: TimelineColors.fill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: TimelineColors.stroke),
          ),
        ),
      ),
    ],
  );

  Widget _ratingRow() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(child: _label(context.l10n.rating)),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= Dive.maxRating; i++)
            Semantics(
              button: true,
              selected: i == _rating,
              label: context.l10n.ratingValue(i),
              excludeSemantics: true,
              child: CupertinoButton(
                key: Key('dive_rating_$i'),
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                // Tapping the current rating clears it.
                onPressed: () => setState(() => _rating = i == _rating ? 0 : i),
                child: Icon(
                  i <= _rating ? CupertinoIcons.star_fill : CupertinoIcons.star,
                  color: i <= _rating
                      ? TimelineColors.text
                      : TimelineColors.secondaryText,
                ),
              ),
            ),
        ],
      ),
    ],
  );

  Widget _dateRow() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(child: _label(context.l10n.dateAndTime)),
      CupertinoButton(
        padding: const EdgeInsets.all(12),
        minimumSize: const Size(44, 44),
        color: TimelineColors.fill,
        borderRadius: BorderRadius.circular(10),
        onPressed: _pickDate,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            formatDiveDate(context.l10n, _start),
            semanticsLabel: context.l10n.dateAndTimeValue(
              formatDiveDate(context.l10n, _start),
            ),
            style: const TextStyle(color: TimelineColors.text, fontSize: 17),
          ),
        ),
      ),
    ],
  );

  void _pickDate() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (popup) => SheetWidth(
        maxWidth: 520,
        child: Container(
          height: 300,
          color: const Color(0xff1c1c1e),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: CupertinoButton(
                    minimumSize: const Size(44, 44),
                    onPressed: () => Navigator.of(popup).pop(),
                    child: Text(context.l10n.done),
                  ),
                ),
                Expanded(
                  child: CupertinoTheme(
                    data: timelineTheme(context),
                    child: CupertinoDatePicker(
                      initialDateTime: _start,
                      use24hFormat: true,
                      onDateTimeChanged: (t) => setState(() => _start = t),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double? _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    final lat = _num(_lat);
    final lon = _num(_lon);
    if ((lat == null) != (lon == null) ||
        (lat != null && (lat.abs() > 90 || lon!.abs() > 180))) {
      await showAppDialog<void>(
        context: context,
        builder: (dialog) => CupertinoAlertDialog(
          title: Text(context.l10n.checkPosition),
          content: Text(context.l10n.checkPositionBody),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(context.l10n.ok),
            ),
          ],
        ),
      );
      return;
    }
    final minutes = _num(_minutes);
    final dive = Dive(
      id: widget.dive.id,
      number: _num(_number)?.round() ?? widget.dive.number,
      start: _start,
      maxDepth: _num(_depth),
      duration: _minutes.text == _minutesOf(widget.dive.duration)
          ? widget.dive.duration
          : minutes == null
          ? null
          : Duration(seconds: (minutes * 60).round()),
      waterTemperature: _num(_temp),
      buddy: _buddy.text.trim(),
      notes: _notes.text.trim(),
      samples: widget.dive.samples,
      media: widget.dive.media,
      tankVolume: _num(_tank),
      oxygenPercent: _num(_oxygen),
      startPressure: _num(_startBar),
      endPressure: _num(_endBar),
      visibility: _num(_visibility),
      weight: _num(_weight),
      rating: _rating,
      sightings: [
        for (final name in _sightings.text.split(RegExp('[,;\n]')))
          if (name.trim().isNotEmpty) name.trim(),
      ],
    );
    try {
      await widget.controller.saveDive(
        dive,
        siteName: _site.text,
        latitude: lat,
        longitude: lon,
        positionEdited: _positionEdited,
      );
    } on Object catch (error) {
      if (!mounted) return;
      await showAppDialog<void>(
        context: context,
        builder: (dialog) => CupertinoAlertDialog(
          title: Text(context.l10n.somethingWentWrong),
          content: Text(localizedErrorMessage(context.l10n, error)),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(context.l10n.ok),
            ),
          ],
        ),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(context.l10n.deleteDiveTitle),
        content: Text(context.l10n.deleteDiveBody),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.controller.deleteDive(widget.dive.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onDeleted?.call();
  }
}
