// firestore.rules 검증 — `npm run test:rules` (Firestore 에뮬레이터 필요, Java 11+)
import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from '@firebase/rules-unit-testing'
import { readFileSync } from 'node:fs'
import { arrayUnion, deleteDoc, doc, getDoc, increment, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'

let env: RulesTestEnvironment
/** 웹 saveBeans·앱 FirestoreSync.webShape가 쓰는 원두 문서 모양 */
const bean = (id: string, over: Record<string, unknown> = {}) => ({ id, name: 'x', roaster: '', country: '', region: '', farm: '', altitude: '', variety: '', process: '',
  roastLevel: '', url: '', memo: '', cupNotes: ['꽃향'], isBlend: false, updatedAt: '2026-12-03T00:00:00.000Z', createdAt: '2026-12-03T00:00:00.000Z',
  brews: [{ uuid: 'R1', date: '2026-12-03T00:00:00.000Z', method: 'V60', isIced: true, doseGrams: 20, waterGrams: 180, iceGrams: 120, waterTempC: 94, grind: '', time: '2:15',
    notes: '', variant: '', isFavorite: true, rating: 0, steps: [{ atSeconds: 0, grams: 50, note: '' }], updatedAt: '2026-12-03T00:00:00.000Z' }], ...over })
const as = (uid: string, email: string) => env.authenticatedContext(uid, { email, email_verified: true }).firestore()

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-beanmuwiki',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8080 },
  })
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore()
    await setDoc(doc(db, 'allowlist/friend@gmail.com'), {})
    await setDoc(doc(db, 'members/admin/beans/b1'), bean('b1'))
  })
})
afterAll(() => env.cleanup())

