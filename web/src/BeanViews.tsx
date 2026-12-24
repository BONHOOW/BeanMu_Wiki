import { type ReactNode, useEffect, useState } from 'react'
import { BackLink, friendly, toast, useLive, useLoad, useTitle } from './App'
import { BrewDialog, CalibrateDialog, EditBeanDialog, ErrorText, Sheet } from './BeanDialogs'
import { deleteBean, getMember, listBeans, saveBeans, saveMark, watchBean, watchEquipment, watchMarks } from './firebase'
import { flavorColor } from './flavors'
import { openImport } from './ImportPage'
import {
  type Bean, type Brew, type Equipment, GRINDERS, type Mark, type Marks, ORIGINAL, type Portion, STRENGTHS, amount, applyPortion, brewLog, copyBean, newBrew, doseCap, fixesRatio, isOriginal, countryText, dripperSiblings, finalRatioText, flowSplit, gramsText, historyLabel, memoHtml,
  ratioNote, ratioText, recipeCards, recipeChanges, restoreBrew, roastColor, roastIndex, sameBean, sharedRecipes, slotHistory, splitGrind, timeText, totalGrams,
} from './model'

/** 마지막으로 고른 서빙·드리퍼(이 브라우저만) — 원두를 열 때마다 NEO 스위치를 다시 고르던 것. 저장이 막힌 브라우저면 그냥 첫 번째 */
const remembered = (k: string) => { try { return localStorage.getItem(`bmw.${k}`) } catch { return null } }
const remember = (k: string, v: string) => { try { localStorage.setItem(`bmw.${k}`, v) } catch { /* 사생활 보호 모드 */ } }

export function RoastBar({ level }: { level: string }) {
  const i = roastIndex(level)
  if (i < 0) return null
  const filled = Math.ceil(((i + 1) * 5) / 7)   // 7단계 → 5칸, 앱 RoastBar와 같은 올림
  return (
    <span className="roast" title={level} role="img" aria-label={`배전도 ${level}`}>
      {[0, 1, 2, 3, 4].map((k) => <i key={k} className={k < filled ? 'on' : undefined} style={{ background: k < filled ? roastColor(level) : undefined }} />)}
      <span className="small muted" aria-hidden>{level}</span>
    </span>
  )
}

