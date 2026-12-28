import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule/schedule.dart';

import '../first_ring/first_ring.dart';
import '../l10n/app_localizations.dart';
import '../l10n/time_text.dart';
import '../reminders/reminders.dart';
import 'home_rows.dart';
import 'providers.dart';
import 'theme.dart';
import 'widgets.dart';

/// Лист с всичко записано за един прием.
Future<void> showEntries(BuildContext context, String intakeKey) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EntriesSheet(intakeKey),
    );

class _EntriesSheet extends ConsumerStatefulWidget {
  const _EntriesSheet(this.intakeKey);

  final String intakeKey;

  @override
  ConsumerState<_EntriesSheet> createState() => _EntriesSheetState();
}

class _EntriesSheetState extends ConsumerState<_EntriesSheet> {
  bool _isSaving = false;

  /// Защо „Не е взето“ не се е записало.
  ChangeResult? _problem;

  Future<void> _notTaken() async {
    // Второ докосване, преди бутонът да е прерисуван.
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _problem = null;
    });
    final result = await ref.read(remindersProvider).notTaken(widget.intakeKey);
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _problem = result == ChangeResult.saved ? null : result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final record = ref.watch(remindersStateProvider).record;
    final now = ref.watch(nowProvider);
    final offsetAt = ref.watch(portsProvider).clock.offsetSecondsAt;
    final row = record == null
        ? null
        : HomeRows(record, now, offsetAt).rowFor(widget.intakeKey);
    // Името е махнато, докато листът е отворен: само пробните се махат.
    if (record == null || row == null) return const SizedBox.shrink();
    final time = timeText(LocalTime.at(row.intake.plannedAt, offsetAt));
    return SafeArea(
      key: const ValueKey('entries_sheet'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Sizes.side, 0, Sizes.side, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Sizes.gap,
          children: [
            Semantics(
              header: true,
              child: Text(
                texts.intakeTitle(row.name, time),
                style: context.text.heading,
              ),
            ),
            for (final entry
                in record.entriesFor(widget.intakeKey).toList().reversed)
              AppCard(
                child: Text(
                  _entryText(entry, offsetAt, texts),
                  style: context.text.main,
                ),
              ),
            if (row.status == IntakeStatus.taken) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  now < row.intake.limitAt
                      ? texts.notTakenWaits
                      : texts.notTakenLate,
                  style: context.text.second,
                ),
              ),
              if (_problem case final problem?)
                Semantics(
                  liveRegion: true,
                  child: ProblemText(
                    problem == ChangeResult.noSpace
                        ? texts.notSavedNoSpace
                        : texts.notSaved,
                  ),
                ),
              OutlinedButton(
                key: const ValueKey('not_taken_button'),
                onPressed: _isSaving ? null : _notTaken,
                child: Text(texts.notTaken),
              ),
            ],
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.soft,
                foregroundColor: context.colors.primary,
              ),
              child: Text(texts.back),
            ),
          ],
        ),
      ),
    );
  }

  String _entryText(
    IntakeEntry entry,
    UtcOffset offsetAt,
    AppLocalizations texts,
  ) {
    String at(int moment) => timeText(LocalTime.at(moment, offsetAt));
    return switch (entry.state) {
      IntakeState.taken => texts.entryTaken(
        at(entry.takenAt ?? entry.recordedAt),
      ),
      IntakeState.waiting => texts.entryNotTaken(at(entry.recordedAt)),
      IntakeState.noAnswer => texts.entryNoAnswer(at(entry.recordedAt)),
    };
  }
}
