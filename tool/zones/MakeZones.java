import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.DayOfWeek;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.zone.ZoneOffsetTransition;
import java.time.zone.ZoneRules;
import java.time.zone.ZoneRulesProvider;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;

/**
 * Прави файла със зоните за приемните тестове на графика (П62 и останалите).
 *
 * Базата на зоните е тази в Java на Android Studio. Кодът на пакета не участва,
 * затова очакваните моменти са независими от него. Във файла има само имена на
 * зони, числа и версията на базата.
 *
 * Пуска се от корена на репото, с java от Android Studio:
 *   java tool/zones/MakeZones.java test/acceptance/schedule/support/zones.json
 */
public final class MakeZones {
    /** Дванадесетте зони на П62. */
    private static final List<String> CHECKED = List.of(
        "Europe/Sofia", "Europe/London", "America/New_York", "America/St_Johns",
        "Asia/Kolkata", "Asia/Kathmandu", "Asia/Tokyo", "Australia/Adelaide",
        "Australia/Lord_Howe", "Pacific/Chatham", "Pacific/Kiritimati",
        "Pacific/Pago_Pago");

    /** Същият час като в София под друго име: само за П47. */
    private static final String SAME_CLOCK = "Europe/Athens";

    private static final String SOFIA = "Europe/Sofia";
    private static final int YEAR = 2027;

    /** Където часът не се сменя, се гледат дните на смените в София. */
    private static final LocalDate PLAIN_GAP = LocalDate.of(YEAR, 3, 28);
    private static final LocalDate PLAIN_OVERLAP = LocalDate.of(YEAR, 10, 31);
    private static final LocalTime PLAIN_TIME = LocalTime.of(3, 30);

    private static final LocalDate FIRST_DAY = LocalDate.of(YEAR, 1, 1);
    private static final LocalTime TEN = LocalTime.of(10, 0);
    private static final int DAYS_AROUND = 2;

    private MakeZones() {}

    public static void main(String[] args) throws IOException {
        if (args.length != 1) {
            System.err.println("Подай пътя на файла, който да се направи.");
            System.exit(2);
        }
        Map<String, Object> root = new LinkedHashMap<>();
        root.put("database", ZoneRulesProvider.getVersions(SOFIA).lastKey());

        Map<String, Object> zones = new LinkedHashMap<>();
        List<String> names = new ArrayList<>(CHECKED);
        names.add(SAME_CLOCK);
        for (String name : names) {
            // В София се изпитват и датите около 2100 г. (П74) и стар запис.
            boolean isLong = name.equals(SOFIA);
            zones.put(name, table(name, isLong ? 2020 : 2026, isLong ? 2112 : 2042));
        }
        root.put("zones", zones);

        Map<String, Object> expected = new LinkedHashMap<>();
        for (String name : CHECKED) {
            expected.put(name, expected(ZoneId.of(name).getRules()));
        }
        root.put("expected", expected);

        StringBuilder text = new StringBuilder();
        write(text, root, 0);
        text.append('\n');
        Files.write(Path.of(args[0]), text.toString().getBytes(StandardCharsets.UTF_8));
    }

    /** Разликите с UTC в секунди; първата е за началото на таблицата. */
    private static Map<String, Object> table(String name, int fromYear, int untilYear) {
        ZoneRules rules = ZoneId.of(name).getRules();
        Instant from = LocalDate.of(fromYear, 1, 1).atStartOfDay().toInstant(ZoneOffset.UTC);
        Instant until = LocalDate.of(untilYear, 1, 1).atStartOfDay().toInstant(ZoneOffset.UTC);
        List<Object> offsets = new ArrayList<>();
        offsets.add(pair(from, rules.getOffset(from)));
        for (ZoneOffsetTransition next = rules.nextTransition(from);
                next != null && next.getInstant().isBefore(until);
                next = rules.nextTransition(next.getInstant())) {
            offsets.add(pair(next.getInstant(), next.getOffsetAfter()));
        }
        Map<String, Object> table = new LinkedHashMap<>();
        table.put("from", from.toEpochMilli());
        table.put("until", until.toEpochMilli());
        table.put("offsets", offsets);
        return table;
    }

    private static List<Object> pair(Instant at, ZoneOffset offset) {
        return List.of(at.toEpochMilli(), (long) offset.getTotalSeconds());
    }

