import 'keys.dart';
import 'value.dart';

/// Разликата с UTC от даден момент нататък.
final class ZoneOffset extends Value {
  const ZoneOffset({required this.from, required this.seconds});

  final Moment from;
  final int seconds;

  @override
  List<Object?> get props => [from, seconds];
}

/// Разликите на една зона, подредени по момент; първата е за [coversFrom].
/// Извън двете граници не се смята (BR2.7).
final class ZoneChanges extends Value {
  ZoneChanges({
    required this.zone,
    required List<ZoneOffset> offsets,
    required this.coversFrom,
    required this.coversUntil,
  }) : offsets = List.unmodifiable(offsets);

  final ZoneId zone;
  final List<ZoneOffset> offsets;
  final Moment coversFrom;
  final Moment coversUntil;

  @override
  List<Object?> get props => [zone, offsets, coversFrom, coversUntil];
}

/// Приложението го свързва с таблицата за зоните от телефона.
abstract interface class ZoneSource {
  /// От вече взетата таблица; празно, когато зоната я няма.
  ZoneChanges? changesFor(ZoneId zone);
}
