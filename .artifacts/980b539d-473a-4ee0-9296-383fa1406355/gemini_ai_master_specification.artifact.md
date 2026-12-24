# [Gemini AI Master Specification] MOA 앱 - 하이브리드 아키텍처 및 개발 현황 사양서

> **문서 대상**: 다른 Gemini AI 모델 또는 새로운 세션의 AI 어시스턴트가 MOA 애플리케이션의 현재 코드베이스와 아키텍처(`feat/db-schema-expansion` 브랜치 기준)를 즉시 완벽하게 파악할 수 있도록 작성된 종합 기술 명세서입니다.

---

## 1. 프로젝트 개요 및 기술 스택 (Executive Summary)

* **프로젝트명**: MOA (모아) - 사용자 이동시간 기반 집결지 추천 및 공동 일정 관리 앱
* **프레임워크**: Flutter (Dart) - Android, iOS, Web 멀티플랫폼 지원
* **상태 관리**: Riverpod (`flutter_riverpod`, `StateNotifier`)
* **라우팅**: GoRouter (`go_router`, `StatefulShellRoute` 탭 바 유지 구조)
* **디자인 시스템**: Material 3, 파스텔 초록 메인 테마 (`AppColors`, `AppTheme`)
* **저장소 및 동기화 (Persistence & Sync)**:
  * **로컬 우선 (Offline-first)**: SQLite (`sqflite`, `path`)
  * **원격 백엔드**: Firebase Firestore (`cloud_firestore`)
  * **하이브리드 동기화 (Hybrid Sync)**: SQLite 캐시와 Firestore 원격 스토리지를 결합한 스마트 병합 Repository 패턴 적용

---

## 2. 디렉토리 구조 (Directory Tree)

```
lib/
 ┣ core/
 ┃ ┣ database/
 ┃ ┃ ┗ app_database.dart                 # SQLite 싱글톤, 외래키 활성화, DDL, 시드 데이터 및 동시성 락(_initFuture) 관리
 ┃ ┣ routing/
 ┃ ┃ ┗ app_router.dart                     # GoRouter 라우터 설정 (ShellRoute 탭 및 전체 화면 라우트)
 ┃ ┗ theme/
 ┃   ┣ app_colors.dart                     # 전역 파스텔 그린 브랜드 컬러 정의
 ┃   ┗ app_theme.dart                      # Material 3 Light/Dark 테마 설정
 ┣ features/
   ┣ home/
   ┃ ┗ presentation/
   ┃   ┣ screens/
   ┃   │ ┗ home_screen.dart              # 홈 화면 컨테이너
   ┃   ┗ widgets/
   ┃     ┗ my_travel_plan_section.dart     # 홈 화면 내 여행 일정 요약 및 전체보기('/travel-plan/all') 연동 위젯
   ┣ profile/
   ┃ ┗ presentation/
   ┃   ┗ profile_screen.dart               # 프로필 화면 (SQLite/Firebase 통계 연동: 완료된 여행, 즐겨찾기, 아카이브 리스트)
   ┣ settings/
   ┃ ┗ presentation/
   ┃   ┗ settings_screen.dart              # 설정 화면
   ┣ tools/
   ┃ ┗ presentation/
   ┃   ┗ tools_screen.dart                 # 도구 화면 (정산 N빵, 환율 변환 등)
   ┗ travel_plan/
     ┣ data/
     │ ┣ models/
     │ ┃ ┣ travel_plan_model.dart          # 전체 여행 계획 메타데이터 모델 (SQLite Map & JSON 변환 지원)
     │ ┃ ┗ schedule_item_model.dart        # 개별 일정 타임 블록 모델 (출발지, 목적지, 이동수단, 직렬화 지원)
     │ ┗ repositories/
     │   ┣ travel_plan_repository.dart     # 추상 Repository 인터페이스 및 LocalTravelPlanRepository (인메모리 폴백)
     │   ┣ sqlite_travel_plan_repository.dart # SQLite 기반 로컬 영구 저장소 구현체 (트랜잭션 CRUD)
     │   ┣ firebase_travel_plan_repository.dart # Firebase Firestore 원격 저장소 구현체 (컬렉션 & 서브컬렉션)
     │   ┗ sync_travel_plan_repository.dart # **SQLite + Firestore 하이브리드 스마트 동기화 구현체**
     ┗ presentation/
       ┣ providers/
       │ ┗ travel_plan_provider.dart       # Riverpod StateNotifier (일정 CRUD, 3개 겹침 검증, Side-by-side 열 분할)
       ┣ screens/
       │ ┣ travel_plan_create_screen.dart   # 새 여행계획 생성 화면 (제목, 목적지, 날짜 범위 선택, 기존 일정 불러오기)
       │ ┣ travel_plan_edit_screen.dart     # 메인 2D 타임테이블 편집 화면 (앱바, 2D 그리드, 플로팅 팔레트)
       │ ┗ all_travel_plans_screen.dart    # 전체 여행 일정 조회 페이지 (실시간 검색 및 카테고리 칩 필터)
       ┗ widgets/
         ┣ timetable_grid_view.dart        # 세로(30분 단위 48슬롯) × 가로(날짜축 스크롤) 2차원 표 그리드
         ┣ schedule_item_card.dart         # 타임테이블 일정 카드 (우측 그립 핸들, Side-by-side 분할 너비 반영)
         ┣ floating_palette_bar.dart       # 하단 반투명 팔레트바 (BackdropFilter, Drag & Drop 클론 투하)
         ┣ past_plan_import_sheet.dart     # 기존 여행 일정 불러오기 바텀시트
         ┗ schedule_detail_dialog.dart     # 일정 상세 편집 다이얼로그 (이동 카테고리 시 출발지/목적지/이동수단 폼 동적 전환)
```

