// 공지(모아 보기)와 피드백 게시판 — 2026-12-10 사용자 요청 "공지 탭에 모아 보고, 피드백 탭에서 팀원이 올리고 내가 해결·불가·댓글"
import type { User } from 'firebase/auth'
import { useState } from 'react'
import { friendly, toast, useLive, useLoad, useTitle } from './App'
import { type Feedback, type FeedbackStatus, addFeedback, deleteFeedback, replyFeedback, setFeedbackStatus, watchFeedback } from './firebase'
import { NoticeItem, loadNotices } from './Settings'

export function Notices() {
  useTitle('공지')
  const [notices] = useLoad(loadNotices, [])
  return (
    <section className="narrow">
      <h2>공지</h2>
      <p className="muted lead">빈위키가 새로워질 때마다 여기에 남깁니다. 새 소식은 들어올 때 한 번 창으로도 보여 드려요.</p>
      {notices === undefined ? <p className="muted">불러오는 중…</p>
        : notices.length ? <div className="card">{notices.map((n, i) => <NoticeItem key={n.id} n={n} open={i === 0} />)}</div>
        : <div className="card empty">아직 공지가 없어요.</div>}
    </section>
  )
}

const LABEL: Record<FeedbackStatus, string> = { open: '접수', doing: '진행 중', done: '해결', wontfix: '불가' }
type Filter = 'active' | 'closed' | 'all'
const shows = (f: Filter, s: FeedbackStatus) => f === 'all' || (f === 'active') === (s === 'open' || s === 'doing')
const when = (t?: { seconds: number } | null) => (t?.seconds ? new Date(t.seconds * 1000).toLocaleDateString('ko-KR', { month: 'numeric', day: 'numeric' }) : '방금')

export function FeedbackPage({ user, admin }: { user: User; admin: boolean }) {
  useTitle('피드백')
  const [items, err] = useLive<Feedback[]>(watchFeedback, [])
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [filter, setFilter] = useState<Filter>('active')
  // 이번에 상태를 바꾼 글은 보기를 바꾸기 전까지 그 자리에 — '해결'을 누르자마자 목록에서 사라져 이어서 답글을 못 달던 것
  const [touched, setTouched] = useState<string[]>([])
  const pick = (f: Filter) => { setFilter(f); setTouched([]) }
  const post = async () => {
    setBusy(true)
    try { await addFeedback(user, text.trim()); setText(''); toast('피드백을 올렸어요. 고마워요!') }
    catch (e) { alert(`올리지 못했습니다: ${friendly(e)}`) }
    setBusy(false)
  }
  const shown = (items ?? []).filter((f) => shows(filter, f.status) || touched.includes(f.id))
  const count = (f: Filter) => (items ?? []).filter((x) => shows(f, x.status)).length
  return (
    <section className="narrow feedback">
      <h2>피드백</h2>
      <p className="muted lead">불편한 점, 바라는 기능, 버그를 남겨 주세요. 팀원 모두가 볼 수 있고, 관리자가 확인해 상태와 답글을 남깁니다.</p>
      <div className="card">
        <textarea rows={4} maxLength={2000} placeholder="예: 추출 중에 다음 단계 3초 전 소리가 나면 좋겠어요" value={text} onChange={(e) => setText(e.target.value)} aria-label="피드백 내용" />
        <div className="inline end">
          <span className="muted small">{text.length}/2000</span>
          <button className="primary" disabled={busy || !text.trim()} onClick={post}>{busy ? '올리는 중…' : '올리기'}</button>
        </div>
      </div>
      <div className="seg" role="group" aria-label="보기">
        {([['active', '진행 중인 것'], ['closed', '끝난 것'], ['all', '전체']] as const).map(([k, label]) => (
          <button key={k} className={filter === k ? 'on' : ''} aria-pressed={filter === k} onClick={() => pick(k)}>{label} {items && <span className="muted">{count(k)}</span>}</button>
        ))}
      </div>
      {err ? <p className="error">{err}</p> : !items ? <p className="muted">불러오는 중…</p>
        : shown.length ? shown.map((f) => <FeedbackCard key={f.id} f={f} me={user.uid} admin={admin} onTouch={() => setTouched((t) => [...t, f.id])} />)
        : <div className="card empty">{filter === 'active' ? '진행 중인 피드백이 없어요.' : filter === 'closed' ? '아직 끝난 피드백이 없어요.' : '아직 피드백이 없어요. 처음으로 남겨 주세요!'}</div>}
    </section>
  )
}

function FeedbackCard({ f, me, admin, onTouch }: { f: Feedback; me: string; admin: boolean; onTouch: () => void }) {
  const [reply, setReply] = useState('')
  const [busy, setBusy] = useState(false)
  const run = async (job: () => Promise<unknown>, done: string) => {
    setBusy(true)
    try { await job(); toast(done) } catch (e) { alert(`처리하지 못했습니다: ${friendly(e)}`) }
    setBusy(false)
  }
  const mine = f.uid === me
  return (
    <article className="card fb">
      <div className="head">
        <span className={`status ${f.status}`}>{LABEL[f.status]}</span>
        <b>{f.name}{mine && <span className="muted small"> (나)</span>}</b>
        <span className="muted small">{when(f.createdAt)}</span>
        {(admin || (mine && f.status === 'open')) && (
          <button className="link danger" disabled={busy} onClick={() => confirm('이 피드백을 지울까요?') && run(() => deleteFeedback(f.id), '피드백을 지웠어요')}>삭제</button>
        )}
      </div>
      <p className="fb-text">{f.text}</p>
      {f.replies.map((r, i) => (
        <div key={i} className="reply">
          <b>관리자</b> <span className="muted small">{new Date(r.at).toLocaleDateString('ko-KR', { month: 'numeric', day: 'numeric' })}</span>
          <p>{r.text}</p>
        </div>
      ))}
      {admin && (
        <div className="fb-admin">
          <div className="seg" role="group" aria-label="상태">
            {(Object.keys(LABEL) as FeedbackStatus[]).map((s) => (
              <button key={s} className={f.status === s ? 'on' : ''} aria-pressed={f.status === s} disabled={busy}
                onClick={() => f.status !== s && (onTouch(), run(() => setFeedbackStatus(f.id, s), `'${LABEL[s]}'${s === 'doing' ? '으로' : '로'} 바꿨어요`))}>{LABEL[s]}</button>
            ))}
          </div>
          <div className="inline">
            <input placeholder="답글" value={reply} maxLength={1000} onChange={(e) => setReply(e.target.value)} aria-label="답글" />
            <button disabled={busy || !reply.trim()} onClick={() => run(async () => { await replyFeedback(f.id, reply.trim()); setReply('') }, '답글을 달았어요')}>달기</button>
          </div>
        </div>
      )}
    </article>
  )
}