export function BeanDetail({ uid, me, beanId, own, serving }: { uid: string; me: string; beanId: string; own: boolean; serving: string | null }) {
  const [bean, err] = useLive<Bean | null>((next, fail) => watchBean(uid, beanId, next, fail), [uid, beanId])
  const [equipment] = useLive<Equipment>(watchEquipment(me), [me])   // 카드의 분쇄 값은 '내' 그라인더 먼저 — 팀원 원두를 볼 때도
  const [marks] = useLive<Marks>(watchMarks(uid), [uid])
  const [owner, setOwner] = useState('')
  useEffect(() => { if (!own) getMember(uid).then((m) => setOwner(m?.name ?? '')).catch(() => {}) }, [uid, own])
  useTitle(bean?.name)
  const [editing, setEditing] = useState(false)
  const [calibrating, setCalibrating] = useState<Brew | null>(null)
  const [copying, setCopying] = useState(false)
  const [brewing, setBrewing] = useState<{ brew: Brew; isNew: boolean } | null>(null)
  const back = own ? '#/' : `#/m/${uid}`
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
      <BackLink href={back}>{own ? '내 원두' : owner ? `${owner}의 원두` : '원두 목록'}</BackLink>
      {editing && <EditBeanDialog uid={uid} bean={bean} onClose={() => setEditing(false)} />}
      {calibrating && <CalibrateDialog uid={uid} me={me} bean={bean} brew={calibrating} onClose={() => setCalibrating(null)} />}
      {brewing && <BrewDialog uid={uid} bean={bean} brew={brewing.brew} isNew={brewing.isNew} onClose={() => setBrewing(null)} />}
      {copying && <CopyDialog me={me} bean={bean} owner={owner} onClose={() => setCopying(false)} />}
      <div className="titlebar">
        <h2>{bean.name} {bean.isBlend && <span className="pill">블렌드</span>}</h2>
        {own ? <button onClick={() => setEditing(true)}>편집</button> : <button onClick={() => setCopying(true)}>내 원두로 가져오기</button>}
      </div>
      {/* 팀원 원두는 주인 이름부터 — 앞 화면을 기억해야 누구 원두인지 알던 것. 배전도는 같은 줄(폰에서 레시피 단계가 첫 화면에 들게) */}
      <p className="beanmeta muted">
        <span>{[!own && owner && `${owner} 님의 원두`, bean.roaster, countryText(bean)].filter(Boolean).join(' · ')}</span>
        <RoastBar level={bean.roastLevel} />
      </p>
      {bean.cupNotes.length > 0 && <div className="chips">{bean.cupNotes.map((n) => <span key={n} className="pill"><i className="dot" style={{ background: flavorColor(n) }} />{n}</span>)}</div>}
      {own ? <MarkBar mark={marks && (marks[beanId] ?? { liked: false, score: 0 })} onChange={(c) => saveMark(uid, beanId, c).catch((e) => toast(`저장하지 못했습니다: ${friendly(e)}`))} />
        : marks?.[beanId] && <p className="marks"><MarkBadge mark={marks[beanId]} /></p>}

      <Recipes bean={bean} initial={serving === 'hot' ? false : serving === 'iced' ? true : undefined} onCalibrate={setCalibrating}
        myGrinders={equipment?.grinders} empty={<NoRecipes own={own} />}
        onRestore={own ? (b) => saveBeans(uid, [restoreBrew(bean, b)]) : undefined}
        onLog={own ? (b) => setBrewing({ brew: newBrew(bean, b), isNew: true }) : undefined}
        onEdit={own ? (b) => setBrewing({ brew: b, isNew: false }) : undefined} />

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
      <BrewLog bean={bean} onEdit={own ? (b) => setBrewing({ brew: b, isNew: false }) : undefined}
        onAdd={own ? () => { const iced = remembered('serving') !== 'hot'; setBrewing({ brew: newBrew(bean, recipeCards(bean, iced)[0] ?? recipeCards(bean, !iced)[0]), isNew: true }) } : undefined} />
      {own && (
        <p className="muted small"><button className="link danger" onClick={remove}>이 원두 삭제</button></p>
      )}
    </section>
  )
}

/** 팀원 원두 → 내 원두 확인(보이는 레시피만, 팀원 평점은 빼고). 같은 이름이 있으면 그 원두에 레시피만 더함 — 시스템 confirm 3줄이던 것 */
function CopyDialog({ me, bean, owner, onClose }: { me: string; bean: Bean; owner: string; onClose: () => void }) {
  const [mine, err] = useLoad(() => listBeans(me), [me])
  const [busy, setBusy] = useState(false)
  const [saveErr, setSaveErr] = useState('')
  const has = mine && sameBean(mine, bean.name), n = sharedRecipes(bean).length
  const go = async () => {
    if (!mine) return
    setBusy(true); setSaveErr('')
    try {
      const next = copyBean(mine, bean, sharedRecipes(bean))
      await saveBeans(me, [next])
      onClose()
      location.hash = `#/m/${me}/b/${next.id}`
      toast(has ? `내 '${has.name}'에 레시피 ${n}개를 더했어요` : '내 원두로 가져왔어요')
    } catch (e) { setSaveErr(`가져오지 못했습니다: ${friendly(e)}`); setBusy(false) }
  }
  return (
    <Sheet title="내 원두로 가져오기" sub={bean.name} busy={busy} onClose={onClose}>
      {err ? <p className="error">{err}</p> : !mine ? <p className="muted">내 원두를 확인하는 중…</p> : (
        <ul className="facts">
          {has ? <>
            <li>내 원두 <b>{has.name}</b>에 레시피 <b>{n}개</b>를 더합니다. 내 원두 정보·메모는 그대로입니다.</li>
            <li>같은 서빙·드리퍼에 내 ★ 기준 레시피가 있으면 지우지 않고 기록으로 돌립니다.</li>
          </> : <>
            <li>원두 정보·메모와 레시피 <b>{n}개</b>를 내 원두로 복사합니다.</li>
            <li>팀원의 평점과 마셔 본 기록은 가져오지 않습니다.</li>
          </>}
          <li>{owner || '팀원'} 님의 원두는 바뀌지 않습니다.</li>
        </ul>
      )}
      {saveErr && <ErrorText text={saveErr} />}
      <div className="sheet-foot end">
        <button onClick={onClose} disabled={busy}>취소</button>
        <button className="primary" onClick={go} disabled={busy || !mine}>{busy ? '가져오는 중…' : '가져오기'}</button>
      </div>
    </Sheet>
  )
}

