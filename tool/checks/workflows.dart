import 'files.dart';

/// Единствените чужди стъпки: на самия GitHub (`cicd-pipeline.md`).
const _allowed = {
  'actions/checkout',
  'actions/cache',
  'actions/setup-java',
  'actions/upload-artifact',
  'actions/download-artifact',
};

final _uses = RegExp(r'^\s*(?:-\s+)?uses:\s*(\S+)(?:\s+#\s*(\S+))?');
final _commit = RegExp(r'^[0-9a-f]{40}$');

/// Текст от заявка в команда може да изпълни чужд код.
final _fromRequest = RegExp(
  r'\$\{\{[^}]*(github\.event\.(?!before\b)|github\.head_ref|github\.ref_name)',
);

/// Стъпките са закачени за точен запис, а правата са само за четене (NFR7.8).
List<String> checkWorkflows(Iterable<RepoFile> files) {
  final ours = files.where(
    (file) => RegExp(r'^\.github/.*\.ya?ml$').hasMatch(file.path),
  );
  final workflows = ours.where((f) => f.path.startsWith('.github/workflows/'));
  return [
    if (workflows.isEmpty) 'Няма нито един файл в .github/workflows/.',
    for (final file in ours) ..._steps(file),
    for (final file in workflows) ..._workflow(file),
  ];
}

Iterable<String> _steps(RepoFile file) sync* {
  for (final (index, line) in file.text.split('\n').indexed) {
    final where = '${file.path}:${index + 1}';
    if (_fromRequest.hasMatch(line)) yield '$where: текст от заявка в команда.';
    final match = _uses.firstMatch(line);
    if (match == null) continue;
    final target = match[1]!;
    if (target.startsWith('./')) continue;
    final at = target.lastIndexOf('@');
    final name = at < 0 ? target : target.substring(0, at);
    if (!_allowed.contains(name.split('/').take(2).join('/'))) {
      yield '$where: непозволена стъпка $name.';
    } else if (at < 0 || !_commit.hasMatch(target.substring(at + 1))) {
      yield '$where: $name не е закачена за точен запис.';
    } else if (match[2] == null) {
      yield '$where: до $name липсва версията като коментар.';
    }
  }
}

Iterable<String> _workflow(RepoFile file) sync* {
  final lines = file.text.split('\n');
  if (file.text.contains('pull_request_target')) {
    yield '${file.path}: pull_request_target дава права на чужда заявка.';
  }
  final rights = lines.indexOf('permissions:');
  if (rights < 0 || lines[rights + 1].trim() != 'contents: read') {
    yield '${file.path}: липсва „permissions: contents: read“ най-отгоре.';
  }
  for (final (index, line) in lines.indexed) {
    if (index != rights + 1 && RegExp(r':\s*write(-all)?\s*$').hasMatch(line)) {
      yield '${file.path}:${index + 1}: право за писане.';
    }
    if (RegExp(r'runs-on:.*-latest').hasMatch(line)) {
      yield '${file.path}:${index + 1}: машината е без номер на версията.';
    }
  }
  final jobs = RegExp(r'^    runs-on:', multiLine: true);
  final limits = RegExp(r'^    timeout-minutes: ', multiLine: true);
  if (jobs.allMatches(file.text).length !=
      limits.allMatches(file.text).length) {
    yield '${file.path}: работа без краен срок (timeout-minutes).';
  }
}
