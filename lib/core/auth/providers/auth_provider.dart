import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../notifications/providers/notification_service_providers.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';

@immutable
class AuthState {
  final bool isLoading;
  final String? errorMessage;
  final String? successMessage;

  const AuthState({
    this.isLoading = false,
    this.errorMessage,
    this.successMessage,
  });

  AuthState copyWith({
    bool? isLoading,
    String? errorMessage,
    String? successMessage,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      successMessage: successMessage,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final AuthService _authService;

  /// 로그아웃 직전 실행(예: 이 기기의 push 토큰 해제 — 이전 계정 알림이 계속 오지 않도록)
  final Future<void> Function()? _beforeSignOut;

  AuthNotifier(this._authService, {Future<void> Function()? beforeSignOut})
      : _beforeSignOut = beforeSignOut,
        super(const AuthState());

  /// Google / Firebase 소셜 로그인 실행
  Future<bool> signInWithGoogle() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final credential = await _authService.signInWithGoogle();
      if (credential != null) {
        state = state.copyWith(
          isLoading: false,
          successMessage: '소셜 계정 연동이 완료되었습니다.',
        );
        return true;
      } else {
        state = state.copyWith(
          isLoading: false,
          errorMessage: '로그인이 취소되었습니다.',
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '소셜 로그인 실패: ${e.toString().replaceAll('Exception: ', '')}',
      );
      return false;
    }
  }

  /// 익명 계정 연동
  Future<bool> signInAnonymously() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final credential = await _authService.signInAnonymously();
      if (credential != null) {
        state = state.copyWith(
          isLoading: false,
          successMessage: '게스트 계정으로 연결되었습니다.',
        );
        return true;
      }
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '게스트 연결 실패: $e',
      );
      return false;
    }
  }

  /// 로그아웃
  Future<void> signOut() async {
    state = state.copyWith(isLoading: true);
    try {
      await _beforeSignOut?.call();
    } catch (_) {}
    await _authService.signOut();
    state = state.copyWith(
      isLoading: false,
      successMessage: '로그아웃되었습니다.',
    );
  }
}

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService();
});

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

final currentUserProfileProvider = FutureProvider<UserModel?>((ref) async {
  final authState = ref.watch(authStateProvider);
  final user = authState.asData?.value;
  if (user == null) return null;
  return ref.watch(authServiceProvider).getUserProfile(user.uid);
});

final authNotifierProvider =
    StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final push = ref.watch(pushNotificationServiceProvider);
  return AuthNotifier(
    ref.watch(authServiceProvider),
    beforeSignOut: push.unregisterDevice,
  );
});