describe('firestore.rules', () => {
  const admin = () => as('admin', 'gkh30878@gmail.com')
  const friend = () => as('friend', 'friend@gmail.com')
  const stranger = () => as('stranger', 'stranger@gmail.com')

  it('invited users read everyone, strangers read nothing', async () => {
    await assertSucceeds(getDoc(doc(friend(), 'members/admin/beans/b1')))
    await assertFails(getDoc(doc(stranger(), 'members/admin/beans/b1')))
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'members/admin/beans/b1')))
  })
  it('writes only to own subtree', async () => {
    await assertSucceeds(setDoc(doc(friend(), 'members/friend/beans/b2'), bean('b2')))
    await assertFails(setDoc(doc(friend(), 'members/admin/beans/b1'), bean('b1', { name: 'hack' })))
    await assertFails(deleteDoc(doc(friend(), 'members/admin/beans/b1')))
    await assertFails(setDoc(doc(stranger(), 'members/stranger'), { name: 's' }))
  })
  it('tombstones: only the owner reads and writes', async () => {
    await assertSucceeds(setDoc(doc(friend(), 'members/friend/tombstones/t1'), { kind: 'bean', deletedAt: 'x' }))
    await assertSucceeds(getDoc(doc(friend(), 'members/friend/tombstones/t1')))
    await assertFails(getDoc(doc(admin(), 'members/friend/tombstones/t1')))
    await assertFails(setDoc(doc(friend(), 'members/admin/tombstones/t2'), { kind: 'bean', deletedAt: 'x' }))
  })
  it('allowlist: admin writes, users read only their own entry', async () => {
    await assertSucceeds(setDoc(doc(admin(), 'allowlist/new@gmail.com'), {}))
    await assertFails(setDoc(doc(friend(), 'allowlist/me2@gmail.com'), {}))
    await assertSucceeds(getDoc(doc(friend(), 'allowlist/friend@gmail.com')))
    await assertFails(getDoc(doc(friend(), 'allowlist/new@gmail.com')))
    await assertFails(getDoc(doc(stranger(), "allowlist/friend@gmail.com")))
  })
  it('AI usage: invited users count up by one only', async () => {
    const day = (db: ReturnType<typeof friend>) => doc(db, 'usage/2026-11-26')
    await assertSucceeds(setDoc(day(friend()), { count: increment(1) }, { merge: true }))
    await assertSucceeds(setDoc(day(admin()), { count: increment(1) }, { merge: true }))
    await assertSucceeds(getDoc(day(friend())))
    await assertFails(setDoc(day(friend()), { count: 0 }))
    await assertFails(setDoc(day(friend()), { count: increment(5) }, { merge: true }))
    await assertFails(setDoc(day(stranger()), { count: increment(1) }, { merge: true }))
    await assertFails(getDoc(day(stranger())))
  })
  it('bean docs keep the shape viewers expect (2026-12-03 보안 점검)', async () => {
    await assertFails(setDoc(doc(friend(), 'members/friend/beans/b3'), bean('other-id')))           // 문서 ID와 id 불일치
    await assertFails(setDoc(doc(friend(), 'members/friend/beans/b3'), bean('b3', { cupNotes: '꽃향' })))
    await assertFails(setDoc(doc(friend(), 'members/friend/beans/b3'), bean('b3', { brews: null })))
    await assertFails(setDoc(doc(friend(), 'members/friend/beans/b3'), bean('b3', { name: 7 })))
    await assertSucceeds(deleteDoc(doc(friend(), 'members/friend/beans/b2')))
  })
  it('member cards: no impersonation or tracking photos', async () => {
    await assertSucceeds(setDoc(doc(friend(), 'members/friend'), { name: '친구', email: 'friend@gmail.com', photoURL: 'https://lh3.googleusercontent.com/a/x', beanCount: 1 }))
    await assertSucceeds(setDoc(doc(friend(), 'members/friend'), { beanCount: 2 }, { merge: true }))   // 앱 push(beanCount만)
    await assertFails(setDoc(doc(friend(), 'members/friend'), { email: 'gkh30878@gmail.com' }, { merge: true }))
    await assertFails(setDoc(doc(friend(), 'members/friend'), { photoURL: 'https://evil.example/pixel.gif' }, { merge: true }))
    await assertFails(setDoc(doc(friend(), 'members/friend'), { name: 'x'.repeat(81) }, { merge: true }))
  })
  it('marks (즐겨찾기·별점): only the owner writes, and merging one keeps the rest of the member doc', async () => {
    const mark = (id: string, change: object) => setDoc(doc(friend(), 'members/friend'), { marks: { [id]: { ...change, at: 't' } } }, { merge: true })
    const A = '0F0A1B2C-0000-4000-8000-00000000000A', B = '1F0A1B2C-0000-4000-8000-00000000000B'
    await assertSucceeds(setDoc(doc(friend(), 'members/friend'), { name: '친구', beanCount: 2 }))
    await assertSucceeds(mark(A, { liked: true }))
    await assertSucceeds(mark(A, { score: 4 }))
    await assertSucceeds(mark(B, { score: 2 }))
    await assertFails(setDoc(doc(friend(), 'members/admin'), { marks: { b1: { score: 1 } } }, { merge: true }))
    expect((await getDoc(doc(admin(), 'members/friend'))).data()).toEqual({ name: '친구', beanCount: 2, marks: { [A]: { liked: true, score: 4, at: 't' }, [B]: { score: 2, at: 't' } } })
  })
  it('AI usage documents are dated', async () => {
    await assertFails(setDoc(doc(friend(), 'usage/junk'), { count: increment(1) }, { merge: true }))
  })
  it('unverified email is not admin', async () => {
    const fake = env.authenticatedContext('fake', { email: 'gkh30878@gmail.com', email_verified: false }).firestore()
    await assertFails(setDoc(doc(fake, 'allowlist/evil@gmail.com'), {}))
  })
  it('feedback: invited users post as themselves, only admin sets status·replies, authors delete while open', async () => {
    const post = (uid: string, over: Record<string, unknown> = {}) => ({ uid, name: '친구', text: '타이머 소리가 있으면 좋겠어요', status: 'open', replies: [], createdAt: serverTimestamp(), ...over })
    await assertSucceeds(setDoc(doc(friend(), 'feedback/f1'), post('friend')))
    await assertFails(setDoc(doc(friend(), 'feedback/f2'), post('admin')))                      // 남의 이름으로
    await assertFails(setDoc(doc(friend(), 'feedback/f3'), post('friend', { status: 'done' })))   // 처음부터 해결
    await assertFails(setDoc(doc(friend(), 'feedback/f4'), post('friend', { text: '' })))
    await assertFails(setDoc(doc(stranger(), 'feedback/f5'), post('stranger')))
    await assertSucceeds(getDoc(doc(friend(), 'feedback/f1')))
    await assertFails(getDoc(doc(stranger(), 'feedback/f1')))
    await assertFails(updateDoc(doc(friend(), 'feedback/f1'), { status: 'done' }))               // 쓴 사람도 상태는 못 바꿈
    await assertSucceeds(updateDoc(doc(admin(), 'feedback/f1'), { status: 'doing', replies: arrayUnion({ text: '확인 중이에요', at: 'x' }), updatedAt: serverTimestamp() }))
    await assertFails(updateDoc(doc(admin(), 'feedback/f1'), { status: 'maybe' }))
    await assertFails(updateDoc(doc(admin(), 'feedback/f1'), { text: '고쳐 씀' }))
    await assertFails(deleteDoc(doc(friend(), 'feedback/f1')))                                    // 진행 중이면 쓴 사람도 못 지움
    await assertSucceeds(setDoc(doc(friend(), 'feedback/f6'), post('friend')))
    await assertSucceeds(deleteDoc(doc(friend(), 'feedback/f6')))
    await assertSucceeds(deleteDoc(doc(admin(), 'feedback/f1')))
  })
})