    private static Map<String, Object> expected(ZoneRules rules) {
        ZoneOffsetTransition gap = null;
        ZoneOffsetTransition overlap = null;
        Instant end = LocalDate.of(YEAR + 1, 1, 1).atStartOfDay().toInstant(ZoneOffset.UTC);
        for (ZoneOffsetTransition next = rules.nextTransition(
                    FIRST_DAY.atStartOfDay().toInstant(ZoneOffset.UTC));
                next != null && next.getInstant().isBefore(end);
                next = rules.nextTransition(next.getInstant())) {
            if (next.isGap()) {
                gap = next;
            } else {
                overlap = next;
            }
        }
        if ((gap == null) != (overlap == null)) {
            throw new IllegalStateException("една смяна през годината");
        }
        Map<String, Object> result = new LinkedHashMap<>();
        // Средата на липсващото време: след началото му и преди края му.
        result.put("gap", around(rules,
            gap == null ? PLAIN_GAP.atTime(PLAIN_TIME) : middle(gap.getDateTimeBefore(), gap)));
        // Средата на времето, което идва два пъти.
        result.put("overlap", around(rules,
            overlap == null ? PLAIN_OVERLAP.atTime(PLAIN_TIME)
                : middle(overlap.getDateTimeAfter(), overlap)));
        return result;
    }

    private static LocalDateTime middle(LocalDateTime start, ZoneOffsetTransition change) {
        return start.plus(change.getDuration().abs().dividedBy(2));
    }

    /** Всички видове графици за петте дни около смяната. */
    private static Map<String, Object> around(ZoneRules rules, LocalDateTime tricky) {
        LocalDate day = tricky.toLocalDate();
        LocalTime time = tricky.toLocalTime();
        Instant from = moment(rules, day.minusDays(DAYS_AROUND).atStartOfDay());
        Instant until = moment(rules, day.plusDays(DAYS_AROUND + 1).atStartOfDay());

        Map<String, Object> result = new LinkedHashMap<>();
        result.put("day", day.toString());
        result.put("time", time.toString());
        result.put("from", from.toEpochMilli());
        result.put("until", until.toEpochMilli());

        Map<String, Object> plans = new LinkedHashMap<>();
        // Всеки ден: в 10:00 и в особения час.
        List<LocalDateTime> everyDay = new ArrayList<>();
        // „Преди лягане“ в особения час е към предишната вечер, но моментът е същият.
        List<LocalDateTime> bedtime = new ArrayList<>();
        // На 8 часа от 7:00 и на всеки час от 0:00: еднакви часове всеки ден.
        List<LocalDateTime> everyEight = new ArrayList<>();
        List<LocalDateTime> everyHour = new ArrayList<>();
        // На 24, 48 и 72 часа от 1.01.2027 в особения час.
        List<LocalDateTime> every24 = new ArrayList<>();
        List<LocalDateTime> every48 = new ArrayList<>();
        List<LocalDateTime> every72 = new ArrayList<>();
        // През ден от 1.01.2027 в 10:00.
        List<LocalDateTime> everyTwoDays = new ArrayList<>();
        for (LocalDate date = day.minusDays(DAYS_AROUND + 1);
                !date.isAfter(day.plusDays(DAYS_AROUND + 1));
                date = date.plusDays(1)) {
            long number = date.toEpochDay() - FIRST_DAY.toEpochDay();
            everyDay.add(date.atTime(time));
            everyDay.add(date.atTime(TEN));
            bedtime.add(date.atTime(time));
            for (int hour : new int[] {7, 15, 23}) {
                everyEight.add(date.atTime(hour, 0));
            }
            for (int hour = 0; hour < 24; hour++) {
                everyHour.add(date.atTime(hour, 0));
            }
            every24.add(date.atTime(time));
            if (number % 2 == 0) {
                every48.add(date.atTime(time));
                everyTwoDays.add(date.atTime(TEN));
            }
            if (number % 3 == 0) {
                every72.add(date.atTime(time));
            }
        }
        plans.put("everyDay", moments(rules, everyDay, from, until));
        // Само в деня от седмицата, в който часът се сменя.
        plans.put("weekday", moments(rules, List.of(tricky), from, until));
        plans.put("everyTwoDays", moments(rules, everyTwoDays, from, until));
        // На две седмици и веднъж месечно; денят на смяната е от броенето.
        plans.put("everyTwoWeeks", moments(rules, List.of(tricky), from, until));
        plans.put("everyMonth", moments(rules, List.of(tricky), from, until));
        plans.put("dates", moments(rules, List.of(tricky, day.plusDays(1).atTime(time)), from, until));
        plans.put("bedtime", moments(rules, bedtime, from, until));
        plans.put("every8Hours", moments(rules, everyEight, from, until));
        plans.put("everyHour", moments(rules, everyHour, from, until));
        plans.put("every24Hours", moments(rules, every24, from, until));
        plans.put("every48Hours", moments(rules, every48, from, until));
        plans.put("every72Hours", moments(rules, every72, from, until));
        plans.put("every5Hours", everyFiveHours(rules, from, until));

        // „Според последния прием“: взет в 22:00 в нощта преди смяната, на 8 часа.
        Instant taken = moment(rules, day.minusDays(1).atTime(22, 0));
        plans.put("sinceLastTaken", List.of(taken.toEpochMilli()));
        plans.put("sinceLastNext", List.of(taken.plus(Duration.ofHours(8)).toEpochMilli()));
        // Поредица: първото в особения час, второто 10 минути след него.
        Instant first = moment(rules, tricky);
        plans.put("sequenceFirst", List.of(first.toEpochMilli()));
        plans.put("sequenceSecond", List.of(first.plus(Duration.ofMinutes(10)).toEpochMilli()));
        result.put("moments", plans);
        return result;
    }

