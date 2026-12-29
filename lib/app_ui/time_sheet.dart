import 'package:material_ui/material_ui.dart';
import 'package:schedule/schedule.dart';

import '../l10n/app_localizations.dart';
import 'theme.dart';

/// Лист с барабан за час от 0:00 до 23:59. Връща избрания час или null, когато
/// човекът го затвори без „Готово“.
Future<LocalTime?> pickTime(BuildContext context, LocalTime initial) =>
    showModalBottomSheet<LocalTime>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TimeSheet(initial),
    );

class _TimeSheet extends StatefulWidget {
  const _TimeSheet(this.initial);

  final LocalTime initial;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late int _hour = widget.initial.hour;
  late int _minute = widget.initial.minute;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    // Редът расте с текста, но никога не е под 48.
    final rowHeight = MediaQuery.textScalerOf(context).scale(Sizes.touch);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Sizes.side, 0, Sizes.side, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Sizes.gap,
          children: [
            Semantics(
              header: true,
              child: Text(texts.timeLabel, style: context.text.heading),
            ),
            SizedBox(
              height: rowHeight * 3,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: rowHeight,
                    decoration: BoxDecoration(
                      color: context.colors.soft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      _Wheel(
                        label: texts.timeHours,
                        count: 24,
                        initial: _hour,
                        rowHeight: rowHeight,
                        onChanged: (hour) => _hour = hour,
                      ),
                      ExcludeSemantics(
                        child: Text(':', style: _chosen(context)),
                      ),
                      _Wheel(
                        label: texts.timeMinutes,
                        count: 60,
                        digits: 2,
                        initial: _minute,
                        rowHeight: rowHeight,
                        onChanged: (minute) => _minute = minute,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            FilledButton(
              key: const ValueKey('time_done_button'),
              onPressed: () =>
                  Navigator.pop(context, LocalTime(_hour, _minute)),
              child: Text(texts.timeDone),
            ),
          ],
        ),
      ),
    );
  }
}

TextStyle _chosen(BuildContext context) =>
    context.text.title.copyWith(fontSize: 29);

/// Едно колело. За екранния четец е една стойност с „увеличи“ и „намали“ по
/// едно.
class _Wheel extends StatefulWidget {
  const _Wheel({
    required this.label,
    required this.count,
    required this.initial,
    required this.rowHeight,
    required this.onChanged,
    this.digits = 1,
  });

  final String label;
  final int count;
  final int initial;
  final double rowHeight;
  final ValueChanged<int> onChanged;

  /// Най-малко цифри: минутите са „05“.
  final int digits;

  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  late final _controller = FixedExtentScrollController(
    initialItem: widget.initial,
  );
  late int _value = widget.initial;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _text(int value) =>
      '${value % widget.count}'.padLeft(widget.digits, '0');

  void _select(int item) {
    setState(() => _value = item % widget.count);
    widget.onChanged(_value);
  }

  void _step(int by) => _controller.jumpToItem(_controller.selectedItem + by);

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: widget.label,
    value: _text(_value),
    increasedValue: _text(_value + 1),
    decreasedValue: _text(_value - 1),
    onIncrease: () => _step(1),
    onDecrease: () => _step(-1),
    child: ExcludeSemantics(
      child: SizedBox(
        // Две цифри се побират и при два пъти по-едър текст.
        width: 96,
        child: ListWheelScrollView.useDelegate(
          controller: _controller,
          itemExtent: widget.rowHeight,
          diameterRatio: 100,
          physics: const FixedExtentScrollPhysics(),
          onSelectedItemChanged: _select,
          childDelegate: ListWheelChildLoopingListDelegate(
            children: [
              for (var value = 0; value < widget.count; value++)
                Center(
                  child: Text(
                    _text(value),
                    style: value == _value
                        ? _chosen(context)
                        : context.text.second.copyWith(
                            fontSize: 23,
                            fontWeight: FontWeight.w500,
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
