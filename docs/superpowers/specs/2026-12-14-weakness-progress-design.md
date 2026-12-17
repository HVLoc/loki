# Thiết kế: Cơ chế đo lường & phản hồi tiến bộ của Điểm yếu (Cách A)

**Ngày:** 2026-12-14  
**Phạm vi:** Tính năng đo lường tự động từ thói quen hằng ngày cho Loki (`Weaknesses` + `TodayPage` feedback).

---

## 1. Mục tiêu & Lý do (Intent & Why)
- **Mục tiêu:** Giúp người dùng nhìn thấy rõ ràng từng **Điểm yếu** đang được cải thiện ra sao chỉ thông qua việc check-in thói quen hằng ngày, không tạo thêm thao tác nhập liệu thủ công.
- **Không làm (Non-goals):**
  - Không thêm form tự chấm điểm 1–10 thủ công hay nhật ký bằng chứng riêng.
  - Không thay đổi schema Firestore hay tạo collection mới; tính toán hoàn toàn từ `Habit` (`weaknessIds`), `HabitScheduleVersion`, và `HabitLog` hiện có.
- **Tránh thất bại (Anti-goals):**
  - Không hiện số liệu gây nản nếu mới tạo điểm yếu (khi chưa đủ dữ liệu, hiển thị trạng thái *Khởi động* tích cực).
  - Không làm chậm màn hình Điểm yếu (tổng hợp dữ liệu trong 1 lượt đọc theo cửa sổ 30 ngày).

---

## 2. Cách tiếp cận (Approaches)
- **Cách A — Tự động hoàn toàn từ thói quen (Đã chọn):** Tổng hợp tỷ lệ hoàn thành 7 ngày / 30 ngày, số ngày đã rèn luyện và cấp độ tiến bộ từ `HabitLog`.
- **Cách B — Tự chấm điểm định kỳ (Loại):** Đo kết quả chủ quan nhưng tăng ma sát nhập liệu.
- **Cách C — Kết hợp (Loại):** Đầy đủ hơn nhưng phức tạp hơn nhu cầu hiện tại.

---

## 3. Thiết kế chi tiết

### 3.1. Mô hình & Công thức tính (`WeaknessProgress`)
Với mỗi `Weakness`, lọc các thói quen active có `habit.weaknessIds.contains(weakness.id)`:
- **`linkedHabitsCount`**: Số thói quen active đang gắn.
- **`completedCheckIns30d`**: Tổng lượt `HabitLogStatus.completed` của các thói quen gắn trong 30 ngày gần nhất.
- **`rate30d`** (`0.0 .. 1.0`): `completed / effectiveScheduled` trong 30 ngày (loại trừ ngày `skipped` khỏi mẫu số, giống logic `StatsUseCases`).
- **`rate7d`** (`0.0 .. 1.0`): Tương tự trong 7 ngày gần nhất (phong độ tuần này).
- **`totalMetricValue`**: Tổng `metricValue` (nếu các thói quen gắn có ghi nhận chỉ số trong 30 ngày).
- **`WeaknessStage` (Cấp độ tiến bộ)**:
  1. `unlinked` (*Chưa gắn thói quen*): `linkedHabitsCount == 0`
  2. `starting` (*Khởi động*): `completedCheckIns30d < 7` hoặc `rate30d < 0.30`
  3. `improving` (*Đang cải thiện*): `completedCheckIns30d >= 7` và `rate30d >= 0.30`
  4. `steady` (*Vững vàng*): `completedCheckIns30d >= 14` và `rate30d >= 0.65`
  5. `mastered` (*Làm chủ*): `completedCheckIns30d >= 21` và `rate30d >= 0.85`

### 3.2. Hiển thị trên `WeaknessesPage`
Mỗi thẻ Điểm yếu nâng cấp thành thẻ tiến bộ:
```text
┌─────────────────────────────────────────────┐
│ [⚡] Tiếng Anh kém             [Đang cải thiện] │
│      20–30 phút/ngày theo lộ trình Prep     │
│                                             │
│ Tiến bộ 30 ngày                        72%  │
│ ████████████████████░░░░░░░░                │
│                                             │
│ [2 thói quen]  [Tuần này 85%]  [18 lượt]    │
└─────────────────────────────────────────────┘
```
- Header tóm tắt trên cùng hiển thị: số điểm yếu đang theo dõi + số điểm yếu đạt mức *Vững vàng / Làm chủ*.

### 3.3. Phản hồi tức thì trên `TodayPage`
Khi người dùng bấm **Hoàn thành** một thói quen có gắn `weaknessIds` (không trống):
- `HabitsController` phát sự kiện / cập nhật `lastFeedbackMessage` (ví dụ: `"+1 rèn luyện cho: Tiếng Anh kém • Thiếu kỷ luật"`).
- Hiển thị một banner/pill phản hồi nhẹ ở đầu danh sách (hoặc toast Cupertino gọn, tự ẩn sau 2.5s) để người dùng cảm nhận ngay tác động trực tiếp lên điểm yếu, không chặn thao tác tiếp theo.

### 3.4. Đồng bộ giữa các tab
- Khi `HabitsController` check-in (`completeHabit` / `skipHabit` / `undoCheckIn`) hoặc lưu thói quen mới/sửa, nếu `WeaknessesController` đã đăng ký thì gọi làm mới `loadWeaknesses()` (hoặc `refreshProgress()`) để số liệu trên tab Điểm yếu luôn khớp ngay lập tức.

---

## 4. Điểm cần kiểm tra & Rủi ro
- **Test cũ:** `WeaknessesController` cần giữ constructor tương thích ngược (nhận `HabitRepository?` / `HabitLogRepository?` hoặc `GetWeaknessProgressUseCase?` dạng optional để không làm gãy `responsive_pages_test.dart`).
- **Màn hình hẹp 360px:** Tất cả hàng chip (`Wrap`) và tiêu đề đều dùng `Expanded`/`Flexible` để không bị tràn ngang.