    /** На 5 часа се брои изминалото време от 1.01.2027 в 8:00 (BR3.3). */
    private static List<Object> everyFiveHours(ZoneRules rules, Instant from, Instant until) {
        List<Object> result = new ArrayList<>();
        for (Instant at = moment(rules, FIRST_DAY.atTime(8, 0));
                at.isBefore(until);
                at = at.plus(Duration.ofHours(5))) {
            if (!at.isBefore(from)) {
                result.add(at.toEpochMilli());
            }
        }
        return result;
    }

    /** Подредени, и два часа в една минута са един прием (BR2.2). */
    private static List<Object> moments(
            ZoneRules rules, List<LocalDateTime> times, Instant from, Instant until) {
        TreeSet<Long> result = new TreeSet<>();
        for (LocalDateTime time : times) {
            Instant at = moment(rules, time);
            if (!at.isBefore(from) && at.isBefore(until)) {
                result.add(at.toEpochMilli());
            }
        }
        return new ArrayList<>(result);
    }

    /**
     * Моментът на местен час по BR2.1 и BR2.2.
     *
     * Правилото е изписано, а не е взето от java.time: за липсващ час
     * ZonedDateTime.of мести напред с цялата липса (3:30 става 4:30), а нашето
     * правило е първата съществуваща минута (4:00).
     */
    private static Instant moment(ZoneRules rules, LocalDateTime time) {
        ZoneOffsetTransition change = rules.getTransition(time);
        if (change == null) {
            return time.toInstant(rules.getOffset(time));
        }
        if (change.isGap()) {
            // Първата минута след липсата е самият момент на смяната.
            return change.getInstant();
        }
        // Часът идва два пъти: първият път е със старата разлика.
        return time.toInstant(change.getOffsetBefore());
    }

    @SuppressWarnings("unchecked")
    private static void write(StringBuilder text, Object value, int depth) {
        if (value instanceof Map) {
            text.append("{\n");
            int left = ((Map<String, Object>) value).size();
            for (Map.Entry<String, Object> entry : ((Map<String, Object>) value).entrySet()) {
                indent(text, depth + 1).append('"').append(entry.getKey()).append("\": ");
                write(text, entry.getValue(), depth + 1);
                text.append(--left > 0 ? ",\n" : "\n");
            }
            indent(text, depth).append('}');
        } else if (value instanceof List) {
            List<Object> items = (List<Object>) value;
            boolean isNested = !items.isEmpty() && items.get(0) instanceof List;
            text.append('[');
            for (int i = 0; i < items.size(); i++) {
                if (i > 0) {
                    text.append(isNested ? "," : ", ");
                }
                if (isNested) {
                    indent(text.append('\n'), depth + 1);
                }
                write(text, items.get(i), depth + 1);
            }
            if (isNested) {
                indent(text.append('\n'), depth);
            }
            text.append(']');
        } else if (value instanceof String) {
            text.append('"').append(value).append('"');
        } else {
            text.append(value);
        }
    }

    private static StringBuilder indent(StringBuilder text, int depth) {
        return text.append("  ".repeat(depth));
    }
}
