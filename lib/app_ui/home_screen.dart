import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule/schedule.dart';

import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import '../l10n/app_localizations.dart';
import '../l10n/time_text.dart';
import '../reminders/reminders.dart';
import 'entries_sheet.dart';
import 'home_rows.dart';
import 'name_time_screen.dart';
import 'providers.dart';
import 'theme.dart';
import 'widgets.dart';

/// Екран 1: имената със следващото звънене и приемите с това, което е записано.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = AppLocalizations.of(context);
    final state = ref.watch(remindersStateProvider);
    final now = ref.watch(nowProvider);
    final offsetAt = ref.watch(portsProvider).clock.offsetSecondsAt;
    final today = LocalDate.at(now, offsetAt);
    final record = state.record;
    final problem = _problem(state, texts);
    return ScreenFrame(
      title: texts.today,
      subtitle: texts.weekdayAndDay(
        'w${DateTime.utc(today.year, today.month, today.day).weekday}',
        dayText(today, texts),
      ),
      bottom: [
        // Само пробни имена: собственото още не е въведено (BR1.3).
        if (record != null && record.ownName == null)
          BigButton(
            icon: Icons.add,
            label: texts.addMedicine,
            onPressed: () => _openNameTime(context, null),
          ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          Sizes.side,
          4,
          Sizes.side,
          Sizes.side,
        ),
        children: [
          if (problem != null) _spaced(_MessageBand(text: problem)),
          if (record != null)
            for (final row in _rows(context, ref, record, now, today))
              _spaced(row),
        ],
      ),
    );
  }

  /// Едно съобщение: нечетимият запис е преди отказаната карта.
  String? _problem(RemindersState state, AppLocalizations texts) {
    if (state.isUnreadable) return texts.recordsUnreadable;
    return switch (state.mapProblem) {
      WriteProblem.noSpace => texts.mapNotUpdatedNoSpace,
      WriteProblem.failed => texts.mapNotUpdated,
      null => null,
    };
  }

  List<Widget> _rows(
    BuildContext context,
    WidgetRef ref,
    FirstRing record,
    int now,
    LocalDate today,
  ) {
    final texts = AppLocalizations.of(context);
    final offsetAt = ref.watch(portsProvider).clock.offsetSecondsAt;
    final permissions = ref.watch(permissionsProvider);
    final mayBeLate =
        permissions != null && !permissions.has(PermissionKind.exactAlarm);
    final rows = HomeRows(record, now, offsetAt);
    LocalDate? group;
    return [
      for (final row in rows.names)
        _NameCard(row, today: today, offsetAt: offsetAt, mayBeLate: mayBeLate),
      for (final row in rows.waiting) _WaitingCard(row, offsetAt: offsetAt),
      for (final row in rows.recorded) ...[
        if (row.date != group)
          _GroupLabel(_groupText(group = row.date, today, texts)),
        _IntakeCard(row, offsetAt: offsetAt),
      ],
      if (rows.waiting.isEmpty && rows.recorded.isEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            texts.noEntries,
            textAlign: TextAlign.center,
            style: context.text.second,
          ),
        ),
    ];
  }

  String _groupText(LocalDate date, LocalDate today, AppLocalizations texts) {
    if (date == today) return texts.today;
    final day = dayText(date, texts);
    return date == today.addDays(-1) ? texts.yesterdayAndDay(day) : day;
  }

  Widget _spaced(Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: Sizes.gap),
    child: child,
  );
}

void _openNameTime(BuildContext context, MedicineName? current) {
  final navigator = Navigator.of(context);
  navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => NameTimeScreen(
        current: current,
        onLeave: navigator.pop,
        onSaved: navigator.pop,
      ),
    ),
  );
}

class _MessageBand extends ConsumerWidget {
  const _MessageBand({required this.text});

  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return Semantics(
      key: const ValueKey('message_band'),
      container: true,
      liveRegion: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.warnSoft,
          borderRadius: Sizes.cardRadius,
        ),
        child: Padding(
          padding: Sizes.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: Sizes.gap,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Icon(Icons.warning_amber_rounded, color: colors.warn),
                  Expanded(
                    child: Text(
                      text,
                      style: context.text.main.copyWith(
                        fontSize: 15,
                        color: colors.warn,
                      ),
                    ),
                  ),
                ],
              ),
              FilledButton(
                key: const ValueKey('retry_button'),
                onPressed: ref.watch(remindersProvider).open,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(Sizes.touch, Sizes.touch),
                  backgroundColor: colors.warn,
                  foregroundColor: colors.warnSoft,
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(AppLocalizations.of(context).retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, top: 6),
    child: Semantics(
      header: true,
      child: Text(text, style: context.text.label.copyWith(fontSize: 14)),
    ),
  );
}

class _NameCard extends StatelessWidget {
  _NameCard(
    this.row, {
    required this.today,
    required this.offsetAt,
    required this.mayBeLate,
  }) : super(key: ValueKey('name_row_${row.name.medicineId}'));

