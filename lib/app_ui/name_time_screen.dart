import 'package:flutter/semantics.dart' show FocusSemanticEvent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule/schedule.dart';

import '../first_ring/first_ring.dart';
import '../l10n/app_localizations.dart';
import '../l10n/time_text.dart';
import '../reminders/reminders.dart';
import 'providers.dart';
import 'theme.dart';
import 'time_sheet.dart';
import 'widgets.dart';

const _maxNameLength = 100;

/// Екран 10: име и час, за ново лекарство и при смяна.
class NameTimeScreen extends ConsumerStatefulWidget {
  const NameTimeScreen({
    required this.onLeave,
    this.current,
    this.onSaved,
    super.key,
  });

  /// Името, което се сменя; null за ново.
  final MedicineName? current;

  /// „Назад“, след потвърждение, когато е нужно.
  final VoidCallback onLeave;

  /// null, когато екранът се сменя сам, щом записът има име.
  final VoidCallback? onSaved;

  @override
  ConsumerState<NameTimeScreen> createState() => _NameTimeScreenState();
}

class _NameTimeScreenState extends ConsumerState<NameTimeScreen> {
  late final _name = TextEditingController(text: widget.current?.name);
  late LocalTime? _time = widget.current?.versions.last.time.localTime;
  final _nameFocus = FocusNode();
  final _namePlace = GlobalKey();
  final _timePlace = GlobalKey();

  bool _nameIsMissing = false;
  bool _timeIsMissing = false;
  bool _isSaving = false;

  /// Защо последният запис не е станал.
  ChangeResult? _problem;

  @override
  void initState() {
    super.initState();
    _name.addListener(_onName);
    _nameFocus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _onName() {
    if (_nameIsMissing && _name.text.trim().isNotEmpty) {
      setState(() => _nameIsMissing = false);
    }
  }

  void _onFocus() => setState(() {});

  Future<void> _pickTime() async {
    _nameFocus.unfocus();
    final clock = ref.read(portsProvider).clock;
    final picked = await pickTime(
      context,
      _time ?? LocalTime.at(clock.now(), clock.offsetSecondsAt),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _time = picked;
      _timeIsMissing = false;
    });
  }

  Future<void> _save() async {
    // Второ докосване може да дойде, преди бутонът да се е прерисувал.
    if (_isSaving) return;
    final name = _name.text.trim();
    final time = _time;
    setState(() {
      _nameIsMissing = name.isEmpty;
      _timeIsMissing = time == null;
      _problem = null;
    });
    if (name.isEmpty) return _goTo(_namePlace, _nameFocus);
    if (time == null) return _goTo(_timePlace);
    setState(() => _isSaving = true);
    final result = await ref
        .read(remindersProvider)
        .save(name: name, hour: time.hour, minute: time.minute);
    if (!mounted) return;
    if (result == ChangeResult.saved) return widget.onSaved?.call();
    setState(() {
      _isSaving = false;
      _problem = result;
    });
  }

  /// Показва сгрешеното поле и праща там и екранния четец.
  void _goTo(GlobalKey place, [FocusNode? focus]) {
    focus?.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = place.currentContext;
      if (field == null || !field.mounted) return;
      Scrollable.ensureVisible(field);
      field.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
    });
  }

  Future<void> _leave() async {
    if (_isSaving) return;
    final hasInput = _name.text.trim().isNotEmpty || _time != null;
    if (widget.current == null && hasInput) {
      final leaves = await showDialog<bool>(
        context: context,
        builder: (_) => const _LeaveDialog(),
      );
      if (leaves != true || !mounted) return;
    }
    widget.onLeave();
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final time = _time;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: ScreenFrame(
        title: widget.current == null
            ? texts.newMedicine
            : texts.changeMedicine,
        onBack: _leave,
        bottom: [
          if (_problem case final problem?)
            _SaveProblem(
              text: problem == ChangeResult.noSpace
                  ? texts.notSavedNoSpace
                  : texts.notSaved,
              onRetry: _save,
            ),
          FilledButton(
            key: const ValueKey('save_button'),
            onPressed: _isSaving ? null : _save,
            child: Text(texts.save),
          ),
        ],
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Sizes.side, 4, Sizes.side, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Sizes.gap,
            children: [
              FieldFrame(
                key: const ValueKey('name_field'),
                label: texts.nameLabel,
                error: _nameIsMissing ? texts.nameMissing : null,
                isFocused: _nameFocus.hasFocus,
                onTap: _nameFocus.requestFocus,
                child: KeyedSubtree(
                  key: _namePlace,
                  child: _NameInput(controller: _name, focus: _nameFocus),
                ),
              ),
              FieldFrame(
                key: const ValueKey('time_field'),
                label: texts.timeLabel,
                error: _timeIsMissing ? texts.timeMissing : null,
                isButton: true,
                onTap: _pickTime,
                child: KeyedSubtree(
                  key: _timePlace,
                  child: time == null
                      ? Text(
                          texts.timeEmpty,
                          semanticsLabel: texts.timeEmptySpoken,
                          style: context.text.main,
                        )
                      : Text(timeText(time), style: context.text.main),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(texts.ringsEveryDay, style: context.text.second),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Името не влиза в предложенията и в речника на клавиатурата: то е здравна
/// информация.
class _NameInput extends StatelessWidget {
  const _NameInput({required this.controller, required this.focus});

  final TextEditingController controller;
  final FocusNode focus;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focus,
    enableIMEPersonalizedLearning: false,
    enableSuggestions: false,
    autocorrect: false,
    // Само null изключва автоматичното попълване на Android.
    autofillHints: null,
    keyboardType: TextInputType.text,
    textInputAction: TextInputAction.done,
    textCapitalization: TextCapitalization.sentences,
    // Дълго име се пренася, а нов ред в него няма.
    maxLines: null,
    inputFormatters: [
      FilteringTextInputFormatter.deny(
        RegExp(r'[\r\n]+'),
        replacementString: ' ',
      ),
      LengthLimitingTextInputFormatter(_maxNameLength),
    ],
    style: context.text.main,
    decoration: const InputDecoration.collapsed(hintText: null),
  );
}

class _SaveProblem extends StatelessWidget {
  const _SaveProblem({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Sizes.gap,
    children: [
      Semantics(liveRegion: true, child: ProblemText(text)),
      OutlinedButton(
        key: const ValueKey('retry_button'),
        onPressed: onRetry,
        child: Text(AppLocalizations.of(context).retry),
      ),
    ],
  );
}

class _LeaveDialog extends StatelessWidget {
  const _LeaveDialog();

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(texts.leaveTitle),
      content: Text(texts.leaveText),
      scrollable: true,
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Sizes.gap,
          children: [
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(texts.leaveStay),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(texts.leaveGo),
            ),
          ],
        ),
      ],
    );
  }
}
