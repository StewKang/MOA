# [Gemini AI Master Specification v3] MOA 앱 - 최종 종합 기술 사양서 및 모듈 연동 명세

> **문서 목적**: 본 문서는 MOA 애플리케이션의 현재까지의 모든 개발 진행 상황(7개 ERD 테이블 스키마, SQLite-Firebase 하이브리드 동기화, Firebase 소셜 로그인, 카카오맵 및 오프라인 지도, 이동수단별 1분 단위 소요시간 연산, 중간 집결지 최적화 알고리즘, 실시간 환율 변환기, 홈 화면 캐러셀 배너, 설정 다크 모드)을 완벽하게 집대성한 제3판 마스터 기술 사양서입니다. 새로운 Gemini 에이전트가 이 문서를 통해 전체 시스템 구조를 즉시 파악하고 개발을 이어갈 수 있습니다.

---

## 1. 프로젝트 개요 및 기술 스택 (Executive Summary & Tech Stack)

* **애플리케이션명**: MOA (모아) - 사용자 이동시간 기반 집결지 추천 및 공동 일정 관리 멀티플랫폼 앱
* **프레임워크**: Flutter (Dart) — Android / iOS / Web
* **상태 관리**: Riverpod (`flutter_riverpod`, `StateNotifier`)
* **라우팅**: GoRouter (`go_router`, `StatefulShellRoute` 기반 하단 탭 내비게이션 및 전체 화면 라우트)
* **디자인 시스템**: Material 3, 파스텔 초록 메인 테마 (`AppColors`, `AppTheme`), 라이트/다크 모드 전역 지원 (`themeModeProvider`)
* **핵심 저장소 및 동기화 (Persistence & Sync)**:
  * **로컬 우선 (Offline-first)**: SQLite (`sqflite`, `path`) — 동시성 락킹(`_initFuture`) 적용
  * **원격 백엔드**: Firebase Firestore (`cloud_firestore`, `firebase_auth`)
  * **하이브리드 스마트 동기화**: `SyncTravelPlanRepository` (로컬 캐시 선반영 + 원격 양방향 병합)
* **외부 API 및 알고리즘 모듈**:
  * **카카오 로컬 REST API**: `KakaoSearchService` (장소/주소/집결지 후보 검색)
  * **이동수단별 경로 산출**: `KakaoTransitRouteService` (지하철, 버스, 자동차, 도보, 기타 5종 1분 단위 소요시간/거리 연산)
  * **중간 집결지 최적화 알고리즘**: `lib/core/algorithm/meeting_point/`
  * **실시간 환율 변환기**: `CurrencyService` (Frankfurter & Open ER API + 오프라인 인메모리 캐시)
  * **오프라인 맵**: `flutter_map` (^7.0.2), `latlong2` (^0.9.1) (`OfflineMapScreen`)

---

## 2. 전체 디렉토리 구조 (Directory Tree)

```
lib/
 ┣ core/
   ┣ auth/
   │ ┣ models/
   │ ┃ ┗ user_model.dart                   # ERD users 테이블 규격 기반 사용자 모델
   │ ┣ services/
   │   ┗ auth_service.dart                 # Firebase Auth 소셜 로그인 및 SQLite/Firestore 유저 동기화
   │ ┗ providers/
   │   ┗ auth_provider.dart                # 인증 상태 스트림 및 인증 상태 관리자
   ┣ currency/
   │ ┣ services/
   │   ┗ currency_service.dart             # 실시간 환율 API (Frankfurter / Open ER) 및 인메모리 캐시
   │ ┗ providers/
   │   ┗ currency_provider.dart            # 환율 변환 상태 및 통화 계산 프로바이더
   ┣ database/
   │ ┗ app_database.dart                   # SQLite 싱글톤, 7개 ERD 테이블 DDL 및 v4 마이그레이션 관리
   ┣ routing/
   │ ┗ app_router.dart                     # GoRouter 라우팅 설정 (쉘 탭 및 전체 화면 라우트)
   ┣ theme/
   │ ┣ app_colors.dart                     # 전역 파스텔 그린 브랜드 컬러
   │ ┣ app_theme.dart                      # Material 3 Light/Dark 테마 설정
   │ ┗ theme_provider.dart                 # 다크 모드 / 시스템 테마 전역 프로바이더
   ┣ map/
     ┣ models/
     │ ┣ place_candidate.dart              # 장소 후보 모델
     │ ┗ transit_route_summary.dart         # 대중교통 경로 요약 모델
     ┣ services/
     │ ┣ kakao_search_service.dart          # 카카오 REST API (장소/주소/집결지 후보 검색)
     │ ┗ transit_route_service.dart         # 이동수단 5종 소요시간/거리 산출 서비스
     ┣ providers/
     │ ┗ kakao_map_provider.dart            # 지도 및 장소 검색 상태 프로바이더
     ┗ widgets/
       ┗ kakao_map_view_widget.dart         # 타임아웃 없는 하이브리드 지도 뷰포트 (그리드+타일, 마커, 폴리라인)
 ┣ core/
   ┗ algorithm/
     ┗ meeting_point/                      # **중간 집결지 산정 알고리즘 모듈**
       ┣ meeting_point_calculator.dart     # 최적 집결지 산정 인터페이스 및 DefaultMeetingPointCalculator 구현체
       ┣ meeting_point_model.dart          # DeparturePoint, RecommendedMeetingPoint, ParticipantRouteResult DTO
       ┗ meeting_point_provider.dart       # Riverpod StateNotifier (참여자별 출발지/이동수단 관리 및 최적 집결지 계산)
 ┣ features/
   ┣ home/                                 # 홈 화면 (`HomeScreen`, 이미지 슬라이더 배너 `HomeBannerSlider`, 일정 섹션)
   ┣ profile/                              # 프로필 화면 (`ProfileScreen` - Google 소셜 계정 연동, 통계, 아카이브)
   ┣ settings/                             # 설정 화면 (`SettingsScreen` - 다크 모드 토글 스위치)
   ┣ tools/                                # 도구 탭 (`ToolsScreen` - 중간 집결지, 환율 변환기, 오프라인 지도)
     ┗ presentation/
       ┣ meeting_point_screen.dart         # 다중 참여자 출발지 입력 및 최적 집결지 추천 결과 시각화 화면
       ┣ currency_converter_screen.dart    # 실시간 환율 변환기 화면 (국가별 국기, 양방향 스왑, 프리셋, 다중 비교)
       ┗ offline_map_screen.dart           # `flutter_map` 기반 오프라인 지도 및 장소 메모 관리 화면
   ┗ travel_plan/                          # 여행 계획 및 2D 타임테이블 편집 기능
     ┣ data/
     │ ┣ models/                           # TravelPlanModel, ScheduleItemModel (출발지, 목적지, 이동수단 5종, 1분 단위 소요시간)
     │ ┗ repositories/                     # Sqlite, Firebase, SyncTravelPlanRepository (하이브리드 스마트 병합)
     ┗ presentation/
       ┣ providers/                        # travelPlanProvider (일정 CRUD, 3개 동시간대 겹침 검증, Side-by-side 분할)
       ┣ screens/                          # TravelPlanCreateScreen, TravelPlanEditScreen, AllTravelPlansScreen, MapPlacePickerScreen
       ┗ widgets/                          # TimetableGridView, ScheduleItemCard, FloatingPaletteBar, ScheduleDetailDialog
```

