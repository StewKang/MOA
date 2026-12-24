import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/home/presentation/screens/home_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/tools/presentation/currency_converter_screen.dart';
import '../../features/tools/presentation/kakao_map_test_screen.dart';
import '../../features/tools/presentation/meeting_point_route_map_screen.dart';
import '../../features/tools/presentation/meeting_point_screen.dart';
import '../../features/tools/presentation/offline_map_screen.dart';
import '../../features/tools/presentation/tools_screen.dart';
import '../../features/travel_plan/presentation/screens/all_travel_plans_screen.dart';
import '../../features/travel_plan/presentation/screens/map_place_picker_screen.dart';
import '../../features/travel_plan/presentation/screens/travel_plan_create_screen.dart';
import '../../features/travel_plan/presentation/screens/travel_plan_edit_screen.dart';
import '../../features/travel_plan/presentation/screens/join_invite_landing_screen.dart';
import '../../shared/presentation/main_scaffold.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// go_router 설정 및 라우터 프로바이더
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/home',
    debugLogDiagnostics: true,
    // moa://join?code=XXXX 딥링크(host=join)를 /join?code=XXXX 로 정규화
    redirect: (context, state) {
      final uri = state.uri;
      if (uri.host == 'join' && uri.path != '/join') {
        final code = uri.queryParameters['code'];
        return code == null ? '/home' : '/join?code=$code';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/join',
        name: 'joinByInvite',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            JoinInviteLandingScreen(code: state.uri.queryParameters['code']),
      ),
      // 앱바 우측 상단 알림 목록 (쉼 외부 전체 화면)
      GoRoute(
        path: '/notifications',
        name: 'notifications',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const NotificationsScreen(),
      ),
      // 하단 네비게이션 바가 유지되는 ShellRoute (StatefulShellRoute)
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainScaffold(navigationShell: navigationShell);
        },
        branches: [
          // Branch 0: 홈 (Home)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                name: 'home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          // Branch 1: 도구 (Tools)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/tools',
                name: 'tools',
                builder: (context, state) => const ToolsScreen(),
              ),
            ],
          ),
          // Branch 2: 설정 (Settings)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                name: 'settings',
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
          // Branch 3: 프로필 (Profile)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                name: 'profile',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),

      // 쉘 외부(전체 화면)에서 열리는 여행 계획 생성 화면
      GoRoute(
        path: '/travel-plan/create',
        name: 'createTravelPlan',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const TravelPlanCreateScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 메인 타임테이블 편집 화면
      GoRoute(
        path: '/travel-plan/edit',
        name: 'editTravelPlan',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final travelId = state.uri.queryParameters['travelId'];
          return TravelPlanEditScreen(travelId: travelId);
        },
      ),

      // 쉘 외부(전체 화면)에서 열리는 전체 여행 일정 조회 페이지
      GoRoute(
        path: '/travel-plan/all',
        name: 'allTravelPlans',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AllTravelPlansScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 카카오맵 & 대중교통 테스트 화면
      GoRoute(
        path: '/tools/kakao-map-test',
        name: 'kakaoMapTest',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const KakaoMapTestScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 중간 집결지 추천 화면
      GoRoute(
        path: '/tools/meeting-point',
        name: 'meetingPoint',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const MeetingPointScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 집결 경로 지도(확대/축소) 화면
      GoRoute(
        path: '/tools/meeting-point/map',
        name: 'meetingPointRouteMap',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const MeetingPointRouteMapScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 오프라인 지도 및 메모 화면
      GoRoute(
        path: '/tools/offline-map',
        name: 'offlineMap',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const OfflineMapScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 실시간 환율 변환기 화면
      GoRoute(
        path: '/tools/currency-converter',
        name: 'currencyConverter',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const CurrencyConverterScreen(),
      ),

      // 쉘 외부(전체 화면)에서 열리는 지도 장소 선택 전용 화면
      GoRoute(
        path: '/travel-plan/map-picker',
        name: 'mapPlacePicker',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final query = state.uri.queryParameters['query'];
          return MapPlacePickerScreen(initialQuery: query);
        },
      ),
    ],
  );
});