/** 레시피 없는 원두: 다음 할 일을 바로(‘레시피가 없습니다.’ 한 줄에서 길이 끊기던 것) */
function NoRecipes({ own }: { own: boolean }) {
  if (!own) return <div className="card empty">아직 레시피가 없는 원두예요.</div>
  const ai = () => { addEventListener('hashchange', () => openImport('ai'), { once: true }); location.hash = '#/' }   // AI 창은 홈에서 열림(App AiPill과 같음)
  return (
    <div className="card empty">
      <p>아직 레시피가 없어요. 판매 페이지 링크나 봉투 사진을 넣으면 AI가 내 장비에 맞춰 레시피를 만들어 줍니다.</p>
      <div className="inline">
        <button className="primary" onClick={ai}>AI로 레시피 만들기</button>
        <a className="button" href="#/guide">가이드 보기</a>
      </div>
    </div>
  )
}

/**
 * 추출하는 2~3분 동안 폰 화면이 꺼지지 않게(Screen Wake Lock) — 젖은 손으로 잠금을 다시 풀던 것. 터치 기기·지원 브라우저에서만 보임.
 * 다른 앱·탭으로 가면 브라우저가 풀어서, 돌아오면 다시 잡는다
 */
function KeepAwake() {
  const [on, setOn] = useState(false)
  useEffect(() => {
    if (!on) return
    let lock: WakeLockSentinel | undefined, dead = false
    const grab = () => {
      if (document.visibilityState !== 'visible') return
      navigator.wakeLock.request('screen').then((l) => { if (dead) l.release(); else lock = l }).catch(() => setOn(false))
    }
    grab()
    document.addEventListener('visibilitychange', grab)
    return () => { dead = true; lock?.release().catch(() => {}); document.removeEventListener('visibilitychange', grab) }
  }, [on])
  if (!('wakeLock' in navigator) || !matchMedia('(pointer: coarse)').matches) return null
  return <button className={`tab awake ${on ? 'on' : ''}`} aria-pressed={on} onClick={() => setOn(!on)}>{on ? '화면 켜 둠' : '화면 켜 두기'}</button>
}

type CardActions = { onCalibrate?: (b: Brew) => void; onRestore?: (b: Brew) => Promise<void>; onLog?: (b: Brew) => void; onEdit?: (b: Brew) => void; myGrinders?: string[] }

export function Recipes({ bean, initial, empty, ...act }: { bean: Bean; initial?: boolean; empty?: ReactNode } & CardActions) {
  const servings = ([true, false] as const).filter((iced) => recipeCards(bean, iced).length)
  const [picked, setPicked] = useState<boolean | undefined>(() => {
    const saved = remembered('serving')
    return initial ?? (saved === 'iced' ? true : saved === 'hot' ? false : undefined)
  })
  if (!servings.length) return <>{empty}</>
  const iced = picked !== undefined && servings.includes(picked as never) ? picked : servings[0]
  const pick = (s: boolean) => { setPicked(s); remember('serving', s ? 'iced' : 'hot') }
  return (
    <div className="recipes">
      <div className="tabs">
        {/* 서빙이 하나면 탭 대신 카드의 ICED/HOT 배지로 */}
        {servings.length > 1 && servings.map((s) => (
          <button key={String(s)} className={`tab ${s ? 'iced' : 'hot'} ${s === iced ? 'on' : ''}`} aria-pressed={s === iced} onClick={() => pick(s)}>
            {s ? 'ICED' : 'HOT'}
          </button>
        ))}
        <KeepAwake />
      </div>
      {recipeCards(bean, iced).map((b) => <RecipeCard key={b.uuid} bean={bean} first={b} showServing={servings.length === 1} {...act} />)}
    </div>
  )
}

