# Weakness Progress Measurement & Feedback Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Automatically measure each weakness's 7-day and 30-day progress from linked daily habits and show immediate feedback on check-in without adding manual input friction.

**Architecture:** A pure-Dart domain use case (`GetWeaknessProgressUseCase`) aggregates active `Habit`s (`weaknessIds`), their `HabitScheduleVersion`s, and `HabitLog`s across the last 30 days into `WeaknessProgress` snapshots. `WeaknessesController` exposes `progressByWeaknessId` to `WeaknessesPage`, while `HabitsController` emits a transient feedback banner on `TodayPage` and refreshes `WeaknessesController` whenever a habit is checked in or saved.

**Tech Stack:** Flutter 3.44.7, GetX, `mocktail`, `flutter_test`, `AppTheme`/`LokiCard`/`LokiPillBadge`.

**Spec:** [2026-12-14-weakness-progress-design.md](file:///c:/lochv/flutter_repo/github/loki/docs/superpowers/specs/2026-12-14-weakness-progress-design.md)

## Global Constraints
- No new Firestore collections or schema changes; compute purely from existing `Habit` (`weaknessIds`), `HabitScheduleVersion`, and `HabitLog`.
- Keep `WeaknessesController` constructor backward-compatible (`GetWeaknessProgressUseCase? getWeaknessProgress` optional) so existing tests (`responsive_pages_test.dart`) continue to compile untouched.
- Support narrow 360px viewports (`Wrap`, `Expanded`, `Flexible`) with zero `RenderFlex` overflow.
- Preserve Soft Red primary (`#E55353` light / `#FF7A7A` dark) and `AppTheme.colors(context)` tokens.

## Review Focus
- **Skipped days excluded from denominator:** A scheduled day logged as `HabitLogStatus.skipped` must not penalize `rate30d` or `rate7d`; if all scheduled days in the window were skipped (`effectiveScheduled == 0`), rate must be `0.0` (not `NaN`/division-by-zero).
- **Month boundary crossing in 30-day window:** When `now` is early in a month (e.g. `2026-12-05`), the 30-day window spans both November and December; `GetWeaknessProgressUseCase` must fetch both months and deduplicate/lookup without missing November logs.
- **One habit linked to multiple weaknesses:** Completing 1 habit with `weaknessIds: ['w1', 'w2']` must credit both `w1` and `w2`, and `TodayPage` feedback must list both titles cleanly.
- **Unlinked or archived habits:** A weakness with 0 active linked habits (or only archived habits) must report `WeaknessStage.unlinked`, `rate30d == 0.0`, and `linkedHabitsCount == 0`.
- **Feedback banner auto-dismiss & controller disposal:** The `TodayPage` feedback banner must not leak timers or fail `pumpAndSettle()` in widget tests when `Get.reset()` disposes `HabitsController`.

---

### Task 1: Domain Entity `WeaknessProgress` & `GetWeaknessProgressUseCase`

**Files:**
- Create: `lib/features/weaknesses/domain/entities/weakness_progress.dart`
- Modify: `lib/features/weaknesses/domain/usecases/weakness_usecases.dart:1-48`
- Test: `test/features/weaknesses/domain/weakness_progress_usecase_test.dart`

**Interfaces:**
- Consumes: `HabitRepository.getAllHabits`, `HabitRepository.getScheduleVersions`, `HabitLogRepository.getLogsByMonth`, `StreakCalculator.resolveScheduleForDate`, `LocalDateUtils`
- Produces:
  - `enum WeaknessStage { unlinked, starting, improving, steady, mastered }`
  - `class WeaknessProgress` (`weaknessId`, `linkedHabitsCount`, `completedCheckIns30d`, `rate30d`, `rate7d`, `totalMetricValue`, `stage`)
  - `class GetWeaknessProgressUseCase` with `Future<Result<Map<String, WeaknessProgress>, Failure>> call(List<Weakness> weaknesses, {DateTime? now})` and synchronous `Map<String, WeaknessProgress> compute(...)`

- [ ] **Step 1: Write the failing unit tests**

Create `test/features/weaknesses/domain/weakness_progress_usecase_test.dart` testing:
1. `unlinked` when `linkedHabitsCount == 0` (including when only archived habits reference the weakness).
2. `starting` when `completedCheckIns30d < 7` or `rate30d < 0.30`.
3. `improving` (`>= 7` and `>= 0.30`), `steady` (`>= 14` and `>= 0.65`), `mastered` (`>= 21` and `>= 0.85`).
4. `skipped` days excluded from denominator (no division-by-zero when `effectiveScheduled == 0`).
5. Month-boundary 30-day window (`now = DateTime(2026, 12, 5)`) queries both month 11 and month 12 and sums `metricValue` across multi-weakness habits.

- [ ] **Step 2: Run test to verify it fails**

Run: `C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat test test/features/weaknesses/domain/weakness_progress_usecase_test.dart`
Expected: FAIL (`weakness_progress.dart` and `GetWeaknessProgressUseCase` do not exist yet).

- [ ] **Step 3: Implement `WeaknessProgress` and `GetWeaknessProgressUseCase`**

1. Create `lib/features/weaknesses/domain/entities/weakness_progress.dart` with `WeaknessStage` and `WeaknessProgress`.
2. Add `GetWeaknessProgressUseCase` to `lib/features/weaknesses/domain/usecases/weakness_usecases.dart`:
   - Fetch `getAllHabits(includeArchived: false)`, `getScheduleVersions` for linked habits, and `getLogsByMonth` for the unique `(year, month)` pairs covered by `[now - 29 days .. now]`.
   - Compute `rate30d`, `rate7d`, `completedCheckIns30d`, `totalMetricValue`, and resolve `WeaknessStage` using the exact thresholds from the spec.

- [ ] **Step 4: Run test to verify it passes**

Run: `C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat test test/features/weaknesses/domain/weakness_progress_usecase_test.dart`
Expected: PASS (5/5 tests passed).

---

### Task 2: Wire `WeaknessesController`, `WeaknessBinding` & `HabitsController` Sync + Feedback

**Files:**
- Modify: `lib/features/weaknesses/presentation/controllers/weaknesses_controller.dart:1-110`
- Modify: `lib/features/weaknesses/presentation/bindings/weakness_binding.dart:1-40`
- Modify: `lib/features/habits/presentation/controllers/habits_controller.dart:40-128,170-210`
- Test: `test/features/habits/presentation/habits_controller_test.dart`

**Interfaces:**
- Consumes: `GetWeaknessProgressUseCase` (from Task 1)
- Produces:
  - `WeaknessesController`: `final RxMap<String, WeaknessProgress> progressByWeaknessId = <String, WeaknessProgress>{}.obs;` and optional `GetWeaknessProgressUseCase? getWeaknessProgress` parameter; `loadWeaknesses` populates `progressByWeaknessId`.
  - `HabitsController`: `final RxString weaknessFeedbackMessage = ''.obs;` + `void clearWeaknessFeedback()`. On `completeHabit` (when `habit.weaknessIds.isNotEmpty`), sets `weaknessFeedbackMessage` to `'+1 rèn luyện cho: ${titles.join(' • ')}'` (resolving titles if `WeaknessesController` is registered, else generic `'+1 ngày rèn luyện điểm yếu'`), and triggers `WeaknessesController.loadWeaknesses()` if registered.

- [ ] **Step 1: Write failing controller test in `test/features/habits/presentation/habits_controller_test.dart`**

Add test verifying that completing a habit with `weaknessIds: ['w1']` when `WeaknessesController` is registered updates `weaknessFeedbackMessage` with the weakness title and clears cleanly via `clearWeaknessFeedback()`.

- [ ] **Step 2: Run test to verify it fails**

Run: `C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat test test/features/habits/presentation/habits_controller_test.dart`
Expected: FAIL (`weaknessFeedbackMessage` not defined).

- [ ] **Step 3: Update `WeaknessesController`, `WeaknessBinding`, and `HabitsController`**

1. In `WeaknessesController`: add optional `GetWeaknessProgressUseCase? getWeaknessProgress`, `RxMap<String, WeaknessProgress> progressByWeaknessId`, and call it in `loadWeaknesses()`.
2. In `WeaknessBinding`: register `GetWeaknessProgressUseCase` using `Get.find<HabitRepository>()` and `Get.find<HabitLogRepository>()` (note: `HabitBinding` is registered alongside `WeaknessBinding` in `AppPages.pages`) and pass it to `WeaknessesController`.
3. In `HabitsController`: add `weaknessFeedbackMessage`, `clearWeaknessFeedback()`, emit feedback in `completeHabit`, and refresh `WeaknessesController` if registered on check-in / save.

- [ ] **Step 4: Run test to verify it passes**

Run: `C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat test test/features/habits/presentation/habits_controller_test.dart`
Expected: PASS.

---

### Task 3: Upgrade `WeaknessesPage` Progress Cards & `TodayPage` Feedback Banner

**Files:**
- Modify: `lib/features/weaknesses/presentation/pages/weaknesses_page.dart:1-202`
- Modify: `lib/features/habits/presentation/pages/today_page.dart:40-100`
- Test: `test/features/weaknesses/presentation/weaknesses_page_test.dart`
- Test: `test/ui/responsive_pages_test.dart`

**Interfaces:**
- Consumes: `WeaknessesController.progressByWeaknessId`, `WeaknessProgress`, `WeaknessStage`, `HabitsController.weaknessFeedbackMessage`
- Produces: Progress-enabled `WeaknessesPage` cards + `TodayPage` dismissible/auto-hiding feedback banner

- [ ] **Step 1: Write failing widget test `test/features/weaknesses/presentation/weaknesses_page_test.dart`**

Test that `WeaknessesPage` renders:
1. Summary header with total weaknesses and steady/mastered count.
2. Each weakness card displays its stage pill (`Đang cải thiện`), 30-day progress percentage (`72%`), linked habits count (`2 thói quen`), and 7-day rate (`Tuần này 85%`) without overflow at `360x740`.

- [ ] **Step 2: Run test to verify it fails**

Run: `C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat test test/features/weaknesses/presentation/weaknesses_page_test.dart`
Expected: FAIL (stage pill and 30-day progress bar not rendered yet).

- [ ] **Step 3: Update `WeaknessesPage` and `TodayPage`**

1. In `WeaknessesPage`: render stage pill (`_stageLabel` / `_stageColor`), `LinearProgressIndicator` for `rate30d` + percentage, and `Wrap` of `LokiPillBadge`s (`linkedHabitsCount`, `Tuần này X%`, `completedCheckIns30d lượt`, plus `metricLabel` / `totalMetricValue` if present).
2. In `TodayPage`: show a compact emerald/primary feedback banner inside `CustomScrollView` when `controller.weaknessFeedbackMessage.value.isNotEmpty`, with a close icon and `Future.delayed` / `Timer` auto-clear cancelled on `onClose` (no dangling timers in tests).

- [ ] **Step 4: Run full analyzer and test suite**

Run: `C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat analyze --no-pub && C:\Users\hvllo\fvm\versions\3.44.7\bin\flutter.bat test --no-pub`
Expected: `No issues found!` and all tests pass (including `weaknesses_page_test.dart` and `responsive_pages_test.dart` across `360x740`, `390x844`, `768x1024`).

---

## Self-Review
- **Spec coverage:**
  - `WeaknessProgress` + 5 stages (`unlinked`, `starting`, `improving`, `steady`, `mastered`) → Task 1.
  - `WeaknessesController` + `WeaknessesPage` progress card & header → Tasks 2 & 3.
  - `TodayPage` instant feedback + cross-tab sync → Tasks 2 & 3.
- **Type consistency:** `WeaknessStage`, `WeaknessProgress`, `GetWeaknessProgressUseCase`, `progressByWeaknessId`, `weaknessFeedbackMessage` match identically across all 3 tasks.
- **Review Focus coverage:** All 5 edge cases (skipped days, month boundary, multi-weakness habit, unlinked/archived habits, timer disposal) have explicit test assertions in Tasks 1–3.
