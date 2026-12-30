import 'checks.dart';
import 'value.dart';

/// Точно дробно число: ½, ⅓ и 0,3 се пазят без закръгляне.
///
/// Сравнява се както е въведено: ½ и 2/4 са различни записи.
final class Fraction extends Value {
  Fraction({required this.numerator, required this.denominator}) {
    checkNumber(numerator, 'numerator');
    checkNumber(denominator, 'denominator');
  }

  final int numerator;
  final int denominator;

  @override
  List<Object?> get props => [numerator, denominator];
}

/// Видът на мярката. По него се избира границата на дозата.
enum MeasureKind { piece, ml, drops, other, own }

/// Мярката от лекарството при записа. Текстът ѝ не се разчита.
final class DoseMeasure extends Value {
  const DoseMeasure({required this.kind, this.text});

  final MeasureKind kind;
  final String? text;

  @override
  List<Object?> get props => [kind, text];
}

/// Доза, въведена от човека.
sealed class Dose extends Value {
  const Dose();
}

/// Количество с мярка.
final class AmountDose extends Dose {
  const AmountDose({required this.amount, required this.measure});

  final Fraction amount;
  final DoseMeasure measure;

  @override
  List<Object?> get props => [amount, measure];
}

/// Дозата се решава при приема (случай 19).
final class DoseAtIntake extends Dose {
  const DoseAtIntake();

  @override
  List<Object?> get props => const [];
}

/// Дозата на едно място по часовник.
sealed class SlotDose extends Value {
  const SlotDose();
}

/// Една и съща доза всеки път. Празна значи, че не е въведена (BR8.4).
final class SameDose extends SlotDose {
  const SameDose({this.dose});

  final Dose? dose;

  @override
  List<Object?> get props => [dose];
}

/// Редуване: по една доза за всеки пореден ден от правилото (случай 12).
final class DoseByDay extends SlotDose {
  DoseByDay({required List<Dose> doses}) : doses = List.unmodifiable(doses);

  final List<Dose> doses;

  @override
  List<Object?> get props => [doses];
}
