import 'package:flutter_test/flutter_test.dart';
import 'package:loki/core/error/result.dart';
import 'package:loki/core/utils/local_date_utils.dart';
import 'package:loki/features/habits/domain/entities/habit.dart';
import 'package:loki/features/habits/domain/entities/habit_log.dart';
import 'package:loki/features/habits/domain/entities/habit_schedule_version.dart';
import 'package:loki/features/habits/domain/repositories/habit_log_repository.dart';
import 'package:loki/features/habits/domain/repositories/habit_repository.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness_progress.dart';
import 'package:loki/features/weaknesses/domain/usecases/weakness_usecases.dart';
import 'package:mocktail/mocktail.dart';

class _MockHabitRepository extends Mock implements HabitRepository {}

class _MockHabitLogRepository extends Mock implements HabitLogRepository {}

Weakness _weakness(String id, {String title = 'Test Weakness'}) {
  final ts = DateTime(2026, 1, 1);
  return Weakness(
    id: id,
    title: title,
    actionOrientation: 'Daily practice',
    status: WeaknessStatus.active,
    createdAt: ts,
    updatedAt: ts,
  );
}

Habit _habit(
  String id, {
  List<String> weaknessIds = const [],
  HabitStatus status = HabitStatus.active,
}) {
  final ts = DateTime(2026, 1, 1);
  return Habit(
    id: id,
    weaknessIds: weaknessIds,
    title: 'Habit $id',
    status: status,
    createdAt: ts,
    updatedAt: ts,
  );
}

List<HabitScheduleVersion> _dailySchedule(
  String habitId, {
  String effectiveFrom = '2026-01-01',
  int weekdaysMask = LocalDateUtils.allWeekdaysMask,
}) {
  return [
    HabitScheduleVersion(
      id: 'sch_$habitId',
      habitId: habitId,
      effectiveFrom: effectiveFrom,
      weekdaysMask: weekdaysMask,
      createdAt: DateTime(2026, 1, 1),
    ),
  ];
}

List<HabitLog> _generateDailyLogs({
  required String habitId,
  required DateTime endDate,
  required int completedCount,
  int skippedCount = 0,
  double? metricPerCompleted,
}) {
  final logs = <HabitLog>[];
  for (var i = 0; i < completedCount; i++) {
    final date = endDate.subtract(Duration(days: i));
    final dateStr = LocalDateUtils.format(date);
    logs.add(
      HabitLog(
        id: '${habitId}_$dateStr',
        habitId: habitId,
        logDate: dateStr,
        status: HabitLogStatus.completed,
        metricValue: metricPerCompleted,
        loggedAt: date,
      ),
    );
  }
  for (var i = 0; i < skippedCount; i++) {
    final date = endDate.subtract(Duration(days: completedCount + i));
    final dateStr = LocalDateUtils.format(date);
    logs.add(
      HabitLog(
        id: '${habitId}_$dateStr',
        habitId: habitId,
        logDate: dateStr,
        status: HabitLogStatus.skipped,
        loggedAt: date,
      ),
    );
  }
  return logs;
}

