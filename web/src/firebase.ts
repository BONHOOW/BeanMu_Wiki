import { initializeApp } from 'firebase/app'
import { GoogleAuthProvider, connectAuthEmulator, getAuth, signInWithPopup, signOut, type User } from 'firebase/auth'
import {
  collection, connectFirestoreEmulator, deleteDoc, doc, getDoc, getDocs, increment, initializeFirestore, onSnapshot, orderBy,
  persistentLocalCache, persistentMultipleTabManager, query, serverTimestamp, setDoc, writeBatch,
} from 'firebase/firestore'
import { type Bean, type Equipment, equipmentOf } from './model'

const env = import.meta.env
export const app = initializeApp({
  apiKey: env.VITE_FB_API_KEY,
  authDomain: env.VITE_FB_AUTH_DOMAIN,
  projectId: env.VITE_FB_PROJECT_ID,
  appId: env.VITE_FB_APP_ID,
})
export const auth = getAuth(app)
// 기기 캐시: 다시 열 때 빠르고 오프라인에서도 보임. 변경은 onSnapshot으로 실시간 반영
export const db = initializeFirestore(app, { localCache: persistentLocalCache({ tabManager: persistentMultipleTabManager() }) })
if (env.VITE_USE_EMULATOR === '1') {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true })
  connectFirestoreEmulator(db, '127.0.0.1', 8080)
}

/** firestore.rules의 isAdmin()과 같은 값 */
export const ADMIN_EMAIL = 'gkh30878@gmail.com'

export const signIn = () => signInWithPopup(auth, new GoogleAuthProvider())
export const logOut = () => signOut(auth)

export interface Member { uid: string; name: string; photoURL: string; email: string; beanCount: number; updatedAt?: { seconds: number } }

const emailKey = (email: string) => email.trim().toLowerCase()

export async function isInvited(user: User): Promise<boolean> {
  if (!user.email) return false
  if (emailKey(user.email) === ADMIN_EMAIL) return true
  try { return (await getDoc(doc(db, 'allowlist', emailKey(user.email)))).exists() } catch { return false }
}

/** 로그인할 때마다 회원 카드 갱신(이름·사진). beanCount는 원두를 바꿀 때 갱신 */
export async function touchMember(user: User) {
  await setDoc(doc(db, 'members', user.uid), {
    name: user.displayName ?? user.email, photoURL: user.photoURL ?? '', email: user.email ?? '',
  }, { merge: true })
}

/** AI로 만들기 장비 — 회원 문서의 equipment(없으면 기본) */
export const watchEquipment = (uid: string) => (next: (e: Equipment) => void, fail: (e: Error) => void) =>
  onSnapshot(doc(db, 'members', uid), (d) => next(equipmentOf(d.data()?.equipment)), fail)
export const saveEquipment = (uid: string, equipment: Equipment) => setDoc(doc(db, 'members', uid), { equipment }, { merge: true })

export async function listMembers(): Promise<Member[]> {
  const snap = await getDocs(query(collection(db, 'members'), orderBy('name')))
  return snap.docs.map((d) => ({ ...(d.data() as Omit<Member, 'uid'>), uid: d.id }))
}

export async function getMember(uid: string): Promise<Member | null> {
  const d = await getDoc(doc(db, 'members', uid))
  return d.exists() ? ({ uid, ...(d.data() as Omit<Member, 'uid'>) }) : null
}

const beansCol = (uid: string) => collection(db, 'members', uid, 'beans')

/** 원두 목록 실시간 구독 — 다른 기기·팀원이 바꾸면 바로 반영. 반환값으로 구독 해제 */
export function watchBeans(uid: string, next: (beans: Bean[]) => void, fail: (e: Error) => void) {
  return onSnapshot(beansCol(uid), (s) => next(s.docs.map((d) => d.data() as Bean)), fail)
}
export function watchBean(uid: string, id: string, next: (bean: Bean | null) => void, fail: (e: Error) => void) {
  return onSnapshot(doc(beansCol(uid), id), (d) => next(d.exists() ? (d.data() as Bean) : null), fail)
}

