import { useState } from 'react'
import { BackLink, useLive, useTitle } from './App'
import { CalibrateDialog, EditBeanDialog } from './BeanDialogs'
import { deleteBean, listBeans, saveBeans, watchBean } from './firebase'
import { flavorColor } from './flavors'
import {
  type Bean, type Brew, copyBean, countryText, dripperSiblings, finalRatioText, flowSplit, gramsText, grindParts, historyLabel, memoHtml,
  ratioText, recipeCards, restoreBrew, roastColor, roastIndex, sameBean, sharedRecipes, slotHistory, timeText,
} from './model'

export function RoastBar({ level }: { level: string }) {
  const i = roastIndex(level)
  if (i < 0) return null
  const filled = Math.ceil(((i + 1) * 5) / 7)   // 7단계 → 5칸, 앱 RoastBar와 같은 올림
  return (
    <span className="roast" title={level}>
      {[0, 1, 2, 3, 4].map((k) => <i key={k} className={k < filled ? 'on' : undefined} style={{ background: k < filled ? roastColor(level) : undefined }} />)}
      <span className="small muted">{level}</span>
    </span>
  )
}

export function BeanDetail({ uid, me, beanId, own, serving }: { uid: string; me: string; beanId: string; own: boolean; serving: string | null }) {
  const [bean, err] = useLive<Bean | null>((next, fail) => watchBean(uid, beanId, next, fail), [uid, beanId])
  useTitle(bean?.name)
  const [editing, setEditing] = useState(false)
  const [calibrating, setCalibrating] = useState<Brew | null>(null)
  const [copying, setCopying] = useState(false)
  const back = own ? '#/' : `#/m/${uid}`
  /** 팀원 원두 → 내 원두(보이는 레시피만, 팀원 평점은 빼고). 같은 이름이 있으면 그 원두에 레시피만 더함 */
  const copy = async () => {
    if (!bean) return
    setCopying(true)
    try {
      const mine = await listBeans(me)
      const has = sameBean(mine, bean.name), n = sharedRecipes(bean).length
      if (!confirm(has
        ? `내 원두에 '${has.name}'이(가) 이미 있습니다.\n팀원 레시피 ${n}개를 더하고, 같은 자리의 내 ★ 기준 레시피는 기록으로 돌립니다(지우지 않음 · 앱의 기록에서 보임).\n내 원두 정보·메모는 그대로입니다.`
        : `'${bean.name}'을(를) 내 원두로 가져올까요?\n원두 정보·메모와 레시피 ${n}개를 복사합니다(팀원 평점·기록은 빼고). 팀원 원두는 그대로입니다.`)) return setCopying(false)
      const next = copyBean(mine, bean, sharedRecipes(bean))
      await saveBeans(me, [next])
      location.hash = `#/m/${me}/b/${next.id}`
    } catch (e: any) { alert(`가져오지 못했습니다: ${e.message ?? e}`) }
    setCopying(false)
  }
  const remove = async () => {
    if (!bean || !confirm(`${bean.name}을(를) 삭제할까요? 팀원들에게서도 사라집니다.`)) return
    await deleteBean(uid, bean.id)
    location.hash = back
  }
  if (err) return <p className="error">{err}</p>
  if (bean === undefined) return <p className="muted">불러오는 중…</p>
  if (!bean) return <p className="muted">원두를 찾을 수 없습니다.</p>
  const info: [string, string][] = [
    ['로스터리', bean.roaster], ['원산지', countryText(bean)], ['지역', bean.region], ['농장', bean.farm],
    ['고도', bean.altitude], ['품종', bean.variety], ['가공', bean.process], ['로스팅', bean.roastLevel],
  ]
  return (
    <section>
      <BackLink href={back}>{own ? '내 원두' : '원두 목록'}</BackLink>
      {editing && <EditBeanDialog uid={uid} bean={bean} onClose={() => setEditing(false)} />}
      {calibrating && <CalibrateDialog uid={uid} me={me} bean={bean} brew={calibrating} onClose={() => setCalibrating(null)} />}
      <div className="titlebar">
        <h2>{bean.name} {bean.isBlend && <span className="pill">블렌드</span>}</h2>
        {own ? <button onClick={() => setEditing(true)}>편집</button> : <button onClick={copy} disabled={copying}>{copying ? '가져오는 중…' : '내 원두로 가져오기'}</button>}
      </div>
      <p className="muted">{[bean.roaster, countryText(bean)].filter(Boolean).join(' · ')}</p>
      <RoastBar level={bean.roastLevel} />
      {bean.cupNotes.length > 0 && <div className="chips">{bean.cupNotes.map((n) => <span key={n} className="pill"><i className="dot" style={{ background: flavorColor(n) }} />{n}</span>)}</div>}

      <Recipes bean={bean} initial={serving === 'hot' ? false : serving === 'iced' ? true : undefined} onCalibrate={setCalibrating}
        onRestore={own ? (b) => saveBeans(uid, [restoreBrew(bean, b)]) : undefined} />

      {bean.memo && (
        <div className="card">
          <h3 className="cardtitle">메모</h3>
          <div className="memo" dangerouslySetInnerHTML={{ __html: memoHtml(bean.memo) }} />
        </div>
      )}
      <div className="card">
        <h3 className="cardtitle">원산지</h3>
        <dl className="info">
          {info.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
          {/^https?:\/\//.test(bean.url) && URL.canParse(bean.url) && <div><dt>판매 페이지</dt><dd><a href={bean.url} target="_blank" rel="noreferrer">{new URL(bean.url).host}</a></dd></div>}
        </dl>
      </div>
      {own && (
        <p className="muted small"><button className="link danger" onClick={remove}>이 원두 삭제</button></p>
      )}
    </section>
  )
}

type CardActions = { onCalibrate?: (b: Brew) => void; onRestore?: (b: Brew) => Promise<void> }

export function Recipes({ bean, initial, ...act }: { bean: Bean; initial?: boolean } & CardActions) {
  const servings = ([true, false] as const).filter((iced) => recipeCards(bean, iced).length)
  const [iced, setIced] = useState<boolean>(initial !== undefined && servings.includes(initial as never) ? initial : servings[0] ?? true)
  if (!servings.length) return <p className="muted">레시피가 없습니다.</p>
  const cards = recipeCards(bean, iced)
  return (
    <div className="recipes">
      <div className="tabs">
        {servings.map((s) => (
          <button key={String(s)} className={`tab ${s ? 'iced' : 'hot'} ${s === iced ? 'on' : ''}`} aria-pressed={s === iced} onClick={() => setIced(s)}>
            {s ? 'ICED' : 'HOT'}
          </button>
        ))}
      </div>
      {cards.map((b) => <RecipeCard key={b.uuid} bean={bean} first={b} {...act} />)}
    </div>
  )
}

const when = (iso: string) => new Date(iso).toLocaleString('ko-KR', { month: 'numeric', day: 'numeric', hour: 'numeric', minute: '2-digit' })

/**
 * onCalibrate가 있으면 'AI 맛 보정' — 지금 고른 드리퍼의 레시피로(팀원 원두면 결과를 내 원두로 가져감).
 * 같은 자리 레시피가 둘 이상이면 '보정 기록' — 눌러서 옛 버전을 보고, onRestore(내 원두)면 그 버전을 ★로 되돌림
 */
function RecipeCard({ bean, first, onCalibrate, onRestore }: { bean: Bean; first: Brew } & CardActions) {
  const siblings = dripperSiblings(bean, first)
  const [method, setMethod] = useState(first.method)
  const cur = siblings.find((b) => b.method === method) ?? first
  const history = slotHistory(bean, cur)
  const [viewing, setViewing] = useState('')
  const brew = history.find((b) => b.uuid === viewing) ?? cur   // 다른 드리퍼로 바꾸면 못 찾아서 지금 레시피로
  const past = brew.uuid !== cur.uuid
  const [restoring, setRestoring] = useState(false)
  const restore = async () => {
    setRestoring(true)
    try { await onRestore!(brew); setViewing('') } catch (e: any) { alert(`되돌리지 못했습니다: ${e.message ?? e}`) }
    setRestoring(false)
  }
  const [showNotes, setShowNotes] = useState(false)
  const cond: [string, string | null][] = [
    ['원두', brew.doseGrams !== null ? gramsText(brew.doseGrams) : null],
    ['물', brew.waterGrams !== null ? gramsText(brew.waterGrams) : null],
    ['얼음', brew.isIced && brew.iceGrams !== null ? gramsText(brew.iceGrams) : null],
    ['온도', brew.waterTempC !== null ? `${brew.waterTempC}℃` : null],
    ['비율', ratioText(brew.doseGrams, brew.waterGrams)],
    ['최종', brew.isIced ? finalRatioText(brew) : null],
    ['시간', brew.time || null],
  ]
  const last = brew.steps.at(-1)
  return (
    <div className="card recipe">
      {siblings.length > 1 && (
        <div className="seg">
          {siblings.map((s) => (
            <button key={s.uuid} className={s.method === brew.method ? 'on' : ''} aria-pressed={s.method === brew.method} onClick={() => setMethod(s.method)}>{s.method}</button>
          ))}
        </div>
      )}
      {past && (
        <div className="banner small">
          <span>지난 레시피를 보는 중</span>
          {onRestore && <button className="primary" onClick={restore} disabled={restoring}>{restoring ? '되돌리는 중…' : '이 레시피로 되돌리기'}</button>}
          <button className="link" onClick={() => setViewing('')}>지금 레시피 보기</button>
        </div>
      )}
      <div className="head">
        <span className={`badge ${brew.isIced ? 'iced' : 'hot'}`}>{brew.isIced ? 'ICED' : 'HOT'}</span>
        <b>{brew.method}{brew.variant && ` · ${brew.variant}`}</b>
        {past ? <span className="muted small">{historyLabel(brew, history.indexOf(brew))} · {when(brew.date)}</span>
          : brew.isFavorite ? <span className="star">★ 기준 레시피</span> : <span className="muted small">최근 기록</span>}
        {brew.rating > 0 && <Stars rating={brew.rating} />}
      </div>
      <dl className="cond">
        {cond.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
      </dl>
      {brew.grind && <div className="chips">{grindParts(brew.grind).map((g) => <span key={g} className="pill grind">{g}</span>)}</div>}
      <ol className="steps">
        {brew.steps.map((s, i) => {
          const [flow, rest] = flowSplit(s.note)
          const pour = i === 0 || s.grams > brew.steps[i - 1].grams
          return (
            <li key={i}>
              <span className="t">{timeText(s.atSeconds)}</span>
              <span className={`g ${pour ? '' : 'muted'}`}>{gramsText(s.grams)}</span>
              <span className="n">{flow && <span className="pill flow">{flow}</span>}{rest}</span>
            </li>
          )
        })}
        {last && brew.time && brew.time !== timeText(last.atSeconds) && !/제거|종료/.test(last.note) && (
          <li><span className="t">{brew.time}</span><span className="g muted">{gramsText(last.grams)}</span><span className="n muted">추출 종료</span></li>
        )}
      </ol>
      {brew.notes && (
        <>
          <div className={`memo muted ${showNotes ? '' : 'clamp'}`} dangerouslySetInnerHTML={{ __html: memoHtml(brew.notes) }} />
          <button className="link more" onClick={() => setShowNotes(!showNotes)}>{showNotes ? '접기' : '더 보기'}</button>
        </>
      )}
      {history.length > 1 && (
        <details className="history">
          <summary>보정 기록 {history.length}개</summary>
          <ol>
            {history.map((h, i) => (
              <li key={h.uuid}>
                <button className={`link ${h.uuid === brew.uuid ? 'on' : ''}`} aria-current={h.uuid === brew.uuid}
                  onClick={(e) => { setViewing(h.uuid); e.currentTarget.closest('.card')?.scrollIntoView({ behavior: 'smooth', block: 'start' }) }}>
                  {historyLabel(h, i)}
                </button>
                <span className="muted small">{when(h.date)}</span>
                {h.uuid === cur.uuid && <span className="star">{cur.isFavorite ? '★ ' : ''}지금</span>}
                {h.rating > 0 && <Stars rating={h.rating} />}
              </li>
            ))}
          </ol>
        </details>
      )}
      {onCalibrate && !past && <button className="calibrate" onClick={() => onCalibrate(brew)}>✨ AI 맛 보정</button>}
    </div>
  )
}

/** 평점 ★ 5개 — 앱 Stars와 같게 채운 별은 빨강, 빈 별은 선 색 */
export function Stars({ rating }: { rating: number }) {
  const n = Math.max(0, Math.min(5, rating))
  return <span className="stars" aria-label={`평점 ${n}점`}>{[1, 2, 3, 4, 5].map((i) => <i key={i} className={i <= n ? 'on' : ''}>★</i>)}</span>
}

/** 목록 행 컵노트: 색 점(최대 8개) + 앞 3개 이름 — 앱 BeanRow와 같게 */
export function FlavorDots({ notes }: { notes: string[] }) {
  if (!notes.length) return null
  return (
    <span className="small block notes">
      <span className="dots">{notes.slice(0, 8).map((n) => <i key={n} className="dot" style={{ background: flavorColor(n) }} />)}</span>
      {notes.slice(0, 3).join(', ')}
    </span>
  )
}