void main() {
  late _MockHabitRepository habitRepo;
  late _MockHabitLogRepository logRepo;
  late GetWeaknessProgressUseCase useCase;

  setUp(() {
    habitRepo = _MockHabitRepository();
    logRepo = _MockHabitLogRepository();
    useCase = GetWeaknessProgressUseCase(
      habitRepository: habitRepo,
      habitLogRepository: logRepo,
    );
  });

  test(
    'returns unlinked when linkedHabitsCount == 0 including when only archived habits reference weakness',
    () {
      final now = DateTime(2026, 12, 14);
      final wUnlinked = _weakness('w_none');
      final wArchivedOnly = _weakness('w_archived');
      final archivedHabit = _habit(
        'h_arch',
        weaknessIds: const ['w_archived'],
        status: HabitStatus.archived,
      );

      final result = useCase.compute(
        weaknesses: [wUnlinked, wArchivedOnly],
        habits: [archivedHabit],
        schedulesByHabit: {'h_arch': _dailySchedule('h_arch')},
        logs: _generateDailyLogs(
          habitId: 'h_arch',
          endDate: now,
          completedCount: 25,
        ),
        now: now,
      );

      expect(result['w_none']!.stage, WeaknessStage.unlinked);
      expect(result['w_none']!.linkedHabitsCount, 0);
      expect(result['w_none']!.completedCheckIns30d, 0);
      expect(result['w_none']!.rate30d, 0.0);
      expect(result['w_none']!.rate7d, 0.0);

      expect(result['w_archived']!.stage, WeaknessStage.unlinked);
      expect(result['w_archived']!.linkedHabitsCount, 0);
      expect(result['w_archived']!.completedCheckIns30d, 0);
      expect(result['w_archived']!.rate30d, 0.0);
    },
  );

  test('returns starting when completedCheckIns30d < 7 or rate30d < 0.30', () {
    final now = DateTime(2026, 12, 30);

    // Case A: high rate (100% over 6 scheduled days) but completedCheckIns30d == 6 (< 7)
    final wFewCheckIns = _weakness('w_few');
    final hFew = _habit('h_few', weaknessIds: const ['w_few']);
    final effectiveStart6d = LocalDateUtils.format(
      now.subtract(const Duration(days: 5)),
    );

    // Case B: >= 7 check-ins (8 check-ins) across 30 days -> 8/30 = 0.2667 (< 0.30)
    final wLowRate = _weakness('w_low_rate');
    final hLowRate = _habit('h_low_rate', weaknessIds: const ['w_low_rate']);

    final result = useCase.compute(
      weaknesses: [wFewCheckIns, wLowRate],
      habits: [hFew, hLowRate],
      schedulesByHabit: {
        'h_few': _dailySchedule('h_few', effectiveFrom: effectiveStart6d),
        'h_low_rate': _dailySchedule('h_low_rate'),
      },
      logs: [
        ..._generateDailyLogs(
          habitId: 'h_few',
          endDate: now,
          completedCount: 6,
        ),
        ..._generateDailyLogs(
          habitId: 'h_low_rate',
          endDate: now,
          completedCount: 8,
        ),
      ],
      now: now,
    );

    expect(result['w_few']!.linkedHabitsCount, 1);
    expect(result['w_few']!.completedCheckIns30d, 6);
    expect(result['w_few']!.rate30d, closeTo(1.0, 0.0001));
    expect(result['w_few']!.stage, WeaknessStage.starting);

    expect(result['w_low_rate']!.linkedHabitsCount, 1);
    expect(result['w_low_rate']!.completedCheckIns30d, 8);
    expect(result['w_low_rate']!.rate30d, closeTo(8 / 30, 0.0001));
    expect(result['w_low_rate']!.stage, WeaknessStage.starting);
  });

  test('transitions across improving, steady, and mastered at exact thresholds', () {
    final now = DateTime(2026, 12, 30);

    // improving: 7 check-ins, 10 scheduled days -> 7/10 = 0.70 (or 9/30 = 0.30)
    final wImprovingExact = _weakness('w_imp_exact');
    final hImpExact = _habit('h_imp_exact', weaknessIds: const ['w_imp_exact']);
    final impStart = LocalDateUtils.format(
      now.subtract(const Duration(days: 9)),
    );

    // improving boundary via 9/30 = 0.30
    final wImprovingMinRate = _weakness('w_imp_rate');
    final hImpMinRate = _habit('h_imp_rate', weaknessIds: const ['w_imp_rate']);

    // steady: 14 check-ins, 20 scheduled days -> 14/20 = 0.70; or 13/20 = 0.65 with 14?
    // Use 20 scheduled days (effectiveFrom 19 days ago) with 14 completed => 14/20 = 0.70
    // And exact 0.65 rate: 14 check-ins over 21 days? 14/21=0.666. With skipped: 20 effective + 14?
    // Better: 20 scheduled days via effectiveFrom + 14 completed = 0.70, and 14 completed + 7 skipped out of 29 days => 14/22 = 0.636 (<0.65 => improving).
    // Exact 0.65 with >=14 check-ins: 14 completed + 10 skipped out of 30? Wait: 26/40 = 0.65, or 14 check-ins with 2 habits: 14/21.. Wait: 13/20 = 0.65 (only 13 check-ins -> improving!), 20/30 = 0.666.
    // With 2 habits over 10 days (20 scheduled): 13 completed => 13/20 = 0.65, checkIns = 13 (< 14 => improving!).
    // With 20 check-ins over 30 days: 20/30 = 0.6667 (>=14 and >=0.65 => steady).
    // With 21 check-ins over 25 scheduled days: 21/25 = 0.84 (< 0.85 => steady).
    // With 26 check-ins over 30 days: 26/30 = 0.8667 (>= 21 and >= 0.85 => mastered).
    // Exact 0.85 with 21+ check-ins: 17/20 = 0.85 (17 < 21 => steady), and 21 check-ins out of 24? 21/24=0.875. Exact 0.85 with >=21: 20 days * 2 habits = 40 scheduled, 34 completed => 34/40 = 0.85, checkIns = 34 => mastered!
    final wBelowSteadyCount = _weakness('w_below_steady_cnt');
    final hBelowSteadyA = _habit(
      'h_bs_a',
      weaknessIds: const ['w_below_steady_cnt'],
    );
    final hBelowSteadyB = _habit(
      'h_bs_b',
      weaknessIds: const ['w_below_steady_cnt'],
    );

    final wSteady = _weakness('w_steady');
    final hSteady = _habit('h_steady', weaknessIds: const ['w_steady']);

    final wMasteredExact = _weakness('w_mastered_exact');
    final hMastA = _habit('h_mast_a', weaknessIds: const ['w_mastered_exact']);
    final hMastB = _habit('h_mast_b', weaknessIds: const ['w_mastered_exact']);
    final mastStart = LocalDateUtils.format(
      now.subtract(const Duration(days: 19)),
    );

    final result = useCase.compute(
      weaknesses: [
        wImprovingExact,
        wImprovingMinRate,
        wBelowSteadyCount,
        wSteady,
        wMasteredExact,
      ],
      habits: [
        hImpExact,
        hImpMinRate,
        hBelowSteadyA,
        hBelowSteadyB,
        hSteady,
        hMastA,
        hMastB,
      ],
      schedulesByHabit: {
        'h_imp_exact': _dailySchedule('h_imp_exact', effectiveFrom: impStart),
        'h_imp_rate': _dailySchedule('h_imp_rate'),
        'h_bs_a': _dailySchedule('h_bs_a', effectiveFrom: impStart),
        'h_bs_b': _dailySchedule('h_bs_b', effectiveFrom: impStart),
        'h_steady': _dailySchedule('h_steady'),
        'h_mast_a': _dailySchedule('h_mast_a', effectiveFrom: mastStart),
        'h_mast_b': _dailySchedule('h_mast_b', effectiveFrom: mastStart),
      },
      logs: [
        ..._generateDailyLogs(
          habitId: 'h_imp_exact',
          endDate: now,
          completedCount: 7,
        ),
        ..._generateDailyLogs(
          habitId: 'h_imp_rate',
          endDate: now,
          completedCount: 9,
        ),
        ..._generateDailyLogs(
          habitId: 'h_bs_a',
          endDate: now,
          completedCount: 7,
        ),
        ..._generateDailyLogs(
          habitId: 'h_bs_b',
          endDate: now,
          completedCount: 6,
        ),
        ..._generateDailyLogs(
          habitId: 'h_steady',
          endDate: now,
          completedCount: 25,
        ),
        ..._generateDailyLogs(
          habitId: 'h_mast_a',
          endDate: now,
          completedCount: 17,
        ),
        ..._generateDailyLogs(
          habitId: 'h_mast_b',
          endDate: now,
          completedCount: 17,
        ),
      ],
      now: now,
    );

    expect(result['w_imp_exact']!.completedCheckIns30d, 7);
    expect(result['w_imp_exact']!.stage, WeaknessStage.improving);

    expect(result['w_imp_rate']!.completedCheckIns30d, 9);
    expect(result['w_imp_rate']!.rate30d, closeTo(0.30, 0.0001));
    expect(result['w_imp_rate']!.stage, WeaknessStage.improving);

    // 13/20 = 0.65 rate, but 13 < 14 check-ins -> still improving
    expect(result['w_below_steady_cnt']!.completedCheckIns30d, 13);
    expect(result['w_below_steady_cnt']!.rate30d, closeTo(0.65, 0.0001));
    expect(result['w_below_steady_cnt']!.stage, WeaknessStage.improving);

    // 25/30 = 0.8333 (< 0.85) -> steady
    expect(result['w_steady']!.completedCheckIns30d, 25);
    expect(result['w_steady']!.rate30d, closeTo(25 / 30, 0.0001));
    expect(result['w_steady']!.stage, WeaknessStage.steady);

    // 34/40 = 0.85 exact, 34 >= 21 -> mastered
    expect(result['w_mastered_exact']!.completedCheckIns30d, 34);
    expect(result['w_mastered_exact']!.rate30d, closeTo(0.85, 0.0001));
    expect(result['w_mastered_exact']!.stage, WeaknessStage.mastered);
  });

  test(
    'excludes skipped days from denominator and avoids division by zero when effectiveScheduled == 0',
    () {
      final now = DateTime(2026, 12, 30);

      // All 30 scheduled days skipped -> effectiveScheduled == 0 -> rate == 0.0
      final wAllSkipped = _weakness('w_all_skip');
      final hAllSkipped = _habit(
        'h_all_skip',
        weaknessIds: const ['w_all_skip'],
      );

      // 21 completed, 9 skipped out of 30 scheduled days -> effective = 21, rate30d = 1.0 -> mastered
      final wPartialSkipped = _weakness('w_part_skip');
      final hPartialSkipped = _habit(
        'h_part_skip',
        weaknessIds: const ['w_part_skip'],
      );

      final result = useCase.compute(
        weaknesses: [wAllSkipped, wPartialSkipped],
        habits: [hAllSkipped, hPartialSkipped],
        schedulesByHabit: {
          'h_all_skip': _dailySchedule('h_all_skip'),
          'h_part_skip': _dailySchedule('h_part_skip'),
        },
        logs: [
          ..._generateDailyLogs(
            habitId: 'h_all_skip',
            endDate: now,
            completedCount: 0,
            skippedCount: 30,
          ),
          ..._generateDailyLogs(
            habitId: 'h_part_skip',
            endDate: now,
            completedCount: 21,
            skippedCount: 9,
          ),
        ],
        now: now,
      );

      expect(result['w_all_skip']!.completedCheckIns30d, 0);
      expect(result['w_all_skip']!.rate30d, 0.0);
      expect(result['w_all_skip']!.rate7d, 0.0);
      expect(result['w_all_skip']!.stage, WeaknessStage.starting);

      expect(result['w_part_skip']!.completedCheckIns30d, 21);
      expect(result['w_part_skip']!.rate30d, closeTo(1.0, 0.0001));
      expect(result['w_part_skip']!.rate7d, closeTo(1.0, 0.0001));
      expect(result['w_part_skip']!.stage, WeaknessStage.mastered);
    },
  );

  test(
    'month-boundary 30d window queries month 11 and month 12 and sums metricValue across multi-weakness habits',
    () async {
      final now = DateTime(2026, 12, 5);
      final w1 = _weakness('w1');
      final w2 = _weakness('w2');
      final sharedHabit = _habit('h_shared', weaknessIds: const ['w1', 'w2']);
      final w2ExtraHabit = _habit('h_w2', weaknessIds: const ['w2']);

      final novLogs = [
        // Outside 30d window (Nov 5 is 31 days inclusive before Dec 5; window starts Nov 6)
        HabitLog(
          id: 'h_shared_2026-11-05',
          habitId: 'h_shared',
          logDate: '2026-11-05',
          status: HabitLogStatus.completed,
          metricValue: 100,
          loggedAt: DateTime(2026, 11, 5),
        ),
        // Inside 30d window (Nov 10)
        HabitLog(
          id: 'h_shared_2026-11-10',
          habitId: 'h_shared',
          logDate: '2026-11-10',
          status: HabitLogStatus.completed,
          metricValue: 25,
          loggedAt: DateTime(2026, 11, 10),
        ),
        // Inside 7d window (Nov 29 .. Dec 5)
        HabitLog(
          id: 'h_shared_2026-11-29',
          habitId: 'h_shared',
          logDate: '2026-11-29',
          status: HabitLogStatus.completed,
          metricValue: 15,
          loggedAt: DateTime(2026, 11, 29),
        ),
      ];

      final decLogs = [
        HabitLog(
          id: 'h_shared_2026-12-01',
          habitId: 'h_shared',
          logDate: '2026-12-01',
          status: HabitLogStatus.completed,
          metricValue: 20,
          loggedAt: DateTime(2026, 12, 1),
        ),
        HabitLog(
          id: 'h_w2_2026-12-02',
          habitId: 'h_w2',
          logDate: '2026-12-02',
          status: HabitLogStatus.completed,
          metricValue: 40,
          loggedAt: DateTime(2026, 12, 2),
        ),
      ];

      when(
        () => habitRepo.getAllHabits(includeArchived: false),
      ).thenAnswer((_) async => Success([sharedHabit, w2ExtraHabit]));
      when(
        () => habitRepo.getScheduleVersions('h_shared'),
      ).thenAnswer((_) async => Success(_dailySchedule('h_shared')));
      when(
        () => habitRepo.getScheduleVersions('h_w2'),
      ).thenAnswer((_) async => Success(_dailySchedule('h_w2')));
      when(
        () => logRepo.getLogsByMonth(2026, 11),
      ).thenAnswer((_) async => Success(novLogs));
      when(
        () => logRepo.getLogsByMonth(2026, 12),
      ).thenAnswer((_) async => Success(decLogs));

      final res = await useCase([w1, w2], now: now);

      expect(res.isSuccess, isTrue);
      final map = res.dataOrNull!;

      // Verify both month 11 and month 12 were queried
      verify(() => logRepo.getLogsByMonth(2026, 11)).called(1);
      verify(() => logRepo.getLogsByMonth(2026, 12)).called(1);

      // w1 gets only h_shared: Nov 10 (25) + Nov 29 (15) + Dec 1 (20) = 60, Nov 5 excluded
      expect(map['w1']!.linkedHabitsCount, 1);
      expect(map['w1']!.completedCheckIns30d, 3);
      expect(map['w1']!.totalMetricValue, closeTo(60, 0.0001));
      expect(map['w1']!.rate30d, closeTo(3 / 30, 0.0001));
      // 7d window: Nov 29..Dec 5 (7 days), 2 completed (Nov 29, Dec 1)
      expect(map['w1']!.rate7d, closeTo(2 / 7, 0.0001));

      // w2 gets both h_shared (60, 3 check-ins) + h_w2 (40, 1 check-in) = 100, 4 check-ins
      expect(map['w2']!.linkedHabitsCount, 2);
      expect(map['w2']!.completedCheckIns30d, 4);
      expect(map['w2']!.totalMetricValue, closeTo(100, 0.0001));
      expect(map['w2']!.rate30d, closeTo(4 / 60, 0.0001));
      // 7d window: 14 scheduled (2 habits * 7 days), 3 completed (Nov 29, Dec 1, Dec 2)
      expect(map['w2']!.rate7d, closeTo(3 / 14, 0.0001));
    },
  );
}
