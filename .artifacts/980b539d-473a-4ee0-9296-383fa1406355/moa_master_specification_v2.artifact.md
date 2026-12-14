# [Gemini AI Master Specification v2] MOA 앱 - 종합 기술 사양서 및 모듈 연동 명세

> **문서 목적**: 본 문서는 MOA 애플리케이션의 최신 개발 상태(7개 ERD 테이블 스키마, SQLite-Firebase 하이브리드 동기화, 카카오맵 & 오프라인 지도, 이동수단별 소요시간 연산, 그리고 최근 통합된 **'이동시간 기반 중간 집결지 산정 알고리즘 모듈'**)를 완벽히 집대성한 제2판 마스터 기술 사양서입니다. 새로운 Gemini 에이전트가 이 문서를 통해 전체 시스템 구조를 즉시 파악하고 개발을 이어갈 수 있습니다.

---

## 1. 아키텍처 및 핵심 기술 스택 (Architecture & Tech Stack)

* **애플리케이션명**: MOA (모아)
* **프레임워크**: Flutter (Dart) — Android / iOS / Web 멀티플랫폼
* **상태 관리**: Riverpod (`flutter_riverpod`, `StateNotifier`)
* **라우팅**: GoRouter (`go_router`, `StatefulShellRoute` 기반 하단 탭 내비게이션 및 전체 화면 라우트)
* **데이터 영구 저장소 및 동기화**:
  * **로컬 우선 (Offline-first)**: SQLite (`sqflite`, `path`) — 동시성 락(`_initFuture`) 적용
  * **원격 백엔드**: Firebase Firestore (`cloud_firestore`, `firebase_auth`)
  * **하이브리드 스마트 동기화**: `SyncTravelPlanRepository` (로컬 캐시 즉시 반응 + 원격 양방향 병합)
* **지도 및 위치 도구**:
  * **카카오 로컬 REST API**: `KakaoSearchService` (장소/주소/집결지 후보 검색)
  * **이동수단별 경로 산출**: `KakaoTransitRouteService` (지하철, 버스, 자동차, 도보, 기타 5종 1분 단위 소요시간/거리 연산)
  * **오프라인 맵**: `flutter_map` (^7.0.2), `latlong2` (^0.9.1) (`OfflineMapScreen`)
  * **중간 집결지 최적화 모듈**: `lib/core/algorithm/meeting_point/`

---

## 2. 전체 디렉토리 구조 (Directory Tree)

```
lib/
 ┣ core/
 ┃ ┣ database/
 ┃   ┗ app_database.dart                 # SQLite 싱글톤, 7개 ERD 테이블 DDL 및 v4 마이그레이션 관리
 ┃ ┣ routing/
 ┃   ┗ app_router.dart                     # GoRouter 라우팅 설정 (쉘 탭 및 전체 화면 라우트)
 ┃ ┣ theme/
 ┃   ┣ app_colors.dart                     # 전역 파스텔 그린 브랜드 컬러
 ┃   ┗ app_theme.dart                      # Material 3 테마 설정
 ┃ ┣ map/
 ┃   ┣ models/
 ┃   │ ┣ place_candidate.dart             # 장소 후보 모델
 ┃   │ ┗ transit_route_summary.dart        # 대중교통 경로 요약 모델
 ┃   ┣ services/
 ┃   │ ┣ kakao_search_service.dart         # 카카오 REST API (장소/주소/집결지 후보 검색)
 ┃   │ ┗ transit_route_service.dart        # 이동수단 5종 소요시간/거리 산출 서비스
 ┃   ┣ providers/
 ┃   │ ┗ kakao_map_provider.dart           # 지도 및 장소 검색 상태 프로바이더
 ┃   ┗ widgets/
 ┃     ┗ kakao_map_view_widget.dart        # 타임아웃 없는 하이브리드 지도 뷰포트 (그리드+타일, 마커, 폴리라인)
 ┃ ┗ algorithm/
 ┃   ┗ meeting_point/                      # **중간 집결지 산정 알고리즘 모듈**
 ┃     ┣ meeting_point_calculator.dart     # 최적 집결지 산정 인터페이스 및 DefaultMeetingPointCalculator 구현체
 ┃     ┣ meeting_point_model.dart          # DeparturePoint, RecommendedMeetingPoint, ParticipantRouteResult DTO
 ┃     ┗ meeting_point_provider.dart       # Riverpod StateNotifier (참여자별 출발지/이동수단 관리 및 최적 집결지 계산)
 ┣ features/
   ┣ home/                                 # 홈 화면 및 내 여행 일정 섹션 (`MyTravelPlanSection`)
   ┣ profile/                              # 프로필 화면 (통계 및 아카이브)
   ┣ settings/                             # 설정 화면
   ┣ tools/                                # 도구 탭 (`ToolsScreen`)
   │ ┣ presentation/
   │   ┣ kakao_map_test_screen.dart        # 카카오맵 & 대중교통 테스트 화면
   │   ┣ offline_map_screen.dart           # `flutter_map` 기반 오프라인 지도 및 장소 메모 관리 화면
   │   ┗ meeting_point_screen.dart         # 다중 참여자 출발지 입력 및 최적 집결지 추천 결과 시각화 화면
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

## 4. 핵심 기능 모듈 및 하이브리드 동기화 흐름

1. **오프라인 우선 하이브리드 동기화 (`SyncTravelPlanRepository`)**:
   - 오프라인 상태에서도 로컬 SQLite 캐시를 통해 즉시 읽기/쓰기가 가능하여 지연 없는 UI를 제공합니다.
   - 온라인 연결 시 원격 Firestore 데이터와 `travelId` 기준으로 스마트 병합(Merge) 및 백그라운드 동기화를 수행합니다.
2. **이동수단별 소요시간 산출 및 '이 시간 적용' UX**:
   - 5대 이동수단(`지하철`, `버스`, `자동차`, `도보`, `기타`)별 도심 평균 속도와 보정치를 반영한 1분 단위 예상 소요시간 계산.
   - `ScheduleDetailDialog`에서 추천 소요시간 배지를 확인한 후 사용자가 **[이 시간 적용]**을 누르면 타임테이블 슬롯 길이(`durationSlots`)에 반영됩니다.
3. **중간 집결지 산정 알고리즘 모듈 (`meeting_point`)**:
   - 여러 참여자의 출발지와 이동수단을 입력받아 가중치(평균/최장 시간) 기반 최적의 중간 집결지 후보를 산출하고 지도와 연동해 시각화합니다.
4. **타임아웃 없는 지도 뷰포트 (`KakaoMapViewWidget`)**:
   - 네트워크 지연이나 에뮬레이터 DNS 문제로 외부 타일 로드가 늦어지거나 실패하더라도 로컬 그리드 캔버스가 즉시 렌더링되도록 하이브리드 방식으로 설계되어 멈춤 현상이 없습니다.
