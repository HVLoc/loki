import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loki/core/error/result.dart';
import 'package:loki/core/i18n/app_translations.dart';
import 'package:loki/core/theme/app_theme.dart';
import 'package:loki/features/habits/domain/entities/habit.dart';
import 'package:loki/features/habits/domain/entities/habit_log.dart';
import 'package:loki/features/habits/domain/entities/habit_schedule_version.dart';
import 'package:loki/features/habits/domain/repositories/habit_log_repository.dart';
import 'package:loki/features/habits/domain/repositories/habit_repository.dart';
import 'package:loki/features/habits/domain/services/reminder_scheduler.dart';
import 'package:loki/features/habits/domain/usecases/habit_usecases.dart';
import 'package:loki/features/habits/domain/usecases/streak_calculator.dart';
import 'package:loki/features/habits/presentation/controllers/habits_controller.dart';
import 'package:loki/features/habits/presentation/pages/today_page.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness_progress.dart';
import 'package:loki/features/weaknesses/domain/repositories/weakness_repository.dart';
import 'package:loki/features/weaknesses/domain/usecases/weakness_usecases.dart';
import 'package:loki/features/weaknesses/presentation/controllers/weaknesses_controller.dart';
import 'package:loki/features/weaknesses/presentation/pages/weakness_detail_page.dart';
import 'package:loki/features/weaknesses/presentation/pages/weaknesses_page.dart';
import 'package:mocktail/mocktail.dart';

class _MockWeaknessRepo extends Mock implements WeaknessRepository {}

class _MockHabitRepo extends Mock implements HabitRepository {}

class _MockLogRepo extends Mock implements HabitLogRepository {}

class _MockScheduler extends Mock implements ReminderScheduler {}

Widget _wrapCupertinoApp(Widget home) {
  return GetMaterialApp(
    theme: AppTheme.light,
    translations: AppTranslations(),
    locale: const Locale('vi', 'VN'),
    home: home,
    builder: (ctx, child) {
      final cupertinoTheme = AppTheme.cupertinoFor(Theme.of(ctx).brightness);
      return CupertinoTheme(
        data: cupertinoTheme,
        child: DefaultTextStyle(
          style: cupertinoTheme.textTheme.textStyle,
          child: child ?? const SizedBox.shrink(),
        ),
      );
    },
  );
}

