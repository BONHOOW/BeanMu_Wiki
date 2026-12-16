// 설정(계정 단위) — 내 장비 · 업데이트 소식 · 계정. 그리고 새 소식이 있으면 들어올 때 한 번 띄우는 '새로워진 점' 창
import type { User } from 'firebase/auth'
import { useEffect, useState } from 'react'
import { friendly, toast, useLive, useTitle } from './App'
import { Sheet } from './BeanDialogs'
import { logOut, saveEquipment, watchEquipment } from './firebase'
import { EquipmentPicker, useAi } from './ImportPage'
import { type Equipment, type Notice, memoHtml, noticesToShow } from './model'

/** web/public/notices.json(앱도 같은 파일). 못 받으면 소식 없음 */
export async function loadNotices(): Promise<Notice[]> {
  try {
    const r = await fetch('/notices.json', { cache: 'no-cache' })
    const j = r.ok ? await r.json() : null
    return Array.isArray(j?.notices) ? j.notices.filter((n: Notice) => n && typeof n.id === 'string' && typeof n.title === 'string') : []
  } catch { return [] }
}

const SEEN = 'bmw.noticeSeen'
const readSeen = (): string[] | null => { try { const v = localStorage.getItem(SEEN); return v ? JSON.parse(v) : null } catch { return null } }
const writeSeen = (ids: string[]) => { try { localStorage.setItem(SEEN, JSON.stringify(ids)) } catch { /* 사생활 보호 모드: 다음에 또 보임 */ } }

/** "2026-12-10" → "12월 10일" */
const dateLabel = (d?: string) => { const p = d?.split('-').map(Number); return p?.length === 3 && p.every((x) => x > 0) ? `${p[1]}월 ${p[2]}일` : d }

/** 공지 한 건: 날짜·큰 제목·요약 → 소제목마다 카드(항목 이름 굵게·설명·어디서) → 안내. 글 한 덩어리라 읽기 어렵다는 피드백(2026-12-10).
 *  가장 새 공지만 펼치고(open) 지난 공지는 날짜·제목만(사용자 요청 2026-12-16). 앱 NoticeView와 같음 */
export function NoticeItem({ n, open }: { n: Notice; open: boolean }) {
  return (
    <details className="notice" open={open}>
      <summary>
        {n.date && <span className="notice-date">{dateLabel(n.date)}</span>}
        <h3>{n.title}</h3>
      </summary>
      <div className="notice-body">
        {n.summary && <p className="muted">{n.summary}</p>}
        {n.sections?.length ? n.sections.map((s) => (
          <section key={s.title}>
            <h4>{s.title}</h4>
            <ul className="notice-items">
              {s.items.map((it) => (
                <li key={it.title}>
                  <b>{it.title}</b>
                  {it.text && <p dangerouslySetInnerHTML={{ __html: memoHtml(it.text) }} />}
                  {it.path && <span className="path">↳ {it.path}</span>}
                </li>
              ))}
            </ul>
          </section>
        )) : n.body && <div className="memo" dangerouslySetInnerHTML={{ __html: memoHtml(n.body) }} />}
        {n.note && <p className="notice-note" dangerouslySetInnerHTML={{ __html: memoHtml(n.note) }} />}
      </div>
    </details>
  )
}

/** 들어올 때 안 본 소식이 있으면 한 번 — AI 창이 떠 있으면 겹치지 않게 그 뒤로 미룸 */
export function NoticeModal() {
  const [all, setAll] = useState<Notice[]>([])
  const [show, setShow] = useState<Notice[]>([])
  const aiOpen = useAi((s) => s.open)
  useEffect(() => { loadNotices().then((ns) => { setAll(ns); setShow(noticesToShow(ns, readSeen())) }) }, [])
  if (!show.length || aiOpen) return null
  const close = () => { writeSeen([...new Set([...(readSeen() ?? []), ...all.map((n) => n.id)])]); setShow([]) }
  return (
    <Sheet title="새로워진 점" onClose={close}>
      {show.map((n, i) => <NoticeItem key={n.id} n={n} open={i === 0} />)}
      <p className="muted small">지난 소식은 위쪽 <b>공지</b> 탭에서 모아 볼 수 있어요.</p>
      <div className="sheet-foot end"><button className="primary" onClick={close}>확인</button></div>
    </Sheet>
  )
}

export function Settings({ user, admin }: { user: User; admin: boolean }) {
  useTitle('설정')
  const [equipment] = useLive<Equipment>(watchEquipment(user.uid), [user.uid])
  const save = (e: Equipment) => saveEquipment(user.uid, e).then(() => toast('내 장비를 저장했어요')).catch((er) => alert(`저장하지 못했습니다: ${friendly(er)}`))
  return (
    <section className="narrow settings">
      <h2>설정</h2>
      <div className="card">
        <h3 className="cardtitle">내 장비</h3>
        <p className="muted small">레시피 카드에 <b>내 그라인더 값을 먼저</b> 크게 보여 주고(나머지는 접힘), AI로 만들기의 기본 선택이 됩니다. 그라인더를 모두 켜 두면 전부 보입니다. 빈위키 앱과 같은 설정입니다.</p>
        {equipment ? <EquipmentPicker value={equipment} onChange={save} open /> : <p className="muted">불러오는 중…</p>}
      </div>
      {admin && (
        <div className="card">
          <h3 className="cardtitle">관리자</h3>
          <div className="inline wrap"><a className="button" href="#/admin">초대 관리</a><a className="button" href="#/feedback">피드백 확인</a></div>
        </div>
      )}
      <div className="card">
        <h3 className="cardtitle">계정</h3>
        <div className="titlebar">
          <span>{user.email}</span>
          <button onClick={() => confirm('로그아웃할까요?') && logOut()}>로그아웃</button>
        </div>
      </div>
    </section>
  )
}
