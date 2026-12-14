/**
 * MOA - 공유 일정 저장 push 알림
 *
 * 앱이 travel_plans/{travelId}/events/{eventId} 문서를 만들면(편집 화면의 "완료" 1회당 1건)
 * 해당 여행의 다른 구성원 기기로 FCM push 를 보낸다.
 *
 * - 수신 대상: plan.memberIds 에서 행위자(actorId)를 뺀 구성원 (이벤트 문서의 memberIds 는 신뢰하지 않고 plan 문서를 다시 읽는다)
 * - 수신 기기: users/{uid}/devices/{token} 중 pushEnabled == true 인 기기만
 *   (앱의 "실시간 일정 알림" 스위치를 끄거나 OS 알림 권한이 꺼져 있으면 pushEnabled=false → push 미발송)
 * - 인앱 알림 목록은 이 함수와 무관하게 events 문서를 앱이 직접 읽어 표시한다.
 */
const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { logger } = require('firebase-functions');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

initializeApp();

// ⚠️ Firestore 데이터베이스 위치와 같은 리전이어야 한다. (Firebase 콘솔 > Firestore > 데이터 > 위치)
//   서울: 'asia-northeast3', 미국 멀티리전(nam5): 'us-central1' ...
const REGION = 'asia-northeast3';

const INVALID_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/invalid-argument',
]);

function buildBody(event) {
  const parts = [];
  if (event.added > 0) parts.push(`추가 ${event.added}`);
  if (event.updated > 0) parts.push(`수정 ${event.updated}`);
  if (event.removed > 0) parts.push(`삭제 ${event.removed}`);
  const detail = parts.length ? ` (${parts.join(' · ')})` : '';
  return `${event.actorName || '동행자'}님이 일정을 저장했습니다${detail}`;
}

exports.onScheduleSavedEvent = onDocumentCreated(
  { document: 'travel_plans/{travelId}/events/{eventId}', region: REGION },
  async (event) => {
    const doc = event.data ? event.data.data() : null;
    if (!doc || doc.type !== 'schedule_saved') return;

    const { travelId, eventId } = event.params;
    const db = getFirestore();

    const planSnap = await db.doc(`travel_plans/${travelId}`).get();
    if (!planSnap.exists) return;
    const plan = planSnap.data();
    const memberIds = Array.isArray(plan.memberIds) ? plan.memberIds : [];

    // 행위자가 실제 구성원인지 확인 (이벤트 위조 방지)
    if (!doc.actorId || !memberIds.includes(doc.actorId)) {
      logger.warn('actor is not a member, skip', { travelId, eventId });
      return;
    }

    const recipients = memberIds.filter((uid) => uid !== doc.actorId);
    if (recipients.length === 0) return;

    // pushEnabled 인 기기 토큰 수집
    const targets = []; // { token, ref }
    await Promise.all(
      recipients.map(async (uid) => {
        const devices = await db
          .collection(`users/${uid}/devices`)
          .where('pushEnabled', '==', true)
          .get();
        devices.forEach((d) => {
          const token = d.get('token') || d.id;
          if (token) targets.push({ token, ref: d.ref });
        });
      })
    );
    if (targets.length === 0) {
      logger.info('no push-enabled devices', { travelId, eventId });
      return;
    }

    const notification = {
      title: doc.travelTitle || plan.title || '여행 일정',
      body: buildBody(doc),
    };
    const data = { type: 'schedule_saved', travelId, eventId };

    const staleRefs = [];
    for (let i = 0; i < targets.length; i += 500) {
      const chunk = targets.slice(i, i + 500);
      const res = await getMessaging().sendEachForMulticast({
        tokens: chunk.map((t) => t.token),
        notification,
        data,
        android: { priority: 'high' },
      });
      res.responses.forEach((r, idx) => {
        if (!r.success && r.error && INVALID_TOKEN_CODES.has(r.error.code)) {
          staleRefs.push(chunk[idx].ref);
        }
      });
      logger.info('push sent', {
        travelId,
        eventId,
        success: res.successCount,
        failure: res.failureCount,
      });
    }

    // 만료/해제된 토큰 정리
    await Promise.all(staleRefs.map((ref) => ref.delete().catch(() => {})));
  }
);