export async function listBeans(uid: string): Promise<Bean[]> {
  return (await getDocs(beansCol(uid))).docs.map((d) => d.data() as Bean)
}

export async function getBean(uid: string, id: string): Promise<Bean | null> {
  const d = await getDoc(doc(beansCol(uid), id))
  return d.exists() ? (d.data() as Bean) : null
}

async function refreshCount(uid: string) {
  const n = (await getDocs(beansCol(uid))).size
  await setDoc(doc(db, 'members', uid), { beanCount: n, updatedAt: serverTimestamp() }, { merge: true })
}

/** 지운 원두·기록 표시. 앱(맥·iOS)이 동기화 때 읽어 같은 것을 지운다 — 없으면 앱이 되살려 다시 올림 (Sync/FirestoreSync.swift) */
const tombstone = (uid: string, id: string) => doc(db, 'members', uid, 'tombstones', id)
const stone = (kind: 'bean' | 'brew') => ({ kind, deletedAt: new Date().toISOString() })

/** 원두 여러 개 저장 (배치 500개 한도라 나눠서). goneBrews = 이번 저장으로 빠진 기록 uuid */
export async function saveBeans(uid: string, beans: Bean[], goneBrews: string[] = []) {
  for (let i = 0; i < beans.length; i += 400) {
    const batch = writeBatch(db)
    for (const b of beans.slice(i, i + 400)) batch.set(doc(beansCol(uid), b.id), b)
    if (i === 0) for (const id of goneBrews) batch.set(tombstone(uid, id), stone('brew'))
    await batch.commit()
  }
  await refreshCount(uid)
}

export async function deleteBean(uid: string, id: string) {
  const batch = writeBatch(db)
  batch.delete(doc(beansCol(uid), id))
  batch.set(tombstone(uid, id), stone('bean'))
  await batch.commit()
  await refreshCount(uid)
}

export interface Invite { email: string; addedAt?: { seconds: number } }
export async function listInvites(): Promise<Invite[]> {
  return (await getDocs(collection(db, 'allowlist'))).docs.map((d) => ({ email: d.id, ...(d.data() as Omit<Invite, 'email'>) }))
    .sort((a, b) => (b.addedAt?.seconds ?? 0) - (a.addedAt?.seconds ?? 0))
}
export const addInvite = (email: string) => setDoc(doc(db, 'allowlist', emailKey(email)), { addedAt: serverTimestamp() })
export const removeInvite = (email: string) => deleteDoc(doc(db, 'allowlist', email))

// AI 무료 한도는 프로젝트(팀) 공용이고 미국 서부 자정에 다시 채워짐 — 하루 사용 횟수도 그 날짜로 셈
const LA = { timeZone: 'America/Los_Angeles' }
const aiDoc = () => doc(db, 'usage', new Date().toLocaleDateString('en-CA', LA))
/** 오늘 AI로 레시피를 만든 횟수(팀 전체) 실시간 */
export const watchAiUsage = (next: (n: number) => void, fail: (e: Error) => void) =>
  onSnapshot(aiDoc(), (d) => next(d.data()?.count ?? 0), fail)
/** 레시피가 만들어졌을 때 1 차감(규칙상 1씩만 올릴 수 있음) */
export const countAiUse = () => setDoc(aiDoc(), { count: increment(1) }, { merge: true })
/** 다음 초기화 시각(이 기기 시간대), 예: "오후 5시" */
export function aiResetText() {
  const [h, m, s] = new Date().toLocaleTimeString('en-GB', LA).split(':').map(Number)
  return new Date(Date.now() + ((24 - h) * 3600 - m * 60 - s) * 1000).toLocaleTimeString('ko-KR', { hour: 'numeric' })
}
