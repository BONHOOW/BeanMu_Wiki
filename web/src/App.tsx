import { onAuthStateChanged, type User } from 'firebase/auth'
import { Component, type ReactNode, useEffect, useState } from 'react'
import { BeanDetail } from './BeanViews'
import { ADMIN_EMAIL, type Feedback, addInvite, auth, isInvited, listInvites, listMembers, logOut, removeInvite, signIn, touchMember, watchFeedback, type Member } from './firebase'
import { Guide } from './Guide'
import { FeedbackPage, Notices } from './Feedback'
import { NoticeModal, Settings } from './Settings'
import { AiPill, openImport } from './ImportPage'
import { Library } from './Library'

interface Route { path: string[]; q: URLSearchParams }

let navigated = false
/** 뒤로 링크: 앱 안에서 이동해 왔으면 브라우저 뒤로(보던 분류 유지), 바로 열었으면 href로 */
export function BackLink({ href, children }: { href: string; children: React.ReactNode }) {
  return <a href={href} className="back" onClick={(e) => { if (navigated) { e.preventDefault(); history.back() } }}>‹ {children}</a>
}

/** "#/m/uid/b/id?s=hot" → { path: ["m","uid","b","id"], q: s=hot } */
function useRoute(): Route {
  const read = (): Route => {
    const [p, qs = ''] = location.hash.replace(/^#\/?/, '').split('?')
    return { path: p.split('/').filter(Boolean).map(decodeURIComponent), q: new URLSearchParams(qs) }
  }
  const [route, setRoute] = useState(read)
  useEffect(() => {
    const on = () => { navigated = true; setRoute(read()); window.scrollTo(0, 0) }
    addEventListener('hashchange', on)
    return () => removeEventListener('hashchange', on)
  }, [])
  return route
}

/**
 * 화면 하나를 그리다 오류가 나도 앱 전체가 흰 화면이 되지 않게. 주소가 바뀌면 오류 상태만 지운다
 * (key로 다시 만들면 분류를 누를 때마다 화면이 새로 만들어져 검색어가 지워짐 — 2026-12-03 바로잡음)
 */
class Guard extends Component<{ at: string; children: ReactNode }, { error: boolean }> {
  state = { error: false }
  static getDerivedStateFromError() { return { error: true } }
  componentDidUpdate(prev: { at: string }) { if (prev.at !== this.props.at && this.state.error) this.setState({ error: false }) }
  render() {
    return this.state.error
      ? <div className="card"><h3>이 화면을 그리지 못했습니다</h3><p className="muted">데이터 모양이 예상과 달라 멈췄습니다. 다른 화면으로 갔다가 다시 와 보고, 계속되면 관리자에게 알려 주세요.</p><a className="button" href="#/">내 원두로</a></div>
      : this.props.children
  }
}

export function App() {
  const [user, setUser] = useState<User | null | undefined>(undefined)
  const [invited, setInvited] = useState<boolean | null>(null)
  const { path, q } = useRoute()

  useEffect(() => onAuthStateChanged(auth, async (u) => {
    setUser(u)
    setInvited(null)
    if (!u) return
    const ok = await isInvited(u)
    if (ok) await touchMember(u).catch(() => {})
    setInvited(ok)
  }), [])

  if (user === undefined || (user && invited === null)) return <div className="center muted">불러오는 중…</div>
  if (!user) return <Login />
  if (!invited) return <NotInvited user={user} />

  const isAdmin = user.email?.toLowerCase() === ADMIN_EMAIL
  const [page, a, , c] = path
  const own = page === 'm' && a === user.uid
  const tab = !page || own ? 'home' : page === 'm' || page === 'team' ? 'team' : page

  let body, home = false
  if (page === 'team') body = <Members me={user.uid} />
  else if (page === 'admin' && isAdmin) body = <Invites />
  else if (page === 'guide') body = <Guide />
  else if (page === 'settings') body = <Settings user={user} admin={isAdmin} />
  else if (page === 'notices') body = <Notices />
  else if (page === 'feedback') body = <FeedbackPage user={user} admin={isAdmin} />
  else if (page === 'm' && a && c) body = <BeanDetail uid={a} me={user.uid} beanId={c} own={own} serving={q.get('s')} />
  else if (page === 'm' && a && !own) body = <Library uid={a} facet={q.get('f') ?? 'all'} />
  else { home = true; body = <Library uid={user.uid} user={user} facet={q.get('f') ?? 'all'} /> }

  return (
    <>
      <header className="top">
        <a href="#/" aria-label="빈무위키 홈"><Logo /></a>
        <nav>
          <a href="#/" className={tab === 'home' ? 'on' : ''}>내 원두</a>
          <a href="#/team" className={tab === 'team' ? 'on' : ''}>팀원</a>
          <a href="#/notices" className={tab === 'notices' ? 'on' : ''}>공지</a>
          <a href="#/feedback" className={tab === 'feedback' ? 'on' : ''}>피드백{isAdmin && <OpenFeedback />}</a>
          <a href="#/guide" className={tab === 'guide' ? 'on' : ''}>가이드</a>
          {/* 초대 관리는 설정 › 관리자로(탭이 늘어 폰 머리줄이 넘침) */}
          {/* 계정 버튼 → 설정(내 장비·업데이트 소식·로그아웃). 눌러서 바로 로그아웃 확인이 뜨던 것 */}
          <a href="#/settings" className={`me ${tab === 'settings' ? 'on' : ''}`} title={`${user.email} · 설정`} aria-label={`설정 · ${user.email}`}>
            {user.photoURL ? <img src={user.photoURL} alt="" referrerPolicy="no-referrer" /> : (user.displayName ?? user.email ?? '?').slice(0, 1).toUpperCase()}
          </a>
        </nav>
      </header>
      <main><Guard at={location.hash}>{body}</Guard></main>
      <Toaster />
      <NoticeModal />
      {/* 다른 화면이면 홈으로 옮긴 뒤 열기(이동하면 창이 닫히는 규칙보다 뒤에 열어야 함) */}
      <AiPill onOpen={() => {
        if (home) return openImport('ai')
        addEventListener('hashchange', () => openImport('ai'), { once: true })
        location.hash = '#/'
      }} />
    </>
  )
}

function Login() {
  const [err, setErr] = useState('')
  return (
    <div className="center">
      <h1 style={{ margin: 0 }}><Logo big /></h1>
      <p className="muted">내 커피 레시피를 모아 보고, 팀원과 나눠 보는 곳</p>
      <button className="primary" onClick={() => signIn().catch((e) => {
        if (e.code !== 'auth/popup-closed-by-user' && e.code !== 'auth/cancelled-popup-request') setErr(String(e.message ?? e))
      })}>Google로 로그인</button>
      {err && <p className="error">{err}</p>}
      <p className="muted small">초대받은 구글 계정만 들어올 수 있습니다. 카카오톡·슬랙 안에서 열었다면 Safari나 Chrome으로 다시 열어 주세요.</p>
    </div>
  )
}

function NotInvited({ user }: { user: User }) {
  return (
    <div className="center">
      <h1 style={{ margin: 0 }}><Logo big /></h1>
      <p><b>{user.email}</b>은(는) 아직 초대되지 않았습니다.</p>
      <p className="muted">관리자에게 이 이메일을 알려 주세요.</p>
      <button onClick={logOut}>다른 계정으로 로그인</button>
    </div>
  )
}

/**
 * Firebase 오류 → 할 일이 보이는 한국어(원문 'FirebaseError: Missing or insufficient permissions'가 그대로 보이던 것, 2026-12-10 UX 진단).
 * 모르는 오류는 원문 그대로 — 숨기면 제보를 못 받음
 */
export function friendly(e: unknown): string {
  const code = String((e as { code?: string })?.code ?? '')
  if (code.endsWith('permission-denied')) return '권한이 없습니다. 초대받은 구글 계정으로 로그인했는지 확인해 주세요.'
  if (code.endsWith('unavailable') || code.endsWith('network-request-failed')) return '서버에 연결하지 못했습니다. 인터넷 연결을 확인하고 다시 시도해 주세요.'
  if (code.endsWith('resource-exhausted')) return '오늘 쓸 수 있는 무료 한도를 넘었습니다. 내일 다시 시도해 주세요.'
  return String((e as Error)?.message ?? e)
}

/** 관리자: 아직 '접수' 상태인 피드백 수(피드백 탭 옆 배지) */
function OpenFeedback() {
  const [items] = useLive<Feedback[]>(watchFeedback, [])
  const n = items?.filter((f) => f.status === 'open').length ?? 0
  return n ? <span className="count-badge" aria-label={`새 피드백 ${n}개`}>{n}</span> : null
}

/** 저장·되돌리기·가져오기가 끝났다는 짧은 알림(화면 아래, 4초). 화면을 옮겨도 이어서 보임 */
export const toast = (text: string) => dispatchEvent(new CustomEvent('bmw-toast', { detail: text }))
function Toaster() {
  const [text, setText] = useState('')
  useEffect(() => {
    let timer = 0
    const show = (e: Event) => { setText((e as CustomEvent<string>).detail); clearTimeout(timer); timer = window.setTimeout(() => setText(''), 4000) }
    addEventListener('bmw-toast', show)
    return () => { removeEventListener('bmw-toast', show); clearTimeout(timer) }
  }, [])
  return <div className={`toast ${text ? 'on' : ''}`} role="status" aria-live="polite">{text}</div>
}

/** 공용: 실시간 구독(onSnapshot) + 에러 표시 */
export function useLive<T>(subscribe: (next: (v: T) => void, fail: (e: Error) => void) => () => void, deps: unknown[]): [T | undefined, string] {
  const [data, setData] = useState<T>()
  const [err, setErr] = useState('')
  useEffect(() => { setData(undefined); setErr(''); return subscribe(setData, (e) => setErr(friendly(e))) }, deps)
  return [data, err]
}

/** 공용: 비동기 로드 + 에러 표시 */
export function useLoad<T>(load: () => Promise<T>, deps: unknown[]): [T | undefined, string, () => void] {
  const [data, setData] = useState<T>()
  const [err, setErr] = useState('')
  const [tick, setTick] = useState(0)
  useEffect(() => {
    let live = true
    setErr('')
    load().then((d) => live && setData(d)).catch((e) => live && setErr(friendly(e)))
    return () => { live = false }
  }, [...deps, tick])
  return [data, err, () => setTick((t) => t + 1)]
}

export function useTitle(title?: string) {
  useEffect(() => { document.title = title ? `${title} · 빈무위키` : '빈무위키' }, [title])
}

const BeanMark = () => (
  <svg viewBox="0 0 24 24" aria-hidden="true">
    <ellipse cx="12" cy="12" rx="7" ry="10.5" transform="rotate(35 12 12)" fill="currentColor" />
    <path d="M7.6 4.6c3.2 3 .8 6.2 4.2 8.2s1.6 6 4.6 7" stroke="var(--canvas)" strokeWidth="1.6" fill="none" strokeLinecap="round" />
  </svg>
)
export const Logo = ({ big }: { big?: boolean }) => <span className={`logo ${big ? 'big' : ''}`}><BeanMark /><span>빈무위키</span></span>

const initial = (s: string) => s.trim().slice(0, 1).toUpperCase()
const day = (t?: { seconds?: number }) => (typeof t?.seconds === 'number' ? new Date(t.seconds * 1000).toLocaleDateString('ko-KR') : null)   // 콘솔에서 넣은 값엔 seconds가 없을 수 있음('Invalid Date' 초대)

function Members({ me }: { me: string }) {
  useTitle('팀원')
  const [members, err] = useLoad(listMembers, [])
  if (err) return <p className="error">{err}</p>
  if (!members) return <p className="muted">불러오는 중…</p>
  const others = members.filter((m) => m.uid !== me)
  return (
    <section className="narrow">
      <h2>팀원 <span className="muted">{others.length}</span></h2>
      <p className="muted lead">팀원을 누르면 그 사람의 원두와 레시피를 볼 수 있습니다.</p>
      {others.length === 0
        ? <div className="card empty">아직 다른 팀원이 없습니다.<br />초대한 사람이 처음 로그인하면 여기에 나타납니다.</div>
        : <div className="grid">{others.map((m) => <MemberCard key={m.uid} m={m} />)}</div>}
    </section>
  )
}

function MemberCard({ m }: { m: Member }) {
  const updated = day(m.updatedAt)
  return (
    <a className="member" href={`#/m/${m.uid}`}>
      {m.photoURL ? <img className="avatar" src={m.photoURL} alt="" referrerPolicy="no-referrer" /> : <span className="avatar">{initial(m.name)}</span>}
      <span className="grow">
        <b>{m.name}</b>
        <span className="muted small block">원두 {m.beanCount ?? 0}개{updated && ` · ${updated} 업데이트`}</span>
      </span>
      <span className="chev">›</span>
    </a>
  )
}

function Invites() {
  useTitle('초대 관리')
  const [data, err, reload] = useLoad(() => Promise.all([listInvites(), listMembers()]), [])
  const [email, setEmail] = useState('')
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const [copied, setCopied] = useState(false)
  const [invites, members] = data ?? [[], []]
  const joined = new Set(members.map((m) => m.email.toLowerCase()))

  const add = async (e: React.FormEvent) => {
    e.preventDefault()
    const v = email.trim().toLowerCase()
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v)) return setMsg({ ok: false, text: '이메일 형식이 아닙니다' })
    if (invites.some((i) => i.email === v)) return setMsg({ ok: false, text: '이미 초대한 이메일입니다' })
    setBusy(true)
    try { await addInvite(v); setEmail(''); setMsg({ ok: true, text: `${v} 을(를) 초대했습니다. 아래 주소를 보내 주세요.` }); reload() }
    catch (x: any) { setMsg({ ok: false, text: String(x.message ?? x) }) }
    setBusy(false)
  }
  const copy = async () => {
    try { await navigator.clipboard.writeText(location.origin); setCopied(true); setTimeout(() => setCopied(false), 1500) } catch { /* 권한 없음 — 주소를 직접 복사 */ }
  }

  return (
    <section className="narrow">
      <h2>초대 관리</h2>
      <p className="muted lead">여기 등록한 구글 계정만 로그인해서 레시피를 보고 올릴 수 있습니다. 회사 계정보다 개인 Gmail을 권합니다.</p>

      <form className="card" onSubmit={add}>
        <h3 className="cardtitle">새로 초대하기</h3>
        <div className="inline">
          <input type="email" inputMode="email" autoCapitalize="none" autoComplete="off" placeholder="teammate@gmail.com"
            value={email} onChange={(e) => { setEmail(e.target.value); setMsg(null) }} aria-label="초대할 이메일" />
          <button className="primary" type="submit" disabled={busy || !email.trim()}>초대하기</button>
        </div>
        {msg && <p className={`small ${msg.ok ? 'ok' : 'error'}`} style={{ margin: '10px 0 0' }}>{msg.text}</p>}
      </form>

      <div className="card">
        <h3 className="cardtitle">팀원에게 보낼 주소</h3>
        <div className="inline">
          <code className="grow" style={{ padding: '10px 12px' }}>{location.origin}</code>
          <button type="button" onClick={copy}>{copied ? '복사됨 ✓' : '주소 복사'}</button>
        </div>
        <p className="muted small" style={{ margin: '10px 0 0' }}>카카오톡·슬랙 안의 브라우저에서는 구글 로그인이 막히니 Safari나 Chrome으로 열어 달라고 알려 주세요.</p>
      </div>

      <h3 className="section">초대한 사람 {invites.length}</h3>
      {err && <p className="error">{err}</p>}
      {data && invites.length === 0 && <div className="card empty">아직 초대한 사람이 없습니다.</div>}
      {invites.length > 0 && (
        <div className="list">
          {invites.map((i) => (
            <div className="row" key={i.email}>
              <span className="avatar">{initial(i.email)}</span>
              <span className="grow">
                {i.email}{joined.has(i.email) ? <span className="pill ok">가입함</span> : <span className="pill">대기 중</span>}
                {day(i.addedAt) && <span className="muted small block">{day(i.addedAt)} 초대</span>}
              </span>
              <button className="link danger" onClick={() => confirm(`${i.email} 초대를 취소할까요?\n이미 올린 레시피는 남고, 다시 로그인할 수 없게 됩니다.`) && removeInvite(i.email).then(reload)}>초대 취소</button>
            </div>
          ))}
        </div>
      )}
    </section>
  )
}