void main() {
  setUp(() {
    Get.testMode = true;
  });

  tearDown(Get.reset);

  testWidgets(
    'WeaknessesPage renders progress card at 360x740 without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final weaknessRepo = _MockWeaknessRepo();
      when(
        () => weaknessRepo.seedStarterWeaknessesIfEmpty(),
      ).thenAnswer((_) async => const Success(null));
      when(
        () => weaknessRepo.getWeaknesses(
          includeArchived: any(named: 'includeArchived'),
        ),
      ).thenAnswer(
        (_) async => Success([
          Weakness(
            id: 'w1',
            title: 'Tiếng Anh kém',
            actionOrientation: '20–30 phút/ngày: học đầy đủ theo lộ trình Prep',
            metricLabel: 'Số ngày học/tháng',
            status: WeaknessStatus.active,
            createdAt: DateTime(2026, 11, 1),
            updatedAt: DateTime(2026, 11, 1),
          ),
        ]),
      );

      final controller = Get.put(
        WeaknessesController(
          getWeaknesses: GetWeaknessesUseCase(weaknessRepo),
          saveWeakness: SaveWeaknessUseCase(weaknessRepo),
          archiveWeakness: ArchiveWeaknessUseCase(weaknessRepo),
          seedStarterWeaknesses: SeedStarterWeaknessesUseCase(weaknessRepo),
        ),
      );

      await tester.pumpWidget(_wrapCupertinoApp(const WeaknessesPage()));
      await tester.pumpAndSettle();

      controller.progressByWeaknessId['w1'] = const WeaknessProgress(
        weaknessId: 'w1',
        linkedHabitsCount: 2,
        completedCheckIns30d: 18,
        rate30d: 0.72,
        rate7d: 0.85,
        totalMetricValue: 0,
        stage: WeaknessStage.improving,
      );
      await tester.pump();

      expect(find.text('Đang cải thiện'), findsOneWidget);
      expect(find.text('72%'), findsOneWidget);
      expect(find.text('2 thói quen'), findsOneWidget);
      expect(find.text('Tuần này 85%'), findsOneWidget);
      expect(find.text('18 lượt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TodayPage displays weakness feedback banner and dismisses on close tap',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final habitRepo = _MockHabitRepo();
      final logRepo = _MockLogRepo();
      final scheduler = _MockScheduler();

      when(
        () => scheduler.onReminderAction,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => scheduler.syncLocalTimezone(),
      ).thenAnswer((_) async => const Success(null));
      when(
        () => scheduler.requestPermissionIfNeeded(),
      ).thenAnswer((_) async => const Success(true));
      when(
        () => habitRepo.getHabitsForDate(any()),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => logRepo.getLogsByDate(any()),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => logRepo.getLogsByDate(any()),
      ).thenAnswer((_) async => const Success([]));

      final controller = Get.put(
        HabitsController(
          getTodayHabits: GetTodayHabitsUseCase(
            habitRepository: habitRepo,
            habitLogRepository: logRepo,
            streakCalculator: const StreakCalculator(),
          ),
          logHabitCheckIn: LogHabitCheckInUseCase(logRepo),
          saveHabit: SaveHabitUseCase(habitRepo, scheduler),
          reminderScheduler: scheduler,
        ),
      );

      await tester.pumpWidget(_wrapCupertinoApp(const TodayPage()));
      await tester.pumpAndSettle();

      controller.weaknessFeedbackMessage.value =
          '+1 rèn luyện cho: Tiếng Anh kém';
      await tester.pump();

      expect(find.text('+1 rèn luyện cho: Tiếng Anh kém'), findsOneWidget);

      await tester.tap(find.byIcon(CupertinoIcons.xmark_circle_fill));
      await tester.pump();

      expect(controller.weaknessFeedbackMessage.value, isEmpty);
      expect(find.text('+1 rèn luyện cho: Tiếng Anh kém'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TodayPage feedback banner auto-dismisses after 2500ms and disposes timer cleanly on Get.reset()',
    (tester) async {
      final habitRepo = _MockHabitRepo();
      final logRepo = _MockLogRepo();
      final scheduler = _MockScheduler();
      registerFallbackValue(
        HabitLog(
          id: 'fb',
          habitId: 'h1',
          logDate: '2026-12-14',
          status: HabitLogStatus.completed,
          loggedAt: DateTime(2026, 12, 14),
        ),
      );
      final linkedHabit = Habit(
        id: 'h1',
        weaknessIds: const ['w1'],
        title: 'Đọc sách 20p',
        status: HabitStatus.active,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final schedule = HabitScheduleVersion(
        id: 's1',
        habitId: 'h1',
        effectiveFrom: '2026-12-01',
        weekdaysMask: 127,
        createdAt: DateTime(2026, 12, 1),
      );
      final completedLog = HabitLog(
        id: 'h1_2026-12-14',
        habitId: 'h1',
        logDate: '2026-12-14',
        status: HabitLogStatus.completed,
        loggedAt: DateTime(2026, 12, 14),
      );

      when(
        () => scheduler.onReminderAction,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => scheduler.syncLocalTimezone(),
      ).thenAnswer((_) async => const Success(null));
      when(
        () => scheduler.requestPermissionIfNeeded(),
      ).thenAnswer((_) async => const Success(true));
      when(() => habitRepo.getHabitsForDate(any())).thenAnswer(
        (_) async => Success([
          HabitWithSchedule(
            habit: linkedHabit,
            activeSchedule: schedule,
            allSchedules: [schedule],
          ),
        ]),
      );
      when(
        () => logRepo.getLogsByDate(any()),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => logRepo.getLogsForHabit('h1'),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => logRepo.upsertLog(any()),
      ).thenAnswer((_) async => Success(completedLog));

      final controller = Get.put(
        HabitsController(
          getTodayHabits: GetTodayHabitsUseCase(
            habitRepository: habitRepo,
            habitLogRepository: logRepo,
            streakCalculator: const StreakCalculator(),
          ),
          logHabitCheckIn: LogHabitCheckInUseCase(logRepo),
          saveHabit: SaveHabitUseCase(habitRepo, scheduler),
          reminderScheduler: scheduler,
        ),
      );

      await tester.pumpWidget(_wrapCupertinoApp(const TodayPage()));
      await tester.pumpAndSettle();

      // Trigger real completeHabit -> starts 2500ms timer
      await controller.completeHabit(linkedHabit, now: DateTime(2026, 12, 14));
      await tester.pump();
      expect(controller.weaknessFeedbackMessage.value, isNotEmpty);

      // Advance past 2500ms -> banner auto-dismisses
      await tester.pump(const Duration(milliseconds: 2600));
      expect(controller.weaknessFeedbackMessage.value, isEmpty);

      // Trigger again and delete controller via Get.delete() while timer is still active
      await controller.completeHabit(linkedHabit, now: DateTime(2026, 12, 14));
      await tester.pump();
      expect(controller.weaknessFeedbackMessage.value, isNotEmpty);
      await Get.delete<HabitsController>(force: true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'WeaknessDetailPage renders progress KPIs and linked habits cleanly at 360x740',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final wRepo = _MockWeaknessRepo();
      final habitRepo = _MockHabitRepo();
      final logRepo = _MockLogRepo();
      final scheduler = _MockScheduler();

      final weakness = Weakness(
        id: 'w1',
        title: 'Tiếng Anh kém',
        actionOrientation: '20–30 phút/ngày theo lộ trình Prep',
        metricLabel: 'Số ngày học/tháng',
        status: WeaknessStatus.active,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final linkedHabit = Habit(
        id: 'h1',
        weaknessIds: const ['w1'],
        title: 'Học Prep 25p',
        currentTarget: 'Unit 4 Listening',
        targetDurationMinutes: 25,
        status: HabitStatus.active,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final schedule = HabitScheduleVersion(
        id: 's1',
        habitId: 'h1',
        effectiveFrom: '2026-12-01',
        weekdaysMask: 127,
        createdAt: DateTime(2026, 12, 1),
      );

      when(
        () => wRepo.seedStarterWeaknessesIfEmpty(),
      ).thenAnswer((_) async => const Success(null));
      when(
        () =>
            wRepo.getWeaknesses(includeArchived: any(named: 'includeArchived')),
      ).thenAnswer((_) async => Success([weakness]));
      when(
        () => scheduler.onReminderAction,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => scheduler.syncLocalTimezone(),
      ).thenAnswer((_) async => const Success(null));
      when(
        () => scheduler.requestPermissionIfNeeded(),
      ).thenAnswer((_) async => const Success(true));
      when(
        () => habitRepo.getHabitsForDate(any()),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => logRepo.getLogsByDate(any()),
      ).thenAnswer((_) async => const Success([]));
      when(
        () => habitRepo.getAllHabits(includeArchived: true),
      ).thenAnswer((_) async => Success([linkedHabit]));
      when(
        () => habitRepo.getScheduleVersions('h1'),
      ).thenAnswer((_) async => Success([schedule]));

      final wCtrl = Get.put(
        WeaknessesController(
          getWeaknesses: GetWeaknessesUseCase(wRepo),
          saveWeakness: SaveWeaknessUseCase(wRepo),
          archiveWeakness: ArchiveWeaknessUseCase(wRepo),
          seedStarterWeaknesses: SeedStarterWeaknessesUseCase(wRepo),
        ),
      );
      wCtrl.progressByWeaknessId['w1'] = const WeaknessProgress(
        weaknessId: 'w1',
        linkedHabitsCount: 1,
        completedCheckIns30d: 18,
        rate30d: 0.72,
        rate7d: 0.85,
        totalMetricValue: 0,
        stage: WeaknessStage.steady,
      );

      Get.put(
        HabitsController(
          getTodayHabits: GetTodayHabitsUseCase(
            habitRepository: habitRepo,
            habitLogRepository: logRepo,
            streakCalculator: const StreakCalculator(),
          ),
          logHabitCheckIn: LogHabitCheckInUseCase(logRepo),
          saveHabit: SaveHabitUseCase(habitRepo, scheduler),
          reminderScheduler: scheduler,
          habitRepository: habitRepo,
        ),
      );

      await tester.pumpWidget(
        _wrapCupertinoApp(WeaknessDetailPage(initialWeakness: weakness)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tiếng Anh kém'), findsOneWidget);
      expect(find.text('Vững vàng'), findsOneWidget);
      expect(find.text('72%'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      expect(find.text('18 lượt'), findsOneWidget);
      expect(find.text('Học Prep 25p'), findsOneWidget);
      expect(find.text('Đang làm: Unit 4 Listening'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
