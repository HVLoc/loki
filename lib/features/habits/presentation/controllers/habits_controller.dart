import 'dart:async';

import 'package:get/get.dart';
import 'package:loki/core/utils/local_date_utils.dart';
import 'package:loki/features/habits/domain/entities/habit.dart';
import 'package:loki/features/habits/domain/entities/habit_schedule_version.dart';
import 'package:loki/features/habits/domain/entities/habit_target_history.dart';
import 'package:loki/features/habits/domain/repositories/habit_repository.dart';
import 'package:loki/features/habits/domain/services/reminder_scheduler.dart';
import 'package:loki/features/habits/domain/usecases/habit_usecases.dart';
import 'package:loki/features/weaknesses/presentation/controllers/weaknesses_controller.dart';
import 'package:uuid/uuid.dart';

class HabitsController extends GetxController {
  HabitsController({
    required GetTodayHabitsUseCase getTodayHabits,
    required LogHabitCheckInUseCase logHabitCheckIn,
    required SaveHabitUseCase saveHabit,
    SwitchHabitTargetUseCase? switchHabitTarget,
    required ReminderScheduler reminderScheduler,
    HabitRepository? habitRepository,
  }) : this._(
         getTodayHabits: getTodayHabits,
         logHabitCheckIn: logHabitCheckIn,
         saveHabit: saveHabit,
         switchHabitTarget: switchHabitTarget,
         reminderScheduler: reminderScheduler,
         habitRepository: habitRepository,
       );

  HabitsController._({
    required this._getTodayHabits,
    required this._logHabitCheckIn,
    required this._saveHabit,
    required this._switchHabitTarget,
    required this._reminderScheduler,
    required this._habitRepository,
  });

  final GetTodayHabitsUseCase _getTodayHabits;
  final LogHabitCheckInUseCase _logHabitCheckIn;
  final SaveHabitUseCase _saveHabit;
  final SwitchHabitTargetUseCase? _switchHabitTarget;
  final ReminderScheduler _reminderScheduler;
  final HabitRepository? _habitRepository;

  final RxList<TodayHabitItem> todayItems = <TodayHabitItem>[].obs;
  final RxList<HabitWithSchedule> allHabits = <HabitWithSchedule>[].obs;
  final RxBool isLoading = false.obs;
  final RxBool isLoadingAll = false.obs;
  final RxBool isSaving = false.obs;
  final RxString errorMessage = ''.obs;
  final RxBool notificationDenied = false.obs;
  final RxString weaknessFeedbackMessage = ''.obs;

  StreamSubscription<ReminderActionEvent>? _reminderSub;
  Timer? _feedbackTimer;
  static const Uuid _uuid = Uuid();

  @override
  void onInit() {
    super.onInit();
    _initNotifications();
    loadTodayHabits();
  }

  Future<void> _initNotifications() async {
    await _reminderScheduler.syncLocalTimezone();
    final perm = await _reminderScheduler.requestPermissionIfNeeded();
    notificationDenied.value = !(perm.dataOrNull ?? true);
    _reminderSub = _reminderScheduler.onReminderAction.listen((event) async {
      final match = todayItems
          .where((item) => item.habit.id == event.habitId)
          .firstOrNull;
      if (match == null) return;
      if (event.action == ReminderActionType.complete) {
        await completeHabit(match.habit);
      } else if (event.action == ReminderActionType.snooze) {
        await _reminderScheduler.snoozeHabitReminder(
          match.habit.id,
          match.habit.title,
          const Duration(minutes: 15),
        );
      }
    });
  }

  Future<void> loadTodayHabits({DateTime? now}) async {
    isLoading.value = true;
    errorMessage.value = '';
    final res = await _getTodayHabits(now: now);
    res.fold(
      (items) => todayItems.assignAll(items),
      (failure) => errorMessage.value = failure.message,
    );
    isLoading.value = false;
  }

