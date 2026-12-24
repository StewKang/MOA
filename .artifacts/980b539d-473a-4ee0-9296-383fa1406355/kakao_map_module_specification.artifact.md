# [Gemini AI Specification] MOA 앱 - 카카오맵 및 대중교통 경로 서비스 모듈 명세서

> **문서 목적**: AI(Gemini) 모델 및 개발진이 MOA 애플리케이션의 지도(`core/map`) 및 테스트/확장 도구(`features/tools/kakao_map_test_screen`) 구현 상태와 API 연동 사양을 즉시 완벽하게 파악할 수 있도록 작성된 기술 사양서입니다.

---

## 1. 개요 및 API 키 설정 (Overview & API Key Configuration)

* **모듈 위치**: `lib/core/map/` (핵심 도메인 서비스) 및 `lib/features/tools/` (1단계 테스트 UI)
* **주입된 카카오 앱 키**: `02837d6bc7135c2b2a2cdb21dab3ea57`
  * **Android Manifest**: `android/app/src/main/AndroidManifest.xml` 내 `<meta-data android:name="com.kakao.sdk.AppKey" android:value="02837d6bc7135c2b2a2cdb21dab3ea57" />`
  * **Dart Environment**: `KakaoSearchService` 내 `defaultValue` 기본값으로 설정되어 별도 `--dart-define` 없이 자동 로드.

---

## 2. 디렉토리 구조 (Directory Structure)

```
lib/
 ┣ core/
 ┃ ┗ map/
 ┃   ┣ models/
 ┃   ┃ ┣ place_candidate.dart             # 장소 검색 결과 및 지도 마커 후보 모델
 ┃   ┃ ┗ transit_route_summary.dart        # 대중교통 경로 요약 결과 모델
 ┃   ┣ services/
 ┃   ┃ ┣ kakao_search_service.dart         # 카카오 REST API 키워드 및 주소 검색 서비스
 ┃   ┃ ┗ transit_route_service.dart        # 대중교통 경로 계산 서비스 (API 연동 슬롯 + Haversine 폴백 알고리즘)
 ┃   ┗ providers/
 ┃     ┗ kakao_map_provider.dart           # Riverpod StateNotifier (검색어, 검색 결과, 출발/도착/후보지 선택, 경로 연산)
 ┗ features/
   ┗ tools/
     ┗ presentation/
       ┣ tools_screen.dart                 # 도구 탭 (1단계 카카오맵 & 대중교통 테스트 진입 카드 포함)
       ┗ kakao_map_test_screen.dart        # 카카오맵 테스트 화면 (키 상태, 검색, 지점 선택, 경로 요약, JSON 페이로드 프리뷰)
```

---

## 3. 핵심 도메인 모델 및 서비스 사양 (Data Models & Services)

### ① `PlaceCandidate` (`place_candidate.dart`)
* 장소 검색 결과 및 지점 마커 데이터 구조.
* **주요 필드**: `id`, `placeName`, `categoryName`, `addressName`, `roadAddressName`, `latitude` (y), `longitude` (x), `placeUrl`, `phone`.
* **`displayLocation`**: 도로명 주소 또는 지번 주소 자동 선택 반환.

### ② `TransitRouteSummary` (`transit_route_summary.dart`)
* 대중교통 경로 연산 결과 요약 데이터 구조.
* **주요 필드**: `origin` (출발지), `destination` (도착지), `totalDistanceMeters`, `totalDurationMinutes`, `estimatedFare`, `transferCount`, `primaryMode`, `isFallback`.
* **포맷터**: `formattedDistance` (예: `12.5 km` / `850 m`), `formattedDuration` (예: `1시간 20분` / `35분`).

### ③ `KakaoSearchService` (`kakao_search_service.dart`)
* 카카오 로컬 REST API 호스트: `https://dapi.kakao.com/v2/local/search/`
* **`searchKeyword(query)`**: 키워드 장소 검색 (`keyword.json`, Header: `Authorization: KakaoAK $restApiKey`)
* **`searchAddress(address)`**: 도로명/지번 주소 검색 (`address.json`)

### ④ `KakaoTransitRouteService` (`transit_route_service.dart`)
* 추상 인터페이스 `TransitRouteService` 구현체.
* **원격 API 연동 슬롯**: 외부 대중교통 API (Kakao Mobility 또는 ODaSay API) 연동 슬롯 마련.
* **Haversine 대중교통 폴백 알고리즘 (`_calculateFallbackRoute`)**:
  * 두 좌표 간 구면 **Haversine 공식**으로 지구 표면 직선거리 산출.
  * 도심 대중교통 굴곡률 보정치 (직선거리 × 1.35배) 적용.
  * 대중교통 평균 이동속도(22km/h) 및 환승/대기 기본시간(6분) 반영 소요시간 산출.
  * 거리 단계별 추정 요금 (기본 1,400원 + 10km 초과 시 5km당 100원) 및 환승 횟수 추정 계산.
  * 결과 모델에 `isFallback: true` 및 `primaryMode: "대중교통 (예상)"` 표기.

---

## 4. UI/UX 및 테스트 기능 사양 (`KakaoMapTestScreen`)

1. **상단 API 키 상태 배너**:
   - `KAKAO_NATIVE_APP_KEY` 및 `KAKAO_REST_API_KEY` 주입 상태 표시 (`OK` 상태 동적 감지).
2. **장소 검색 및 지점 선택**:
   - 실시간 장소 검색어 입력 ➔ 검색 결과 타일에서 **[출발지 지정]**, **[도착지 지정]**, **[후보지 추가]** 액션 버튼 제공.
3. **선택 지점 카드**:
   - 선택된 출발지, 도착지, 다중 후보 지점 목록을 시각적으로 나란히 표시.
4. **대중교통 예상 경로 연산 결과**:
   - `[대중교통 예상 경로/시간 연산]` 버튼 탭 시 예상 소요시간, 이동거리, 요금, 환승 횟수를 카드 메트릭으로 시각화.
5. **JSON 페이로드 구조 프리뷰**:
   - 향후 `travel_plan` 세부 일정(이동 카테고리) 등록 또는 팀원 간 **이동시간 기반 중간 집결지 추천 알고리즘** 입력값으로 넘길 JSON 페이로드 구조를 모니터링할 수 있는 코드 뷰어 제공.

---

## 5. 진행 현황 및 향후 단계 (Status & Next Steps)

* **✅ 1단계 완료**:
  * 카카오 REST API 및 네이티브 앱키 주입 완료.
  * `core/map` 도메인 서비스(장소 검색, 대중교통 폴백 연산, Riverpod 프로바이더) 구현 완료.
  * 1단계 테스트 화면 구현 및 라우트 연결 완료 (`/tools/kakao-map-test`).
* **🟡 향후 단계 (Next Steps)**:
  * **2단계**: `travel_plan` 세부 일정 편집 화면에서 이동 카테고리 선택 시 출발지/목적지 장소 검색 및 자동 소요시간 연동.
  * **3단계**: 팀원 다수 출발지 기반 **이동시간 최소화 최적 중간 집결지 산정 알고리즘** 구현 및 지도 연동.
