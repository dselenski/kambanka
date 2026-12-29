# Първо звънене: данни

Източник са `unit-of-work.md` (U1), `components.md` и договорите К1 до К5, К8 и К14 в `contract-summary.md`. Имената са същите като в договорите. Правилата `BR…` са в [rules.md](rules.md).

Моментът е цяло число милисекунди в UTC. Идентификаторите са случайни, глобални и без значение.

```yaml
entities:
  - entity: FirstRing
    description: Временният запис на U1. Един за приложението, пази се само след отключване. U3 го прехвърля в базата.
    attributes:
      - { name: formatVersion, type: integer, required: true, default: 1 }
      - { name: dataSetId, type: id, required: true, unique: true }
      - { name: personId, type: id, required: true, constraints: "един за всички имена; в U3 става първият човек" }
      - { name: lastMapVersion, type: integer, required: true, default: 0, min: 0 }
      - { name: lastPressNumber, type: integer, required: true, default: 0, min: 0 }
      - { name: checkedUntil, type: moment, required: true, constraints: "докъде са проверени изтеклите приеми (BR4.11); в началото е моментът на създаването" }
    constraints:
      - "Записва се целият наведнъж: имена, чакане, записи и номерът на последното натискане са в един запис."
      - "Двата номера само растат."
      - "Нечетим запис не се заменя с празен (BR5.8)."
    relationships:
      - { to: MedicineName, cardinality: "1 към 0..*", direction: съдържа }
      - { to: IntakeWait, cardinality: "1 към 0..*", direction: съдържа }
      - { to: IntakeEntry, cardinality: "1 към 0..*", direction: съдържа }

  - entity: MedicineName
    description: Име, за което звъни всеки ден.
    attributes:
      - { name: medicineId, type: id, required: true, unique: true }
      - { name: planId, type: id, required: true, unique: true }
      - { name: slotId, type: id, required: true, unique: true, constraints: "не се променя при смяна на часа" }
      - { name: name, type: text, required: true, min: 1, max: 100, constraints: "без празно в двата края и без нов ред" }
      - { name: isTest, type: boolean, required: true, default: false }
      - { name: createdAt, type: moment, required: true }
    constraints:
      - "Най-много едно име с isTest = false."
      - "Има поне една версия."
    relationships:
      - { to: TimeVersion, cardinality: "1 към 1..*", direction: съдържа }

  - entity: TimeVersion
    description: Часът на едно име от дадена дата нататък. Само се добавя.
    attributes:
      - { name: planVersionId, type: id, required: true, unique: true }
      - { name: localTime, type: "час и минута", required: true, min: "00:00", max: "23:59" }
      - { name: zone, type: "име на часова зона", required: true, constraints: "зоната на телефона при записа; в U1 не участва в смятането" }
      - { name: fromDate, type: date, required: true }
      - { name: createdAt, type: moment, required: true }
    constraints:
      - "За дата важи последната добавена версия с fromDate до тази дата (BR2.4)."

  - entity: PlannedIntake
    description: Един прием за една дата. Не се пази; смята се от версиите.
    attributes:
      - { name: intakeKey, type: key, required: true, unique: true, constraints: "planId, дата и slotId" }
      - { name: planVersionId, type: id, required: true, references: TimeVersion }
      - { name: plannedAt, type: moment, required: true }
      - { name: limitAt, type: moment, required: true, constraints: "по-ранното от plannedAt плюс 60 минути и следващия прием на същото име" }
    constraints:
      - "Една дата и едно име дават най-много един прием."

  - entity: IntakeWait
    description: Прием, чийто час е дошъл и няма отговор.
    attributes:
      - { name: intakeKey, type: key, required: true, unique: true, references: PlannedIntake }
      - { name: planVersionId, type: id, required: true, references: TimeVersion }
      - { name: plannedAt, type: moment, required: true }
      - { name: windowStart, type: moment, required: true, constraints: "в U1 е равно на plannedAt" }
      - { name: attemptsFrom, type: moment, required: true, constraints: "откога се броят опитите; след „Спри звука“ и „Не е взето“ е 5 минути след натискането" }
    constraints:
      - "Маха се при отговор, след границата, при нов бъдещ час и когато часовникът е върнат преди windowStart."

  - entity: IntakeEntry
    description: Ред в историята на един прием. Само се добавя; действа последният.
    attributes:
      - { name: intakeKey, type: key, required: true, references: PlannedIntake }
      - { name: planVersionId, type: id, required: true, references: TimeVersion }
      - { name: state, type: enum, required: true, allowed: [taken, noAnswer, waiting] }
      - { name: plannedAt, type: moment, required: true }
      - { name: takenAt, type: moment, required: false, constraints: "има го само при taken" }
      - { name: zone, type: "име на часова зона", required: true }
      - { name: recordedAt, type: moment, required: true, constraints: "моментът на натискането, а не на обработката" }
      - { name: pressNumber, type: integer, required: true, min: 1, references: RingPress }
    constraints:
      - "Ред не се променя и не се трие. Изключение е махането на пробните имена (BR9.3)."
      - "waiting се появява само след taken и значи „Не е взето“."

  - entity: RingMap
    description: Какво звъни през следващите 30 дни. Прави я Dart, пази я Ringer, чете се и преди първото отключване. Полетата са в К1.
    attributes:
      - { name: dataSetId, type: id, required: true, references: FirstRing }
      - { name: mapVersion, type: integer, required: true, min: 1 }
      - { name: lastPressNumber, type: integer, required: true, min: 0 }
      - { name: coversUntil, type: moment, required: true, constraints: "30 дни след създаването" }
      - { name: hideNames, type: boolean, required: true, default: false, constraints: "в U1 винаги false" }
      - { name: rings, type: "списък от прием с моментите му", required: true }
      - { name: followRules, type: list, required: true, default: "празен" }
    constraints:
      - "Няма име, доза или бележка."
      - "Стойностите за времето са: опит 120 секунди, повторение 10 минути, тишина 5 минути, време за звънене 60 минути."
    relationships:
      - { to: RingTexts, cardinality: "1 към 1", direction: "същият mapVersion" }

  - entity: RingTexts
    description: Имената за напомнянето. Четат се само след първото отключване.
    attributes:
      - { name: mapVersion, type: integer, required: true, references: RingMap }
      - { name: medicines, type: "списък от medicineId и име", required: true }
      - { name: doses, type: list, required: true, default: "празен", constraints: "U1 не пита доза" }
      - { name: people, type: list, required: true, default: "празен" }
      - { name: notes, type: list, required: true, default: "празен" }

  - entity: RingPress
    description: Натискане или настъпила граница. Записва го само Ringer. Полетата са в К2.
    attributes:
      - { name: pressNumber, type: integer, required: true, unique: true, min: 1 }
      - { name: dataSetId, type: id, required: true }
      - { name: source, type: enum, required: true, allowed: [reminder, app, system] }
      - { name: action, type: enum, required: true, allowed: [taken, silence, noAnswer, undo] }
      - { name: intakes, type: "списък от прием, версия и планиран момент", required: true, min: 1 }
      - { name: mapVersion, type: integer, required: true, references: RingMap }
      - { name: pressedAt, type: moment, required: true }
      - { name: takenAt, type: moment, required: false, constraints: "само при taken" }
      - { name: undoesPressNumber, type: integer, required: false, constraints: "само при undo" }
      - { name: restoredRings, type: "списък от прием с моментите му", required: false, constraints: "само при undo; попълва го Dart" }
      - { name: bootCount, type: integer, required: true }
      - { name: elapsedMs, type: integer, required: true }
    constraints:
      - "Редът се потвърждава на диска, преди звукът да спре."
      - "Недописан последен ред се прескача."
      - "Маха се едва когато приета карта го е погълнала."

  - entity: RingTrace
    description: Следа от едно звънене. Без име и лекарство.
    attributes:
      - { name: ringTraceId, type: integer, required: true, unique: true }
      - { name: intakeKey, type: key, required: false }
      - { name: attempt, type: integer, required: true, min: 1 }
      - { name: plannedAt, type: moment, required: true }
      - { name: actualAt, type: moment, required: false, constraints: "празно, когато не е звъннало" }
      - { name: code, type: "код от списък", required: true }
    constraints:
      - "Пазят се най-много 1000; първо се махат най-старите."

  - entity: DiagnosticEvent
    description: Ред в дневника за грешки. Полетата и видовете са в К5.
    attributes:
      - { name: occurredAt, type: moment, required: true }
      - { name: kind, type: enum, required: true, allowed: [ringLate, ringMissing, mapRejected, pressFailed, wakeTimeout, wakeFailed, unhandledError] }
      - { name: plannedAt, type: moment, required: false }
      - { name: actualAt, type: moment, required: false }
      - { name: technicalCode, type: "код от списък", required: false }
      - { name: appVersion, type: text, required: true }
    constraints:
      - "Няма свободен текст, ключ на прием и име на зона."
      - "Пазят се 14 дни или 1 MB, което дойде първо."

  - entity: PhonePermission
    description: Състоянието на едно разрешение. Не се пази; чете се от телефона.
    attributes:
      - { name: kind, type: enum, required: true, unique: true, allowed: [notifications, exactAlarm, fullScreen] }
      - { name: state, type: enum, required: true, allowed: [ok, blocked, unknown] }
```

## Накратко

| Къде стои | Какво | Кога се чете |
|---|---|---|
| в приложението | `FirstRing` с имената, версиите на часа, чакането и записите | след отключване |
| в приложението | `DiagnosticEvent` | след отключване |
| в Ringer | `RingMap`, `RingPress`, `RingTrace` | винаги, и преди първото отключване |
| в Ringer | `RingTexts` | след първото отключване |
| никъде | `PlannedIntake`, `PhonePermission` | смятат се или се питат всеки път |

`FirstRing` пази какво е станало, а `RingMap` какво предстои. Единствената връзка обратно е `RingPress`.
