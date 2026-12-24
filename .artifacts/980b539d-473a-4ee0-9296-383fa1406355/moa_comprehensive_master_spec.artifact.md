# [Gemini AI Master Specification] MOA 앱 - 하이브리드 아키텍처, 오프라인 지도 및 개발 현황 종합 명세서

> **문서 대상**: 다른 Gemini AI 모델 또는 새로운 세션의 AI 어시스턴트가 MOA 애플리케이션의 전체 아키텍처, SQLite-Firebase 하이브리드 동기화, `flutter_map` 기반 오프라인 지도 및 장소 메모 관리 기능을 완벽하게 파악할 수 있도록 작성된 최신 종합 마스터 명세서입니다.

---

## 1. 프로젝트 개요 및 기술 스택 (Executive Summary)

* **프로젝트명**: MOA (모아) - 사용자 이동시간 기반 집결지 추천 및 공동 일정 관리 앱
* **프레임워크**: Flutter (Dart) - Android, iOS, Web 멀티플랫폼 지원
* **상태 관리**: Riverpod (`flutter_riverpod`, `StateNotifier`)
* **라우팅**: GoRouter (`go_router`, `StatefulShellRoute` 기반 하단 탭 내비게이션 유지)
* **디자인 시스템**: Material 3, 파스텔 초록 메인 테마 (`AppColors`, `AppTheme`)
* **핵심 패키지**:
  * **로컬 영구 저장소**: SQLite (`sqflite`, `path`) + 동시성 락(`_initFuture`)
  * **원격 백엔드**: Firebase Firestore (`cloud_firestore`, `firebase_auth`)
  * **지도 및 오프라인 시각화**: `flutter_map` (^7.0.2), `latlong2` (^0.9.1)
  * **하이브리드 동기화**: `SyncTravelPlanRepository` (로컬 캐시 선반영 + 원격 스마트 병합)

---

## 2. 디렉토리 구조 (Directory Structure)

```
lib/
 ┣ core/
 ┃ ┣ database/
 ┃   ┗ app_database.dart                 # SQLite 싱글톤, 외래키 활성화, DDL, 시드 데이터 및 락 관리
 ┃ ┣ routing/
 ┃   ┗ app_router.dart                     # GoRouter 라우팅 설정 (ShellRoute 탭 및 전체 화면 라우트)
 ┃ ┣ theme/
 ┃   ┣ app_colors.dart                     # 전역 파스텔 그린 브랜드 컬러 정의
 ┃   ┗ app_theme.dart                      # Material 3 Light/Dark 테마 설정
 ┃ ┗ map/
   ...                                     # 카카오 검색, 대중교통 폴백 및 뷰포트 위젯
 ┣ features/
   ┣ home/
   │ ┗ presentation/
   │   ┣ screens/
   │   │ ┗ home_screen.dart              # 홈 화면 컨테이너
   │   ┗ widgets/
   │     ┗ my_travel_plan_section.dart     # 홈 화면 내 여행 일정 요약 및 전체보기 연동 위젯
   ┣ profile/
   │ ┗ presentation/
   │   ┗ profile_screen.dart               # 프로필 화면 (SQLite/Firebase 통계 연동 및 아카이브 리스트)
   ┣ settings/
   │ ┗ presentation/
   │   ┗ settings_screen.dart              # 설정 화면
   ┣ tools/
   │ ┗ presentation/
   │   ┣ tools_screen.dart                 # 도구 화면 (오프라인 지도 및 카카오맵 테스트 진입 카드 포함)
   │   ┗ offline_map_screen.dart           # **오프라인 지도 및 장소 리스트 화면 (flutter_map 기반 마커 표시 및 메모 수정)**
   ┗ travel_plan/
     ┣ data/
     │ ┣ models/
     │ ┃ ┣ travel_plan_model.dart          # 전체 여행 계획 메타데이터 모델 (SQLite/JSON 변환)
     │ ┗ schedule_item_model.dart        # 개별 일정 타임 블록 모델 (출발지, 목적지, 이동수단 포함)
     │ ┗ repositories/
     │   ┣ travel_plan_repository.dart     # 추상 인터페이스 및 LocalTravelPlanRepository
     │   ┣ sqlite_travel_plan_repository.dart # SQLite 로컬 영구 저장소 구현체 (트랜잭션 CRUD)
     │   ┣ firebase_travel_plan_repository.dart # Firebase Firestore 원격 저장소 구현체
     │   ┗ sync_travel_plan_repository.dart # **SQLite + Firestore 하이브리드 스마트 동기화 구현체**
     ┗ presentation/
       ┣ providers/
       │ ┗ travel_plan_provider.dart       # Riverpod StateNotifier (일정 CRUD, 3개 겹침 검증, Side-by-side 열 분할)
       ┣ screens/
       │ ┣ travel_plan_create_screen.dart   # 새 여행계획 생성 화면 (날짜 선택, 기존 일정 불러오기)
       │ ┣ travel_plan_edit_screen.dart     # 메인 2D 타임테이블 편집 화면 (앱바, 2D 그리드, 플로팅 팔레트)
       │ ┗ all_travel_plans_screen.dart    # 전체 여행 일정 조회 페이지 (실시간 검색 및 칩 필터)
       ┗ widgets/
         ┣ timetable_grid_view.dart        # 세로(30분 단위 48슬롯) × 가로(날짜축 스크롤) 2차원 표 그리드
         ┣ schedule_item_card.dart         # 타임테이블 일정 카드 (우측 그립 핸들, Side-by-side 분할)
         ┣ floating_palette_bar.dart       # 하단 반투명 팔레트바 (BackdropFilter, Drag & Drop 클론 투하)
         ┣ past_plan_import_sheet.dart     # 기존 일정 불러오기 바텀시트
         ┗ schedule_detail_dialog.dart     # 일정 상세 편집 다이얼로그 (이동 카테고리 시 출발지/목적지/이동수단 폼 동적 전환)
```

