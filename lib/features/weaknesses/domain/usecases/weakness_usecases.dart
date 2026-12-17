import 'package:loki/core/error/failures.dart';
import 'package:loki/core/error/result.dart';
import 'package:loki/core/utils/local_date_utils.dart';
import 'package:loki/features/habits/domain/entities/habit.dart';
import 'package:loki/features/habits/domain/entities/habit_log.dart';
import 'package:loki/features/habits/domain/entities/habit_schedule_version.dart';
import 'package:loki/features/habits/domain/repositories/habit_log_repository.dart';
import 'package:loki/features/habits/domain/repositories/habit_repository.dart';
import 'package:loki/features/habits/domain/usecases/streak_calculator.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness_progress.dart';
import 'package:loki/features/weaknesses/domain/repositories/weakness_repository.dart';

class GetWeaknessesUseCase {
  const GetWeaknessesUseCase(this._repository);
  final WeaknessRepository _repository;

  Future<Result<List<Weakness>, Failure>> call({
    bool includeArchived = false,
  }) => _repository.getWeaknesses(includeArchived: includeArchived);
}

class SaveWeaknessUseCase {
  const SaveWeaknessUseCase(this._repository);
  final WeaknessRepository _repository;

  Future<Result<Weakness, Failure>> call(Weakness weakness) {
    if (weakness.title.trim().isEmpty) {
      return Future.value(
        const FailureResult(ValidationFailure('Weakness title is required')),
      );
    }
    return _repository.saveWeakness(weakness);
  }
}

class ArchiveWeaknessUseCase {
  const ArchiveWeaknessUseCase(this._repository);
  final WeaknessRepository _repository;

  Future<Result<void, Failure>> call(
    String weaknessId, {
    required bool archiveLinkedHabits,
  }) => _repository.archiveWeakness(
    weaknessId,
    archiveLinkedHabits: archiveLinkedHabits,
  );
}

class SeedStarterWeaknessesUseCase {
  const SeedStarterWeaknessesUseCase(this._repository);
  final WeaknessRepository _repository;

  Future<Result<void, Failure>> call() =>
      _repository.seedStarterWeaknessesIfEmpty();
}

/// Computes 7-day and 30-day [WeaknessProgress] from existing habits, schedules, and logs.
class GetWeaknessProgressUseCase {
  const GetWeaknessProgressUseCase({
    required this.habitRepository,
    required this.habitLogRepository,
  });

  final HabitRepository habitRepository;
  final HabitLogRepository habitLogRepository;

  Future<Result<Map<String, WeaknessProgress>, Failure>> call(
    List<Weakness> weaknesses, {
    DateTime? now,
  }) async {
    if (weaknesses.isEmpty) {
      return const Success(<String, WeaknessProgress>{});
    }

    final targetDate = LocalDateUtils.stripTime(now ?? DateTime.now());
    final habitsRes = await habitRepository.getAllHabits(
      includeArchived: false,
    );
    if (habitsRes.isFailure) {
      return FailureResult(habitsRes.failureOrNull!);
    }

    final weaknessIdSet = {for (final w in weaknesses) w.id};
    final activeHabits = habitsRes.dataOrNull!
        .where((h) => h.status == HabitStatus.active)
        .toList();
    final linkedHabits = activeHabits
        .where((h) => h.weaknessIds.any(weaknessIdSet.contains))
        .toList();

    if (linkedHabits.isEmpty) {
      return Success(
        compute(
          weaknesses: weaknesses,
          habits: activeHabits,
          schedulesByHabit: const {},
          logs: const [],
          now: targetDate,
        ),
      );
    }

    final schedulesByHabit = <String, List<HabitScheduleVersion>>{};
    for (final habit in linkedHabits) {
      final schRes = await habitRepository.getScheduleVersions(habit.id);
      if (schRes.isFailure) {
        return FailureResult(schRes.failureOrNull!);
      }
      schedulesByHabit[habit.id] = schRes.dataOrNull!;
    }

    final start30d = targetDate.subtract(const Duration(days: 29));
    final months = _monthsInRange(start30d, targetDate);
    final logs = <HabitLog>[];
    for (final (year, month) in months) {
      final logsRes = await habitLogRepository.getLogsByMonth(year, month);
      if (logsRes.isFailure) {
        return FailureResult(logsRes.failureOrNull!);
      }
      logs.addAll(logsRes.dataOrNull!);
    }

    return Success(
      compute(
        weaknesses: weaknesses,
        habits: activeHabits,
        schedulesByHabit: schedulesByHabit,
        logs: logs,
        now: targetDate,
      ),
    );
  }