  Future<void> completeHabit(
    Habit habit, {
    DateTime? now,
    double? metricValue,
    String? note,
  }) async {
    if (isSaving.value) return;
    isSaving.value = true;
    try {
      final res = await _logHabitCheckIn.complete(
        habitId: habit.id,
        targetSnapshot: habit.currentTarget,
        now: now,
        metricValue: metricValue,
        note: note,
      );
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return;
      }
      clearWeaknessFeedback();
      await loadTodayHabits(now: now);
      _syncWeaknessProgress();
      _emitWeaknessFeedback(habit);
    } finally {
      isSaving.value = false;
    }
  }

  void clearWeaknessFeedback() {
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    weaknessFeedbackMessage.value = '';
  }

  void _emitWeaknessFeedback(Habit habit) {
    if (habit.weaknessIds.isEmpty) return;
    _feedbackTimer?.cancel();
    final titles = <String>[];
    if (Get.isRegistered<WeaknessesController>()) {
      final weaknesses = Get.find<WeaknessesController>().weaknesses;
      final byId = {for (final w in weaknesses) w.id: w.title};
      for (final id in habit.weaknessIds.toSet()) {
        final title = byId[id];
        if (title != null && title.trim().isNotEmpty) {
          titles.add(title.trim());
        }
      }
    }
    weaknessFeedbackMessage.value = titles.isNotEmpty
        ? '+1 rèn luyện cho: ${titles.join(' • ')}'
        : '+1 ngày rèn luyện điểm yếu';
    _feedbackTimer = Timer(const Duration(milliseconds: 2500), () {
      weaknessFeedbackMessage.value = '';
    });
  }

  void _syncWeaknessProgress() {
    if (Get.isRegistered<WeaknessesController>()) {
      unawaited(Get.find<WeaknessesController>().refreshProgress());
    }
  }

  Future<void> skipHabit(Habit habit, {DateTime? now, String? reason}) async {
    if (isSaving.value) return;
    isSaving.value = true;
    try {
      final res = await _logHabitCheckIn.skip(
        habitId: habit.id,
        now: now,
        skipReason: reason,
      );
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return;
      }
      clearWeaknessFeedback();
      await loadTodayHabits(now: now);
      _syncWeaknessProgress();
    } finally {
      isSaving.value = false;
    }
  }

  Future<void> undoCheckIn(Habit habit, {DateTime? now}) async {
    if (isSaving.value) return;
    isSaving.value = true;
    try {
      final res = await _logHabitCheckIn.undo(habitId: habit.id, now: now);
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return;
      }
      clearWeaknessFeedback();
      await loadTodayHabits(now: now);
      _syncWeaknessProgress();
    } finally {
      isSaving.value = false;
    }
  }

  Future<bool> saveNewOrEditedHabit({
    Habit? existing,
    required String title,
    String? currentTarget,
    List<String> weaknessIds = const [],
    String? anchorHabitText,
    int? targetDurationMinutes,
    bool metricPromptEnabled = false,
    String? metricUnit,
    required int weekdaysMask,
    int? reminderTimeMinutes,
  }) async {
    final now = DateTime.now();
    final todayStr = LocalDateUtils.format(now);
    final normalizedTarget = currentTarget?.trim().isEmpty == true
        ? null
        : currentTarget?.trim();
    if (existing == null) {
      final habitId = _uuid.v4();
      final habit = Habit(
        id: habitId,
        weaknessIds: weaknessIds,
        title: title.trim(),
        currentTarget: normalizedTarget,
        anchorHabitText: anchorHabitText?.trim().isEmpty == true
            ? null
            : anchorHabitText?.trim(),
        targetDurationMinutes: targetDurationMinutes,
        metricPromptEnabled: metricPromptEnabled,
        metricUnit: metricUnit,
        status: HabitStatus.active,
        createdAt: now,
        updatedAt: now,
      );
      final schedule = HabitScheduleVersion(
        id: 'v_$todayStr',
        habitId: habitId,
        effectiveFrom: todayStr,
        weekdaysMask: weekdaysMask,
        reminderTimeMinutes: reminderTimeMinutes,
        createdAt: now,
      );
      final res = await _saveHabit.create(
        habit: habit,
        initialSchedule: schedule,
      );
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return false;
      }
    } else {
      final updated = existing.copyWith(
        weaknessIds: weaknessIds,
        title: title.trim(),
        currentTarget: normalizedTarget,
        clearCurrentTarget: normalizedTarget == null,
        anchorHabitText: anchorHabitText?.trim(),
        targetDurationMinutes: targetDurationMinutes,
        metricPromptEnabled: metricPromptEnabled,
        metricUnit: metricUnit,
        updatedAt: now,
      );
      final newSchedule = HabitScheduleVersion(
        id: 'v_$todayStr',
        habitId: existing.id,
        effectiveFrom: todayStr,
        weekdaysMask: weekdaysMask,
        reminderTimeMinutes: reminderTimeMinutes,
        createdAt: now,
      );
      final res = await _saveHabit.update(
        habit: updated,
        newScheduleFromToday: newSchedule,
      );
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return false;
      }
    }
    await Future.wait([loadTodayHabits(), loadAllHabits()]);
    _syncWeaknessProgress();
    return true;
  }

  Future<bool> switchTarget({
    required String habitId,
    required String? newTarget,
    required bool markPreviousCompleted,
  }) async {
    final useCase = _switchHabitTarget;
    if (useCase == null || isSaving.value) return false;
    isSaving.value = true;
    try {
      final res = await useCase(
        habitId: habitId,
        newTarget: newTarget,
        markPreviousCompleted: markPreviousCompleted,
      );
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return false;
      }
      await Future.wait([loadTodayHabits(), loadAllHabits()]);
      _syncWeaknessProgress();
      return true;
    } finally {
      isSaving.value = false;
    }
  }

  Future<void> loadAllHabits() async {
    final repo = _habitRepository;
    if (repo == null) return;
    isLoadingAll.value = true;
    try {
      final res = await repo.getAllHabits(includeArchived: true);
      if (res.isFailure) {
        errorMessage.value = res.failureOrNull!.message;
        return;
      }
      final habits = res.dataOrNull!;
      final items = <HabitWithSchedule>[];
      for (final h in habits) {
        final schRes = await repo.getScheduleVersions(h.id);
        final schedules = [
          ...(schRes.dataOrNull ?? const <HabitScheduleVersion>[]),
        ]..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
        final active = schedules.isNotEmpty
            ? schedules.last
            : HabitScheduleVersion(
                id: 'default_${h.id}',
                habitId: h.id,
                effectiveFrom: LocalDateUtils.format(h.createdAt),
                weekdaysMask: LocalDateUtils.allWeekdaysMask,
                createdAt: h.createdAt,
              );
        items.add(
          HabitWithSchedule(
            habit: h,
            activeSchedule: active,
            allSchedules: schedules,
          ),
        );
      }
      allHabits.assignAll(items);
    } finally {
      isLoadingAll.value = false;
    }
  }

  Future<void> toggleArchiveHabit(Habit habit) async {
    final repo = _habitRepository;
    if (repo == null || isSaving.value) return;
    isSaving.value = true;
    try {
      if (habit.status == HabitStatus.archived) {
        final res = await repo.updateHabitDetails(
          habit.copyWith(status: HabitStatus.active, updatedAt: DateTime.now()),
        );
        if (res.isFailure) {
          errorMessage.value = res.failureOrNull!.message;
          return;
        }
      } else {
        final res = await repo.deleteOrArchiveHabit(
          habit.id,
          hardDelete: false,
        );
        if (res.isFailure) {
          errorMessage.value = res.failureOrNull!.message;
          return;
        }
      }
      await Future.wait([loadTodayHabits(), loadAllHabits()]);
      _syncWeaknessProgress();
    } finally {
      isSaving.value = false;
    }
  }

  Future<List<HabitTargetHistory>> fetchTargetHistory(String habitId) async {
    final useCase = _switchHabitTarget;
    if (useCase == null) return const [];
    final res = await useCase.history(habitId);
    return res.dataOrNull ?? const [];
  }

  @override
  void onClose() {
    _feedbackTimer?.cancel();
    _reminderSub?.cancel();
    super.onClose();
  }
}