---

## 3. 데이터베이스 및 Firestore 스키마 (Database & Firestore Schema)

### ① SQLite 스키마 (`AppDatabase`)
* **`travel_plans`**:
  * `travel_id` (PK, TEXT), `title` (TEXT), `start_date` (TEXT ISO8601), `end_date` (TEXT ISO8601), `destination` (TEXT), `is_favorite` (INTEGER 0/1), `is_completed` (INTEGER 0/1)
* **`schedule_items`**:
  * `id` (PK, TEXT), `travel_id` (FK -> `travel_plans.travel_id` ON DELETE CASCADE), `date` (TEXT ISO8601), `start_slot_index` (INTEGER 0~47), `duration_slots` (INTEGER), `category` (TEXT), `title` (TEXT), `location` (TEXT), `memo` (TEXT), `origin` (TEXT), `destination` (TEXT), `transport_mode` (TEXT)

### ② Firestore 스키마 (`FirebaseTravelPlanRepository`)
* 루트 컬렉션: `travel_plans` (문서 ID = `travelId`)
  * 문서 필드: `title`, `startDate`, `endDate`, `destination`, `isFavorite`, `isCompleted`, `updatedAt`
* 서브컬렉션: `travel_plans/{travelId}/schedules` (문서 ID = `itemId`)
  * 문서 필드: `date`, `startSlotIndex`, `durationSlots`, `category`, `title`, `location`, `memo`, `origin`, `destination`, `transportMode`

---

## 4. 하이브리드 동기화 메커니즘 (`SyncTravelPlanRepository`)

현재 `travelPlanRepositoryProvider`는 `SyncTravelPlanRepository`를 주입하여 작동합니다.
1. **오프라인 우선 읽기**: 사용자의 모든 요청에 대해 로컬 SQLite 캐시 데이터를 즉시 반환하여 딜레이 없는 UX 제공.
2. **원격 스마트 동기화**: `getAllTravelPlans()`나 개별 조회 시 Firestore 원격 데이터를 백그라운드에서 수집한 뒤, `travelId` 기준 최신 데이터로 로컬 캐시를 갱신하고 병합(Merge)하여 반환.
3. **원자적 쓰기**: 로컬 SQLite 선저장 후 Firestore 배치(Batch) 업로드 수행. 네트워크 오류 발생 시 로컬 캐시 우선 유지로 오프라인 안정성 보장.

---

## 5. UI/UX 및 비즈니스 로직 핵심 포인트

* **2D 타임테이블 (`TimetableGridView` & `ScheduleItemCard`)**:
  * Y축(00:00 ~ 24:00, 30분 단위 48슬롯 고정 시간축) × X축(날짜별 가로 스크롤 열).
  * **동시간대 3개 겹침 제한**: 4개 이상 겹치면 드래그 드롭을 거부하고 `SnackBar` 알림.
  * **Side-by-side 열 분할**: 겹치는 일정들의 폭을 `(columnWidth / totalColumns)`로 자동 계산하여 나란히 렌더링.
  * **우측 그립 드래그 핸들**: 카드 본문 탭(상세 편집 다이얼로그)과 우측 3줄 그립 아이콘 드래그(위치 이동) 분리.
* **하단 플로팅 팔레트 (`FloatingPaletteBar`)**:
  * `BackdropFilter` 반투명 가로바. 일정/이동/식사/직접추가 아이콘을 드래그하여 슬롯에 클론 투하.
* **이동 카테고리 전용 폼 (`ScheduleDetailDialog`)**:
  * 카테고리가 '이동'일 때 [출발지], [목적지], [이동 수단 선택 드롭다운] 폼으로 동적 전환 및 `출발지 ➔ 목적지 (이동수단)` 포맷 자동 요약.
* **전체 일정 조회 및 필터 (`AllTravelPlansScreen`)**:
  * 실시간 검색어(제목/목적지) 및 카테고리 칩 필터(`전체`, `즐겨찾기`, `예정/진행중`, `완료됨`) 지원.

---

## 6. 현재 개발 진행 상황 및 TODO

* **✅ 완료된 사항**:
  * SQLite 로컬 영구 저장소 및 Firestore 원격 저장소를 결합한 하이브리드 동기화 Repository 구축.
  * 홈 화면, 전체 일정 조회 페이지, 생성/편집 화면, 프로필 아카이브 UI 및 Riverpod 상태 연동 완료.
  * 2D 타임테이블, 3개 겹침 제약, Drag & Drop 팔레트, 이동 수단 폼 구현 완료.
* **🟡 향후 진행할 TODO**:
  1. 실시간 협업 (웹소켓 또는 Firestore Realtime Listeners 연동).
  2. Firebase 인증(Auth) 연동 및 사용자별 데이터 격리/동기화 고도화.