---

## 3. 데이터베이스 및 ERD 스키마 규격 (7개 테이블)

보고서 ERD 정의에 기반하여 SQLite 로컬 DB(`AppDatabase`)와 Firestore 원격 구조가 다음 **7개 테이블**로 완전 동기화되어 있습니다. 외래키 제약조건(`ON DELETE CASCADE`)이 적용되어 상위 여행 계획 삭제 시 하위 일정, 정산, 준비물, 메모 등이 자동 정리됩니다.

1. **`users`**: 사용자 계정 정보 (`user_id`, `email`, `nickname`, `profile_image_url`, `created_at`)
2. **`travel_plans`**: 여행 계획 메타데이터 (`travel_id`, `title`, `start_date`, `end_date`, `destination`, `is_favorite`, `is_completed`, `owner_id`, `invite_code`, `updated_at`)
3. **`travel_members`**: 여행 동행자 멤버 관계 (`plan_id`, `user_id`, `role`, `joined_at`, 복합 PK + CASCADE)
4. **`schedule_items`**: 개별 일정 타임 블록 (`id`, `travel_id`, `date`, `start_slot_index`, `duration_slots`, `category`, `title`, `location`, `latitude`, `longitude`, `memo`, `origin`, `destination`, `transport_mode`, `estimated_duration_minutes`, `estimated_distance_meters`, CASCADE)
5. **`expenses`**: 정산 및 N빵 내역 (`expense_id`, `plan_id`, `payer_id`, `amount`, `title`, `category`, `split_members`, `is_settled`, `expense_date`, CASCADE)
6. **`checklists`**: 준비물 체크리스트 (`item_id`, `plan_id`, `item_name`, `category`, `is_checked`, `assigned_user_id`, CASCADE)
7. **`memos`**: 오프라인 지도 & 장소 메모 (`memo_id`, `plan_id`, `title`, `content`, `latitude`, `longitude`, `updated_at`, CASCADE)

---

## 4. 외부 API 및 핵심 서비스 명세

1. **카카오 로컬 REST API (`KakaoSearchService`)**:
   - 키워드 및 주소 장소 검색 (`https://dapi.kakao.com/v2/local/search/keyword.json`)
   - 집결지 후보 자동 수집 (`searchMeetingPointCandidates`)
2. **이동수단별 경로 산출 서비스 (`KakaoTransitRouteService`)**:
   - 5대 이동수단(`지하철`, `버스`, `자동차`, `도보`, `기타`)별 도심 평균 속도와 굴곡률을 반영한 1분 단위 예상 소요시간 산출.
3. **실시간 환율 변환 서비스 (`CurrencyService`)**:
   - Frankfurter API 및 Open ER API 연동, 인메모리 캐싱 및 내장 기본 환율 표 폴백 보장.
4. **Firebase 소셜 인증 서비스 (`AuthService`)**:
   - Google 로그인 및 익명 로그인 지원, 로그인 성공 시 SQLite `users` 테이블 및 Firestore `users/{userId}` 문서 자동 동기화(Upsert).