const when = (iso: string) => new Date(iso).toLocaleString('ko-KR', { month: 'numeric', day: 'numeric', hour: 'numeric', minute: '2-digit' })

/**
 * onCalibrate가 있으면 'AI 맛 보정' — 지금 고른 드리퍼의 레시피로(팀원 원두면 결과를 내 원두로 가져감).
 * 같은 자리 레시피가 둘 이상이면 '레시피 기록'(보정·직접 남긴 기록 — 2026-12-24 '보정 기록'에서 바꿈) — 눌러서 옛 버전을 보고, onRestore(내 원두)면 그 버전을 ★로 되돌림
 */
function RecipeCard({ bean, first, showServing, myGrinders, onCalibrate, onRestore, onLog, onEdit }: { bean: Bean; first: Brew; showServing: boolean } & CardActions) {
  const siblings = dripperSiblings(bean, first)
  const [method, setMethod] = useState(() => { const m = remembered('dripper'); return m && siblings.some((s) => s.method === m) ? m : first.method })
  const cur = siblings.find((b) => b.method === method) ?? first
  const history = slotHistory(bean, cur)
  const [viewing, setViewing] = useState('')
  const brew = history.find((b) => b.uuid === viewing) ?? cur   // 다른 드리퍼로 바꾸면 못 찾아서 지금 레시피로
  const past = brew.uuid !== cur.uuid
  const [restoring, setRestoring] = useState(false)
  const restore = async () => {
    setRestoring(true)
    try { await onRestore!(brew); setViewing(''); toast(`${historyLabel(brew, history.indexOf(brew))}으로 되돌렸어요 · 이제 ★ 기준 레시피`) }
    catch (e) { alert(`되돌리지 못했습니다: ${friendly(e)}`) }
    setRestoring(false)
  }
  const [portion, setPortion] = useState(ORIGINAL)
  const plan = applyPortion(brew, portion)   // 보이는 양만 — 보정·되돌리기·비교는 원래 레시피(brew)로
  const [showNotes, setShowNotes] = useState(false)
  const [moreGrind, setMoreGrind] = useState(false)
  const grind = splitGrind(brew.grind, myGrinders ?? GRINDERS)
  const diff = past ? recipeChanges(cur, brew) : []   // 지난 버전이 지금과 무엇이 다른지 — 기억으로 비교하던 것
  const label = [siblings.length === 1 && brew.method, plan.variant].filter(Boolean).join(' · ')   // 드리퍼 탭이 이미 말하면 되풀이하지 않음
  const cond: [string, string | null][] = [
    ['원두', plan.doseGrams !== null ? gramsText(plan.doseGrams) : null],
    ['물', plan.waterGrams !== null ? gramsText(plan.waterGrams) : null],
    ['얼음', plan.isIced && plan.iceGrams !== null ? gramsText(plan.iceGrams) : null],
    ['온도', plan.waterTempC !== null ? `${plan.waterTempC}℃` : null],
    ['비율', ratioText(plan.doseGrams, plan.waterGrams)],
    ['최종', plan.isIced ? finalRatioText(plan) : null],
    ['시간', brew.time || null],
  ]
  const last = plan.steps.at(-1)
  return (
    <div className="card recipe">
      {siblings.length > 1 && (
        <div className="seg">
          {siblings.map((s) => (
            <button key={s.uuid} className={s.method === brew.method ? 'on' : ''} aria-pressed={s.method === brew.method}
              onClick={() => { setMethod(s.method); remember('dripper', s.method) }}>{s.method}</button>
          ))}
        </div>
      )}
      {past && (
        <div className="past">
          <p><b>지난 레시피를 보는 중</b> · {historyLabel(brew, history.indexOf(brew))} · {when(brew.date)}</p>
          {diff.length > 0 && <p className="small">지금과 다른 점: {diff.map(([k, now, then]) => (k === '단계' ? '붓는 단계' : `${k} ${then} (지금 ${now})`)).join(' · ')}</p>}
          <div className="inline">
            {onRestore && <button className="primary sm" onClick={restore} disabled={restoring}>{restoring ? '되돌리는 중…' : '이 레시피로 되돌리기'}</button>}
            <button className="sm" onClick={() => setViewing('')}>지금 레시피 보기</button>
          </div>
        </div>
      )}
      {(showServing || label || !past || brew.rating > 0) && (
        <div className="head">
          {showServing && <span className={`badge ${brew.isIced ? 'iced' : 'hot'}`}>{brew.isIced ? 'ICED' : 'HOT'}</span>}
          {label && <b>{label}</b>}
          {!past && (brew.isFavorite ? <span className="star"><i aria-hidden>★</i> 기준 레시피</span> : <span className="muted small">최근 기록</span>)}
          {brew.rating > 0 && <Stars rating={brew.rating} />}
        </div>
      )}
      <dl className="cond">
        {cond.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
      </dl>
      {/* 내 그라인더 값만 크게, 나머지는 접음 — 칩 5개 중 내 것을 찾다 옆 값을 읽던 것(내 장비가 기본값이면 전부) */}
      {brew.grind && (
        <div className="chips">
          {grind.mine.map((g) => <span key={g} className={`pill grind ${grind.others.length ? 'mine' : ''}`}>{g}</span>)}
          {grind.others.length > 0 && (moreGrind
            ? grind.others.map((g) => <span key={g} className="pill grind">{g}</span>)
            : <button className="link more-grind" onClick={() => setMoreGrind(true)}>다른 그라인더 {grind.others.length}</button>)}
        </div>
      )}
      <PortionPicker brew={brew} plan={plan} portion={portion} onChange={setPortion} />
      <ol className="steps">
        {plan.steps.map((s, i) => {
          const [flow, rest] = flowSplit(s.note)
          const pour = i === 0 || s.grams > plan.steps[i - 1].grams
          return (
            <li key={i}>
              <span className="t">{timeText(s.atSeconds)}</span>
              <span className={`g ${pour ? '' : 'muted'}`}>{gramsText(s.grams)}{!pour && <span className="sr"> (붓지 않음)</span>}</span>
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
          {!isOriginal(portion) && <p className="muted small">노트에 적힌 g은 원래 레시피 기준이에요</p>}
          <div className={`memo muted ${showNotes ? '' : 'clamp'}`} dangerouslySetInnerHTML={{ __html: memoHtml(brew.notes) }} />
          <button className="link more" onClick={() => setShowNotes(!showNotes)}>{showNotes ? '접기' : '더 보기'}</button>
        </>
      )}
      {history.length > 1 && (
        <details className="history">
          <summary>레시피 기록 {history.length}개 <span className="muted">· 지금 {historyLabel(cur, history.indexOf(cur))}</span></summary>
          <ol>
            {history.map((h, i) => (
              <li key={h.uuid}>
                <button className={`link ${h.uuid === brew.uuid ? 'on' : ''}`} aria-current={h.uuid === brew.uuid}
                  onClick={(e) => { setViewing(h.uuid); e.currentTarget.closest('.card')?.scrollIntoView({ behavior: 'smooth', block: 'start' }) }}>
                  {historyLabel(h, i)}
                </button>
                <span className="muted small">{when(h.date)}</span>
                {h.uuid === cur.uuid && <span className="star">{cur.isFavorite && <i aria-hidden>★ </i>}지금</span>}
                {h.rating > 0 && <Stars rating={h.rating} />}
              </li>
            ))}
          </ol>
        </details>
      )}
      {onCalibrate && !past && <button className="calibrate" onClick={() => onCalibrate(brew)}>✨ AI 맛 보정</button>}
      {/* 내려 마신 것을 기록으로 · 레시피를 직접 고치기 — 2026-12-24 팀원 피드백. 기록하기는 앱처럼 용량·농도를 바꾼 양(plan, 새 uuid를 받음), 편집은 원래 레시피(brew) — plan은 uuid가 같은 보기용 사본 */}
      {onLog && onEdit && (
        <div className="card-actions">
          <button onClick={() => onLog(plan)}>기록하기</button>
          <button onClick={() => onEdit(brew)}>{brew.isFavorite ? '레시피 편집' : '이 기록 편집'}</button>
        </div>
      )}
    </div>
  )
}

/** 마실 양·원두를 직접 적으면 물·얼음·단계 g를 다시 계산(사용자 요청 2026-12-16). 앱 PortionPicker와 같은 구성, 저장하지 않음 */
function PortionPicker({ brew, plan, portion, onChange }: { brew: Brew; plan: Brew; portion: Portion; onChange: (p: Portion) => void }) {
  const [open, setOpen] = useState(false)   // 입력 칸은 평소 접어 둠(사용자 요청 2026-12-16), 농도는 늘 보임
  const total = totalGrams(plan), fixed = fixesRatio(portion)
  const field = (key: 'ml' | 'dose', label: string, unit: string, now: number | null) => (
    <label>
      <span>{label}</span>
      <span className="unit"><input inputMode="decimal" autoComplete="off" maxLength={6} value={portion[key]} placeholder={now === null ? '—' : String(Math.round(now * 10) / 10)}
        onChange={(e) => onChange({ ...portion, [key]: e.target.value })} /><i>{unit}</i></span>
    </label>
  )
  const warn = amount(portion.ml) !== null && totalGrams(brew) === null ? (brew.isIced ? '이 레시피엔 얼음 g가 없어 용량 계산을 못 해요' : '물 양이 없는 레시피는 용량 계산을 못 해요')
    : !isOriginal(portion) && (plan.doseGrams ?? 0) > doseCap(brew.method) ? `⚠️ ${brew.method}에는 원두 ${doseCap(brew.method)}g까지가 알맞아요 — 두 번 나눠 내리세요` : null
  const note = ratioNote(brew, plan)
  const bypass = !plan.isIced && total !== null ? total - plan.waterGrams! : 0   // 위 '물'엔 안 들어가는 온수 — 450을 적었는데 물 360g만 보이던 것
  return (
    <div className="portion">
      <button className="link more" aria-expanded={open} onClick={() => setOpen(!open)}>{open ? '입력 칸 접기' : '용량·원두 직접 입력'}</button>
      {open && <div className="amounts">{field('ml', '용량', 'ml', total)}{field('dose', '원두', 'g', plan.doseGrams)}</div>}
      <div className="seg" role="group" aria-label="농도">
        {STRENGTHS.map(([k, label]) => {
          const on = (fixed ? 'normal' : portion.strength) === k
          return <button key={k} className={on ? 'on' : ''} aria-pressed={on} disabled={fixed} onClick={() => onChange({ ...portion, strength: k })}>{k === 'normal' ? '기본 농도' : label}</button>
        })}
      </div>
      <div aria-live="polite">
        {bypass > 0 && !isOriginal(portion) && <p className="muted small">{gramsText(total!)} = 물 {gramsText(plan.waterGrams!)} + 바이패스 온수 {gramsText(bypass)}</p>}
        {note && <p className="muted small">{note}</p>}
        {warn && <p className="small">{warn}</p>}
      </div>
      {!isOriginal(portion) && <button className="link more" onClick={() => onChange(ORIGINAL)}>레시피대로 되돌리기</button>}
    </div>
  )
}

/**
 * 내려 마신 기록(★ 레시피는 위 카드에 있으니 빼고, 최근 것 먼저) — 사용자 2026-12-24: ★까지 넣으면 위 카드와 똑같아 보임.
 * AI 보정·다시 가져오기로 ★가 떨어진 옛 레시피도 ★가 없어서 여기 보임. onEdit가 있으면(내 원두) 눌러서 편집
 */
function BrewLog({ bean, onAdd, onEdit }: { bean: Bean; onAdd?: () => void; onEdit?: (b: Brew) => void }) {
  const log = brewLog(bean).filter((b) => !b.isFavorite)
  const row = (b: Brew) => (
    <>
      <span className="head">
        <b>{b.method}{b.variant && ` · ${b.variant}`}</b>
        <span className={`badge ${b.isIced ? 'iced' : 'hot'}`}>{b.isIced ? 'ICED' : 'HOT'}</span>
        {b.rating > 0 && <Stars rating={b.rating} />}
      </span>
      <span className="muted small block">{[new Date(b.date).toLocaleDateString('ko-KR', { month: 'numeric', day: 'numeric' }), ratioText(b.doseGrams, b.waterGrams), b.time].filter(Boolean).join(' · ')}</span>
      {b.notes && <span className="muted small block clip">{b.notes.replace(/\*\*/g, '')}</span>}
    </>
  )
  return (
    <div className="card">
      <div className="titlebar">
        <h3 className="cardtitle">추출 기록 {log.length}</h3>
        {onAdd && <button className="sm" onClick={onAdd}>+ 기록 추가</button>}
      </div>
      {log.length ? (
        <ul className="brewlog">{log.map((b) => <li key={b.uuid}>{onEdit ? <button onClick={() => onEdit(b)}>{row(b)}</button> : <div>{row(b)}</div>}</li>)}</ul>
      ) : <p className="muted small">아직 기록이 없어요.{onAdd && ' 내려 마신 뒤 레시피 카드의 기록하기로 날짜·평점·맛 메모를 남기면 여기에 쌓입니다.'}</p>}
    </div>
  )
}

const Heart = ({ on }: { on: boolean }) => (
  <svg className={`heart ${on ? 'on' : ''}`} viewBox="0 0 24 24" aria-hidden><path d="M12 20.5 4.6 13a5 5 0 0 1 7.4-6.7A5 5 0 0 1 19.4 13z" /></svg>
)

/** 내 원두의 별점·즐겨찾기. 같은 별을 다시 누르면 별점 지움. mark가 없으면(불러오는 중) 누르지 못함 */
function MarkBar({ mark, onChange }: { mark?: Mark; onChange: (c: Partial<Mark>) => void }) {
  const score = mark?.score ?? 0, liked = mark?.liked ?? false
  return (
    <div className="marks">
      <span className="field">별점
        <span className="rate" role="group" aria-label={score ? `원두 별점 ${score}점` : '원두 별점 없음'}>
          {[1, 2, 3, 4, 5].map((n) => (
            <button key={n} disabled={!mark} aria-pressed={score === n} aria-label={score === n ? `${n}점, 다시 누르면 지움` : `${n}점`} className={n <= score ? 'on' : ''}
              onClick={() => onChange({ score: score === n ? 0 : n })}>★</button>
          ))}
        </span>
      </span>
      <button className="like" disabled={!mark} aria-pressed={liked} onClick={() => onChange({ liked: !liked })}><Heart on={liked} />즐겨찾기</button>
    </div>
  )
}

/** 목록·팀원 원두의 ♥ ★4 (표시가 없으면 아무것도 안 그림) */
export function MarkBadge({ mark }: { mark?: Mark }) {
  if (!mark || (!mark.liked && !mark.score)) return null
  return (
    <span className="mark">
      {mark.liked && <span role="img" aria-label="즐겨찾기"><Heart on /></span>}
      {mark.score > 0 && <span role="img" aria-label={`별점 ${mark.score}점`}><i>★</i>{mark.score}</span>}
    </span>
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