  /// Pure synchronous computation for testability and single-pass aggregation.
  Map<String, WeaknessProgress> compute({
    required List<Weakness> weaknesses,
    required List<Habit> habits,
    required Map<String, List<HabitScheduleVersion>> schedulesByHabit,
    required List<HabitLog> logs,
    required DateTime now,
  }) {
    if (weaknesses.isEmpty) {
      return const <String, WeaknessProgress>{};
    }

    final today = LocalDateUtils.stripTime(now);
    final start30d = today.subtract(const Duration(days: 29));
    final start7d = today.subtract(const Duration(days: 6));

    final weaknessIdSet = {for (final w in weaknesses) w.id};
    final activeLinkedHabits = habits
        .where(
          (h) =>
              h.status == HabitStatus.active &&
              h.weaknessIds.any(weaknessIdSet.contains),
        )
        .toList();

    final logLookup = <String, HabitLog>{
      for (final log in logs) '${log.habitId}_${log.logDate}': log,
    };

    final accumulators = <String, _WeaknessAccumulator>{
      for (final w in weaknesses) w.id: _WeaknessAccumulator(),
    };

    for (final habit in activeLinkedHabits) {
      final stats = _computeHabitWindow(
        habit: habit,
        schedules: schedulesByHabit[habit.id] ?? const [],
        logLookup: logLookup,
        start30d: start30d,
        start7d: start7d,
        today: today,
      );

      for (final weaknessId in habit.weaknessIds.toSet()) {
        final acc = accumulators[weaknessId];
        if (acc == null) continue;
        acc.linkedHabitsCount += 1;
        acc.completed30d += stats.completed30d;
        acc.scheduled30d += stats.scheduled30d;
        acc.skipped30d += stats.skipped30d;
        acc.completed7d += stats.completed7d;
        acc.scheduled7d += stats.scheduled7d;
        acc.skipped7d += stats.skipped7d;
        acc.totalMetricValue += stats.totalMetricValue;
      }
    }

    return {
      for (final w in weaknesses) w.id: accumulators[w.id]!.toProgress(w.id),
    };
  }

  static List<(int, int)> _monthsInRange(DateTime start, DateTime end) {
    final months = <(int, int)>[];
    var cursor = DateTime(start.year, start.month, 1);
    final endMonth = DateTime(end.year, end.month, 1);
    while (!cursor.isAfter(endMonth)) {
      months.add((cursor.year, cursor.month));
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return months;
  }

  static _HabitWindowStats _computeHabitWindow({
    required Habit habit,
    required List<HabitScheduleVersion> schedules,
    required Map<String, HabitLog> logLookup,
    required DateTime start30d,
    required DateTime start7d,
    required DateTime today,
  }) {
    if (schedules.isEmpty) {
      return const _HabitWindowStats();
    }

    final sortedSchedules = [...schedules]
      ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));

    var completed30d = 0;
    var scheduled30d = 0;
    var skipped30d = 0;
    var completed7d = 0;
    var scheduled7d = 0;
    var skipped7d = 0;
    var totalMetricValue = 0.0;

    var cursor = start30d;
    while (!cursor.isAfter(today)) {
      final dateStr = LocalDateUtils.format(cursor);
      final active = StreakCalculator.resolveScheduleForDate(
        sortedSchedules,
        dateStr,
      );
      if (active != null &&
          LocalDateUtils.isScheduledOnDate(cursor, active.weekdaysMask)) {
        final in7d = !cursor.isBefore(start7d);
        scheduled30d += 1;
        if (in7d) scheduled7d += 1;

        final log = logLookup['${habit.id}_$dateStr'];
        if (log?.status == HabitLogStatus.completed) {
          completed30d += 1;
          totalMetricValue += log?.metricValue ?? 0.0;
          if (in7d) completed7d += 1;
        } else if (log?.status == HabitLogStatus.skipped) {
          skipped30d += 1;
          if (in7d) skipped7d += 1;
        }
      }
      cursor = cursor.add(const Duration(days: 1));
    }

    return _HabitWindowStats(
      completed30d: completed30d,
      scheduled30d: scheduled30d,
      skipped30d: skipped30d,
      completed7d: completed7d,
      scheduled7d: scheduled7d,
      skipped7d: skipped7d,
      totalMetricValue: totalMetricValue,
    );
  }
}

class _HabitWindowStats {
  const _HabitWindowStats({
    this.completed30d = 0,
    this.scheduled30d = 0,
    this.skipped30d = 0,
    this.completed7d = 0,
    this.scheduled7d = 0,
    this.skipped7d = 0,
    this.totalMetricValue = 0.0,
  });

  final int completed30d;
  final int scheduled30d;
  final int skipped30d;
  final int completed7d;
  final int scheduled7d;
  final int skipped7d;
  final double totalMetricValue;
}

class _WeaknessAccumulator {
  int linkedHabitsCount = 0;
  int completed30d = 0;
  int scheduled30d = 0;
  int skipped30d = 0;
  int completed7d = 0;
  int scheduled7d = 0;
  int skipped7d = 0;
  double totalMetricValue = 0.0;

  WeaknessProgress toProgress(String weaknessId) {
    if (linkedHabitsCount == 0) {
      return WeaknessProgress.unlinked(weaknessId);
    }

    final effective30d = scheduled30d - skipped30d;
    final rate30d = effective30d <= 0
        ? 0.0
        : (completed30d / effective30d).clamp(0.0, 1.0);

    final effective7d = scheduled7d - skipped7d;
    final rate7d = effective7d <= 0
        ? 0.0
        : (completed7d / effective7d).clamp(0.0, 1.0);

    return WeaknessProgress(
      weaknessId: weaknessId,
      linkedHabitsCount: linkedHabitsCount,
      completedCheckIns30d: completed30d,
      rate30d: rate30d,
      rate7d: rate7d,
      totalMetricValue: totalMetricValue,
      stage: _resolveStage(rate30d),
    );
  }

  WeaknessStage _resolveStage(double rate30d) {
    if (linkedHabitsCount == 0) return WeaknessStage.unlinked;
    if (completed30d >= 21 && rate30d >= 0.85) return WeaknessStage.mastered;
    if (completed30d >= 14 && rate30d >= 0.65) return WeaknessStage.steady;
    if (completed30d >= 7 && rate30d >= 0.30) return WeaknessStage.improving;
    return WeaknessStage.starting;
  }
}