  final NameRow row;
  final LocalDate today;
  final UtcOffset offsetAt;
  final bool mayBeLate;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final colors = context.colors;
    final (:name, :nextAt) = row;
    return AppCard(
      // Пробните имена не се сменят от екрана.
      onTap: name.isTest ? null : () => _openNameTime(context, name),
      child: Row(
        spacing: 12,
        children: [
          Icon(Icons.medication_outlined, color: colors.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.name, style: context.text.main),
                if (nextAt != null)
                  Text(_next(nextAt, texts), style: context.text.second),
                if (mayBeLate)
                  Text(
                    texts.mayBeLate,
                    style: context.text.second.copyWith(color: colors.warn),
                  ),
              ],
            ),
          ),
          if (!name.isTest) Icon(Icons.chevron_right, color: colors.muted),
        ],
      ),
    );
  }

  String _next(int moment, AppLocalizations texts) {
    final time = timeText(LocalTime.at(moment, offsetAt));
    final date = LocalDate.at(moment, offsetAt);
    if (date == today) return texts.nextToday(time);
    if (date == today.addDays(1)) return texts.nextTomorrow(time);
    return texts.nextOnDay(dayText(date, texts), time);
  }
}

/// Прием, на който му е време: най-видимата карта. Докосването отваря
/// напомнянето.
class _WaitingCard extends ConsumerWidget {
  _WaitingCard(this.row, {required this.offsetAt})
    : super(key: ValueKey('intake_row_${row.intake.intakeKey}'));

  final IntakeRow row;
  final UtcOffset offsetAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = AppLocalizations.of(context);
    final colors = context.colors;
    final key = row.intake.intakeKey;
    final next = row.at;
    final edge = BorderSide(color: colors.onPrimary, width: 2);
    return AppCard(
      color: colors.primary,
      onTap: () => ref.read(reminderOpenerProvider).open(key),
      below: row.hasEntries
          ? OutlinedButton(
              key: ValueKey('intake_entries_$key'),
              onPressed: () => showEntries(context, key),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.onPrimary,
                side: edge,
              ),
              child: Text(texts.seeEntries),
            )
          : null,
      child: _IntakeLine(
        time: timeText(LocalTime.at(row.intake.plannedAt, offsetAt)),
        name: row.name,
        second: next == null
            ? texts.ringsNoMore(
                timeText(LocalTime.at(row.intake.limitAt, offsetAt)),
              )
            : texts.ringsAgain(timeText(LocalTime.at(next, offsetAt))),
        color: colors.onPrimary,
        nameSize: 21,
        chip: _StateChip(
          icon: Icons.notifications_none,
          text: texts.stateNow,
          color: colors.primary,
          background: colors.onPrimary,
        ),
      ),
    );
  }
}

class _IntakeCard extends StatelessWidget {
  _IntakeCard(this.row, {required this.offsetAt})
    : super(key: ValueKey('intake_row_${row.intake.intakeKey}'));

  final IntakeRow row;
  final UtcOffset offsetAt;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final colors = context.colors;
    final time = timeText(LocalTime.at(row.intake.plannedAt, offsetAt));
    final (chip, second) = switch (row.status) {
      IntakeStatus.taken => (
        _StateChip(
          icon: Icons.check,
          text: texts.stateTaken,
          color: colors.ok,
          background: colors.okSoft,
        ),
        texts.takenAt(timeText(LocalTime.at(row.at!, offsetAt))),
      ),
      IntakeStatus.upcoming || IntakeStatus.waiting => (
        _StateChip(
          icon: Icons.schedule,
          text: texts.stateUpcoming,
          color: colors.muted,
          background: colors.background,
        ),
        texts.ringsAt(time),
      ),
      IntakeStatus.noAnswer => (
        _StateChip(
          icon: Icons.question_mark,
          text: texts.stateNoAnswer,
          color: colors.warn,
          background: colors.warnSoft,
        ),
        null,
      ),
    };
    return AppCard(
      onTap: () => showEntries(context, row.intake.intakeKey),
      child: _IntakeLine(
        time: time,
        name: row.name,
        second: second,
        chip: chip,
      ),
    );
  }
}

/// Час, име и състояние. При едър текст името и пояснението минават отдолу.
class _IntakeLine extends StatelessWidget {
  const _IntakeLine({
    required this.time,
    required this.name,
    required this.second,
    required this.chip,
    this.color,
    this.nameSize,
  });

  final String time;
  final String name;
  final String? second;
  final Widget chip;
  final Color? color;
  final double? nameSize;

  @override
  Widget build(BuildContext context) {
    final hour = Text(time, style: context.text.hour.copyWith(color: color));
    final what = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: context.text.main.copyWith(color: color, fontSize: nameSize),
        ),
        if (second case final second?)
          Text(second, style: context.text.second.copyWith(color: color)),
      ],
    );
    final isLarge = MediaQuery.textScalerOf(context).scale(10) > 13;
    if (isLarge) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 9,
        children: [
          Wrap(
            spacing: 9,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [hour, chip],
          ),
          what,
        ],
      );
    }
    return Row(
      spacing: 9,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 52),
          child: hour,
        ),
        Expanded(child: what),
        chip,
      ],
    );
  }
}

/// Състояние с дума и знак, не само с цвят.
class _StateChip extends StatelessWidget {
  const _StateChip({
    required this.icon,
    required this.text,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(icon, size: 15, color: color),
          // С едър текст дългото състояние минава на нов ред.
          Flexible(
            child: Text(text, style: context.text.label.copyWith(color: color)),
          ),
        ],
      ),
    ),
  );
}