---

## 3. 데이터베이스 및 스키마 사양 (Database & Firestore Schema)

### ① SQLite 스키마 (`AppDatabase`)
* **`travel_plans`**:
  * `travel_id` (PK, TEXT), `title` (TEXT), `start_date` (TEXT ISO8601), `end_date` (TEXT ISO8601), `destination` (TEXT), `is_favorite` (INTEGER 0/1), `is_completed` (INTEGER 0/1)
* **`schedule_items`**:
  * `id` (PK, TEXT), `travel_id` (FOREIGN KEY -> `travel_plans.travel_id` ON DELETE CASCADE), `date` (TEXT ISO8601), `start_slot_index` (INTEGER 0~47), `duration_slots` (INTEGER), `category` (TEXT), `title` (TEXT), `location` (TEXT), `memo` (TEXT), `origin` (TEXT), `destination` (TEXT), `transport_mode` (TEXT)

### ② Firestore 스키마 (`FirebaseTravelPlanRepository`)
* 루트 컬렉션: `travel_plans` (문서 ID = `travelId`)
* 서브컬렉션: `travel_plans/{travelId}/schedules` (문서 ID = `itemId`)

---

## 4. 핵심 기능 모듈 및 흐름 (Core Features & Workflows)

1. **오프라인 우선 하이브리드 동기화 (`SyncTravelPlanRepository`)**:
   * 로컬 SQLite 캐시를 우선 조회하여 오프라인 환경에서도 즉시 렌더링.
   * 백그라운드/온라인 상태 시 Firestore 원격 데이터와 `travelId` 기준으로 스마트 병합(Merge) 및 동기화 수행.
2. **여행 일정 2D 타임테이블 & 모달 편집**:
   * 30분 단위 슬롯(48슬롯) × 날짜별 가로 스크롤 열.
   * 동시간대 최대 3개 겹침 제한 및 Side-by-side 열 분할 렌더링.
   * 하단 플로팅 팔레트 (`FloatingPaletteBar`) Drag & Drop 및 이동 카테고리 전용 폼(출발지, 목적지, 이동수단).
3. **오프라인 지도 및 장소 메모 관리 (`OfflineMapScreen`)**:
   * `flutter_map` & `latlong2` 패키지를 활용한 인터랙티브 오프라인 지도 렌더링.
   * 슬라이딩 사이드 리스트를 통해 저장된 여행 일정 및 장소 마커를 지도상에 시각화.
   * 장소별 제목 및 상세 메모를 즉시 수정하고 로컬/원격 저장소에 반영할 수 있는 편집 기능 제공.

---

## 5. 향후 작업 로드맵 (TODO)
1. **실시간 협업 (Real-time Collaboration)**: Firestore 실시간 리스너(Snapshot Listeners) 또는 웹소켓을 통한 공동 일정 실시간 동기화 고도화.
2. **인증 연동 (Firebase Auth)**: 로그인 연동 및 사용자별 데이터 격리 저장.
