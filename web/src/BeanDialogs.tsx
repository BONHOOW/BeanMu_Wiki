// 원두 문서의 창 두 개: 원두 정보 편집(앱 BeanFormView와 같은 항목, 사진 제외) · AI 맛 보정(앱 CalibrateSheet와 같은 흐름)
import { type ReactNode, useEffect, useRef, useState } from 'react'
import { friendly, toast, useLive } from './App'
import { aiResetText, countAiUse, listBeans, saveBeans, watchAiUsage, watchBeans } from './firebase'
import { FLAGS } from './flags'
import { AI_DAILY, useSeconds } from './ImportPage'
import {
  type Bean, type Brew, type BrewForm, type Feedback, BREW_METHODS, ROAST_LEVELS, TASTE_PRESETS, amount, applyCalibration, brewFromForm, calibrationNo, calibrationNote, calibrationText,
  copyCalibrated, finalRatioText, fitCalibration, formOf, memoHtml, numberCalibration, parseImport, ratioText, recipeChanges, removeBrew, timeText, upsertBrew,
} from './model'

/**
 * 가운데 카드(휴대폰은 아래 시트) 창 — ImportDialog와 같은 모양. busy면 닫기 막음.
 * dirty(입력이 바뀜)면 바깥 클릭은 무시하고 ✕·Esc는 확인 — 폰 시트 위쪽 어두운 띠를 스쳐 14칸 편집이 사라지던 것(2026-12-10 UX 진단)
 */
export function Sheet({ title, sub, busy, dirty, onClose, children }: { title: string; sub?: string; busy?: boolean; dirty?: boolean; onClose: () => void; children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => { ref.current?.showModal(); ref.current?.focus() }, [])   // 첫 버튼(닫기)이 아니라 창에 포커스
  const keep = () => busy || (dirty && !confirm('저장하지 않고 닫을까요? 입력한 내용이 사라집니다.'))
  return (
    <dialog ref={ref} className="sheet" tabIndex={-1} onClose={onClose} onCancel={(e) => keep() && e.preventDefault()}
      onClick={(e) => e.target === ref.current && !busy && !dirty && ref.current?.close()}>
      <div className="sheet-body">
        <div className="titlebar">
          <div><h2>{title}</h2>{sub && <p className="muted small">{sub}</p>}</div>
          <button className="close" onClick={() => !keep() && ref.current?.close()} disabled={busy} aria-label="닫기">✕</button>
        </div>
        {children}
      </div>
    </dialog>
  )
}

const FIELDS = ['roaster', 'country', 'region', 'farm', 'altitude', 'variety', 'process', 'url'] as const
const LABELS: Record<(typeof FIELDS)[number], string> = {
  roaster: '로스터리', country: '원산지', region: '지역', farm: '농장', altitude: '고도', variety: '품종', process: '가공', url: '판매 페이지',
}

/** 원두 정보 편집. 로스터리·원산지·품종·가공은 내 원두에 이미 있는 표기를 제안(분류가 갈리지 않게). 기록은 그대로 */
export function EditBeanDialog({ uid, bean, onClose }: { uid: string; bean: Bean; onClose: () => void }) {
  const [mine] = useLive<Bean[]>((next, fail) => watchBeans(uid, next, fail), [uid])
  const [f, setF] = useState<Record<string, string>>({ ...Object.fromEntries(FIELDS.map((k) => [k, bean[k]])), name: bean.name,
    roastLevel: bean.roastLevel, memo: bean.memo, cupNotes: bean.cupNotes.join(', ') })
  const [blend, setBlend] = useState(bean.isBlend)
  const [name0] = useState(() => JSON.stringify([f, blend]))   // 처음 값 — 바뀌었으면 닫을 때 확인
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState('')
  const set = (k: string) => (e: { target: { value: string } }) => setF((p) => ({ ...p, [k]: e.target.value }))
  const known = (k: 'roaster' | 'country' | 'variety' | 'process') =>
    [...new Set([...(mine ?? []).map((b) => b[k]), ...(k === 'country' ? Object.keys(FLAGS) : [])].filter(Boolean))].sort((a, b) => a.localeCompare(b, 'ko'))

  const save = async () => {
    const name = f.name.trim()
    if (!name) return setErr('원두 이름을 입력하세요')
    const seen = new Set<string>()
    const next: Bean = {
      ...bean, ...Object.fromEntries(FIELDS.map((k) => [k, f[k].trim()])), name, roastLevel: f.roastLevel, memo: f.memo, isBlend: blend,
      cupNotes: f.cupNotes.split(',').map((s) => s.trim()).filter((s) => s && !seen.has(s) && !!seen.add(s)),
      updatedAt: new Date().toISOString(),   // 앱 동기화(LWW)가 이 수정을 최신으로 보게
    }
    setBusy(true); setErr('')
    try { await saveBeans(uid, [next]); onClose(); toast('원두 정보를 저장했어요') } catch (e) { setErr(`저장하지 못했습니다: ${friendly(e)}`); setBusy(false) }
  }
  const dirty = name0 !== JSON.stringify([f, blend])

  return (
    <Sheet title="원두 편집" busy={busy} dirty={dirty} onClose={onClose}>
      <div className="form-grid">
        <label className="wide">원두 이름<input value={f.name} onChange={set('name')} /></label>
        {FIELDS.filter((k) => k !== 'url').map((k) => (
          <label key={k}>{LABELS[k]}
            <input value={f[k]} onChange={set(k)} list={k === 'roaster' || k === 'country' || k === 'variety' || k === 'process' ? `dl-${k}` : undefined}
              placeholder={k === 'country' ? '블렌드는 "콜롬비아 · 브라질"' : k === 'altitude' ? '예: 1,900~2,100m' : ''} />
          </label>
        ))}
        <label className="check"><input type="checkbox" checked={blend} onChange={(e) => setBlend(e.target.checked)} />블렌드</label>
        <fieldset className="wide">
          <legend>배전도</legend>
          <div className="checks">
            {[['', '모름'], ...ROAST_LEVELS.map(([n]) => [n, n]), ...(f.roastLevel && !ROAST_LEVELS.some(([n]) => n === f.roastLevel) ? [[f.roastLevel, f.roastLevel]] : [])].map(([v, label]) => (
              <label key={label}><input type="radio" name="roast" checked={f.roastLevel === v} onChange={() => setF((p) => ({ ...p, roastLevel: v }))} />{label}</label>
            ))}
          </div>
        </fieldset>
        <label className="wide"><span>컵노트 <span className="muted">(쉼표로 구분)</span></span><input value={f.cupNotes} onChange={set('cupNotes')} placeholder="자스민, 레몬, 홍차" /></label>
        <label className="wide">{LABELS.url}<input type="url" value={f.url} onChange={set('url')} placeholder="https://…" /></label>
        <label className="wide"><span>메모 <span className="muted">(**굵게** 쓸 수 있음)</span></span><textarea rows={6} value={f.memo} onChange={set('memo')} /></label>
      </div>
      {(['roaster', 'country', 'variety', 'process'] as const).map((k) => (
        <datalist key={k} id={`dl-${k}`}>{known(k).map((v) => <option key={v} value={v} />)}</datalist>
      ))}
      {err && <ErrorText text={err} />}
      <div className="sheet-foot end">
        <button onClick={onClose} disabled={busy}>취소</button>
        <button className="primary" onClick={save} disabled={busy}>{busy ? '저장하는 중…' : '저장'}</button>
      </div>
    </Sheet>
  )
}

/**
 * 추출 기록 · 레시피 편집 — 같은 기록(Brew)을 두 모양으로(2026-12-24 사용자: "추출기록이랑 레시피 편집이랑 똑같은거 아니야").
 * 기록(새 기록·★ 아닌 기록): 날짜·실제 시간·평점·맛 메모가 위, 레시피 숫자는 "다르게 내렸으면" 접힘, 기존 기록은 ★로 올리기.
 * 레시피(★ 편집): 레시피 숫자·메모만 — 날짜·평점·★ 칸 없음. 규칙은 앱 BrewFormView와 같음(model brewFromForm·upsertBrew).
 * bean은 살아 있는 문서라 저장 순간의 최신 문서에서 이 기록만 바꾼다(창을 열 때 잡은 사본을 통째로 쓰면 그 사이 앱·다른 탭의 변경이 지워짐)
 */
export function BrewDialog({ uid, bean, brew, isNew, onClose }: { uid: string; bean: Bean; brew: Brew; isNew: boolean; onClose: () => void }) {
  const recipe = !isNew && brew.isFavorite
  const [f, setF] = useState<BrewForm>(() => formOf(brew))
  const [start] = useState(() => JSON.stringify(f))
  const [more, setMore] = useState(recipe)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState('')
  const set = <K extends keyof BrewForm>(k: K, v: BrewForm[K]) => setF((p) => ({ ...p, [k]: v }))
  const text = (k: 'date' | 'method' | 'dose' | 'ice' | 'temp' | 'grind' | 'water' | 'time' | 'variant' | 'notes') => (e: { target: { value: string } }) => set(k, e.target.value)
  const parsed = brewFromForm(brew, f), ok = typeof parsed === 'string' ? null : parsed
  const ratio = ok && [ratioText(ok.doseGrams, ok.waterGrams), ok.isIced && finalRatioText(ok) && `최종 ${finalRatioText(ok)}`].filter(Boolean).join(' · ')
  const step = (i: number, k: 'at' | 'grams' | 'note') => (e: { target: { value: string } }) => set('steps', f.steps.map((s, j) => (j === i ? { ...s, [k]: e.target.value } : s)))
  const addStep = () => {   // 앱과 같게: 첫 단계는 블룸(원두 ×3), 이후는 앞 단계 +30초 / +60g
    const prev = ok?.steps.at(-1)
    set('steps', [...f.steps, prev ? { at: timeText(prev.atSeconds + 30), grams: String(prev.grams + 60), note: '' } : { at: '0:00', grams: String((amount(f.dose) ?? 15) * 3), note: '블룸' }])
  }
  const run = async (job: () => Promise<unknown>, done: string) => {
    setBusy(true); setErr('')
    try { await job(); onClose(); toast(done) } catch (e) { setErr(`저장하지 못했습니다: ${friendly(e)}`); setBusy(false) }
  }
  const save = (star = false) => {
    if (!ok) { setMore(true); return setErr(parsed as string) }   // 틀린 칸이 접힌 레시피 쪽일 수 있음
    run(() => saveBeans(uid, [upsertBrew(bean, star ? { ...ok, isFavorite: true } : ok)]),
      star ? '이 기록이 ★ 기준 레시피가 됐어요' : isNew ? '추출 기록을 남겼어요' : '저장했어요')
  }
  const remove = () => confirm(recipe ? '이 레시피를 삭제할까요? 앱에서도 사라집니다.' : '이 추출 기록을 삭제할까요? 앱에서도 사라집니다.')
    && run(() => saveBeans(uid, [removeBrew(bean, brew.uuid)], [brew.uuid]), recipe ? '레시피를 지웠어요' : '기록을 지웠어요')
  const methods = BREW_METHODS.includes(f.method) ? BREW_METHODS : [f.method, ...BREW_METHODS]
  const lastGrams = ok?.steps.at(-1)?.grams
  const slot = `${f.isIced ? 'ICED' : 'HOT'} · ${f.method}${f.variant ? ` · ${f.variant}` : ''}`
  const summary = [slot, ok?.doseGrams != null && `원두 ${ok.doseGrams}g`, ok?.waterGrams != null && `물 ${ok.waterGrams}g`, ok?.waterTempC != null && `${ok.waterTempC}℃`].filter(Boolean).join(' · ')

  const recipeFields = (
    <>
      <div className="seg" role="group" aria-label="서빙">
        {([[false, 'HOT'], [true, 'ICED']] as const).map(([v, label]) => (
          <button key={label} className={f.isIced === v ? 'on' : ''} aria-pressed={f.isIced === v} onClick={() => set('isIced', v)}>{label}</button>
        ))}
      </div>
      <div className="form-grid">
        <label>추출 방식<select value={f.method} onChange={text('method')}>{methods.map((m) => <option key={m}>{m}</option>)}</select></label>
        <label>변형 이름<input value={f.variant} onChange={text('variant')} placeholder="예: 연하게" /></label>
        <label>원두 (g)<input inputMode="decimal" value={f.dose} onChange={text('dose')} placeholder="15" /></label>
        {f.isIced && <label>얼음 (g)<input inputMode="decimal" value={f.ice} onChange={text('ice')} placeholder="120" /></label>}
        <label>물 온도 (℃)<input inputMode="numeric" value={f.temp} onChange={text('temp')} placeholder="92" /></label>
        <label className="wide">분쇄도<input value={f.grind} onChange={text('grind')} placeholder="코만단테 C40 24클릭 · 타임모어 C3S 14클릭" /></label>
        <fieldset>
          <legend>푸어 단계 <span className="muted">· 시작 시각 m:ss · 저울 누적 g · 메모</span></legend>
          <div className="steps-edit">
            {f.steps.map((s, i) => (
              <div key={i} className="step-row">
                <span className="muted small">{i + 1}</span>
                <input aria-label={`${i + 1}단계 시각`} inputMode="numeric" value={s.at} onChange={step(i, 'at')} placeholder="0:30" />
                <input aria-label={`${i + 1}단계 누적 g`} inputMode="decimal" value={s.grams} onChange={step(i, 'grams')} placeholder="g" />
                <input aria-label={`${i + 1}단계 메모`} value={s.note} onChange={step(i, 'note')} placeholder="블룸 · 나선형 푸어" />
                <button className="link danger" aria-label={`${i + 1}단계 빼기`} onClick={() => set('steps', f.steps.filter((_, j) => j !== i))}>✕</button>
              </div>
            ))}
            <button className="sm" onClick={addStep}>+ 단계 추가</button>
          </div>
        </fieldset>
        <label>물 총량 (g)<input inputMode="decimal" value={f.water} onChange={text('water')} placeholder={lastGrams ? `${lastGrams} (마지막 단계)` : '240'} /></label>
        {recipe && <label>추출 시간<input value={f.time} onChange={text('time')} placeholder="2:45" /></label>}
        {ratio && <p className="muted small wide">비율 {ratio}</p>}
        {recipe && <label className="wide"><span>레시피 메모 <span className="muted">(**굵게** 쓸 수 있음)</span></span><textarea rows={6} value={f.notes} onChange={text('notes')} /></label>}
      </div>
    </>
  )

  return (
    <Sheet title={recipe ? '레시피 편집' : isNew ? '추출 기록 남기기' : '추출 기록'} sub={recipe ? `${bean.name} · ${slot}` : bean.name} busy={busy} dirty={start !== JSON.stringify(f)} onClose={onClose}>
      {recipe ? recipeFields : (
        <>
          <div className="form-grid">
            <label>날짜<input type="datetime-local" value={f.date} onChange={text('date')} /></label>
            <label>실제 추출 시간<input value={f.time} onChange={text('time')} placeholder={brew.time ? `레시피 ${brew.time}` : '2:45'} /></label>
            <span className="field wide">평점
              <span className="rate" role="radiogroup" aria-label="평점">
                {[1, 2, 3, 4, 5].map((n) => (
                  <button key={n} type="button" role="radio" aria-checked={f.rating === n} aria-label={`${n}점`} className={n <= f.rating ? 'on' : ''}
                    onClick={() => set('rating', f.rating === n ? 0 : n)}>★</button>
                ))}
              </span>
            </span>
            <label className="wide">맛 메모<textarea rows={3} value={f.notes} onChange={text('notes')} placeholder="예: 산미가 밝고 끝맛이 깔끔함, 조금 연했음" /></label>
          </div>
          <details className="recipe-more" open={more} onToggle={(e) => setMore(e.currentTarget.open)}>
            <summary><b>내린 레시피</b> <span className="muted">· {summary}</span><span className="muted small block">레시피와 다르게 내렸으면 여기서 고치세요</span></summary>
            {recipeFields}
          </details>
          {!isNew && <p className="muted small">이 기록이 더 마음에 들면 ★ 기준 레시피로 올릴 수 있어요. 지금 {slot}의 ★ 레시피는 기록으로 남습니다.</p>}
        </>
      )}
      {err && <ErrorText text={err} />}
      <div className="sheet-foot">
        {!isNew ? <button className="link danger" onClick={remove} disabled={busy}>{recipe ? '이 레시피 삭제' : '이 기록 삭제'}</button> : <span />}
        <span className="inline">
          {!isNew && !recipe && <button onClick={() => save(true)} disabled={busy}>★ 기준 레시피로</button>}
          {isNew && <button onClick={onClose} disabled={busy}>취소</button>}
          <button className="primary" onClick={() => save()} disabled={busy}>{busy ? '저장하는 중…' : '저장'}</button>
        </span>
      </div>
    </Sheet>
  )
}

type Phase = { phase: 'form' } | { phase: 'running'; started: number; chars: number } | { phase: 'result'; next: Brew; model: string }
const EXPECTED = 1800   // 보정 레시피 하나 JSON 실측 길이 근처 — 진행률 표시용

/**
 * AI 맛 보정: 마셔 본 ★ 레시피에 피드백(프리셋·메모·실제 시간·평점) → 같은 자리의 새 ★ 레시피. 창을 닫으면 취소.
 * 팀원 원두(uid ≠ me)면 팀원 원두는 그대로 두고, 결과가 마음에 들 때 내 원두로 가져간다(copyCalibrated)
 */
export function CalibrateDialog({ uid, me, bean, brew, onClose }: { uid: string; me: string; bean: Bean; brew: Brew; onClose: () => void }) {
  const own = uid === me
  const [rating, setRating] = useState<number | null>(own ? brew.rating || null : null)   // 팀원 평점은 내 기록에 안 옮김
  const [fb, setFb] = useState<Feedback>({ picks: [], memo: '', time: '' })
  const [st, setSt] = useState<Phase>({ phase: 'form' })
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const [used] = useLive<number>(watchAiUsage, [])
  const left = used === undefined ? undefined : Math.max(0, AI_DAILY - used)
  const sec = useSeconds(st.phase === 'running' ? st.started : undefined)
  const alive = useRef(true)
  useEffect(() => { alive.current = true; return () => { alive.current = false } }, [])   // StrictMode(개발)는 마운트를 두 번 해서 true로 되돌려야 함

  const run = async () => {
    const started = Date.now()
    setErr(''); setSt({ phase: 'running', started, chars: 0 })
    try {
      const { calibrateRecipe } = await import('./ai')
      const g = await calibrateRecipe(calibrationText(bean, brew, fb), (chars) => {
        if (alive.current) setSt((s) => (s.phase === 'running' && Math.floor(chars / 50) !== Math.floor(s.chars / 50) ? { ...s, chars } : s))
      })
      const raw = parseImport(g.text).brews[0]
      if (!raw) throw new Error('보정 레시피를 받지 못했습니다. 다시 시도해 주세요.')
      const next = numberCalibration(bean, brew, fitCalibration(brew, raw))   // 미리보기 차수 = 저장될 차수(팀원 원두면 가져갈 때 내 원두 기준으로 다시 매김)
      countAiUse().catch(() => {})   // 레시피가 나왔을 때만 차감(AI로 만들기와 같음)
      if (alive.current) setSt({ phase: 'result', next, model: g.model })
    } catch (e: any) {
      if (alive.current) { setErr(String(e?.message ?? e)); setSt({ phase: 'form' }) }
    }
  }
  const save = async (next: Brew) => {
    setBusy(true); setErr('')
    try {
      if (own) {
        const saved = applyCalibration(bean, brew, next, rating)
        await saveBeans(uid, [saved])
        const n = calibrationNo(saved.brews.at(-1)?.notes ?? '')
        toast(`${n ? `${n}차 보정이` : '보정 레시피가'} ★ 기준 레시피가 됐어요 · 지난 레시피는 레시피 기록에`)
        return onClose()
      }
      const mine = copyCalibrated(await listBeans(me), bean, brew, next, rating)
      await saveBeans(me, [mine])
      onClose()   // 같은 BeanDetail이 주소만 바뀌어 다시 그려지므로 창을 먼저 닫음
      location.hash = `#/m/${me}/b/${mine.id}?s=${brew.isIced ? 'iced' : 'hot'}`
      toast('보정 레시피를 내 원두로 가져왔어요')
    } catch (e) { setErr(`저장하지 못했습니다: ${friendly(e)}`); setBusy(false) }
  }
  const sub = `${brew.isIced ? 'ICED' : 'HOT'} · ${brew.method}${brew.variant ? ` · ${brew.variant}` : ''} · ${brew.isFavorite ? '★ 기준 레시피' : '최근 기록'}`

  if (st.phase === 'running') {
    const pct = Math.min(99, Math.round((st.chars / EXPECTED) * 100))
    return (
      <Sheet title="AI 맛 보정" sub={sub} onClose={onClose}>
        <div className="card">
          <span className="progress" role="status">
            <span className="small">{st.chars ? `레시피 고치는 중 ${pct}%` : '피드백 분석 중'} · {sec}초</span>
            <span className={`bar ${st.chars ? '' : 'wait'}`}><i style={{ width: `${pct}%` }} /></span>
          </span>
        </div>
        <p className="muted small">보통 10~30초 걸립니다. 이 창을 닫으면 취소됩니다.</p>
      </Sheet>
    )
  }

  if (st.phase === 'result') {
    const changes = recipeChanges(brew, st.next)
    const note = calibrationNote(st.next.notes)
    return (
      <Sheet title="AI 맛 보정" sub={sub} busy={busy} dirty onClose={onClose}>
        <div className="card">
          <h3 className="cardtitle">바뀐 값 <span className="muted">· {st.model}</span></h3>
          {changes.length ? (
            <dl className="changes">{changes.map(([k, a, b], i) => <div key={i}><dt>{k}</dt><dd><s className="muted">{a}</s> → <b>{b}</b></dd></div>)}</dl>
          ) : <p className="muted small">수치는 그대로이고 붓는 방법만 바뀌었습니다. 아래 설명을 보세요.</p>}
        </div>
        {note && <div className="memo small" dangerouslySetInnerHTML={{ __html: memoHtml(note) }} />}
        <p className="muted small">{own
          ? <>저장하면 새 레시피가 같은 자리의 ★ 기준 레시피가 되고, 지금 레시피는 {rating ? `평점 ${rating}점으로 ` : ''}기록에 남습니다.</>
          : <>팀원 원두는 바뀌지 않습니다. 가져오면 <b>내 원두</b>에서 이 레시피가 ★ 기준 레시피가 되고(같은 이름 원두가 있으면 거기에 더함), 팀원 레시피는 {rating ? `평점 ${rating}점으로 ` : ''}기록에 남습니다.</>}</p>
        {err && <ErrorText text={err} />}
        <div className="sheet-foot end">
          <button onClick={() => setSt({ phase: 'form' })} disabled={busy}>피드백 고치기</button>
          <button className="primary" onClick={() => save(st.next)} disabled={busy}>{busy ? '저장하는 중…' : own ? '저장' : '내 원두로 가져오기'}</button>
        </div>
      </Sheet>
    )
  }

  const toggle = (p: string) => setFb((s) => ({ ...s, picks: s.picks.includes(p) ? s.picks.filter((x) => x !== p) : [...s.picks, p] }))
  return (
    <Sheet title="AI 맛 보정" sub={sub} dirty={fb.picks.length > 0 || !!fb.memo.trim() || !!fb.time.trim()} onClose={onClose}>
      <p className="muted small">이 레시피로 내려 마신 느낌을 고르면 AI가 원인을 짚어 <b>한두 가지만</b> 조금씩 고친 레시피를 만듭니다. 여러 번 고칠수록 이 원두에 맞춰집니다.{!own && <> 팀원 원두라 결과는 미리 보고, 마음에 들면 내 원두로 가져갑니다.</>}</p>
      {TASTE_PRESETS.map(([group, items]) => (
        <fieldset key={group} className="presets">
          <legend><b>{group}</b></legend>
          <div className="checks">
            {items.map((p) => <label key={p}><input type="checkbox" checked={fb.picks.includes(p)} onChange={() => toggle(p)} />{p}</label>)}
          </div>
        </fieldset>
      ))}
      <input placeholder="더 하고 싶은 말 (선택) — 예: 끝맛이 텁텁함" value={fb.memo} onChange={(e) => setFb((s) => ({ ...s, memo: e.target.value }))} />
      <div className="inline wrap">
        <label className="field">실제 추출 시간{brew.time && <span className="small">(레시피 {brew.time})</span>} <input className="short" placeholder="예: 2:30" value={fb.time} onChange={(e) => setFb((s) => ({ ...s, time: e.target.value }))} /></label>
        <span className="field">이번 평점
          <span className="rate" role="radiogroup" aria-label="이번 평점">
            {[1, 2, 3, 4, 5].map((n) => (
              <button key={n} type="button" role="radio" aria-checked={rating === n} aria-label={`${n}점`} className={rating && n <= rating ? 'on' : ''}
                onClick={() => setRating(rating === n ? null : n)}>★</button>
            ))}
          </span>
        </span>
      </div>
      {err && <ErrorText text={err} />}
      <div className="sheet-foot">
        {left !== undefined && <span className="muted small">{left === 0 ? `오늘 횟수를 다 썼습니다 · ${aiResetText()}에 다시 채워짐` : <>오늘 남은 횟수 <b>{left}</b> / {AI_DAILY} · AI로 만들기와 같이 씀</>}</span>}
        <button className="primary" disabled={(!fb.picks.length && !fb.memo.trim()) || left === 0} onClick={run}>보정 레시피 만들기</button>
      </div>
    </Sheet>
  )
}

/** 오류 문구 + 접힌 '기술 정보'(ai.ts explain이 원문을 '\n기술 정보: ' 뒤에 붙임) — 영어 JSON이 빨간 글씨 14줄로 쏟아지던 것 */
export function ErrorText({ text }: { text: string }) {
  const [head, tail] = text.split('\n기술 정보: ')
  const korean = /[가-힣]/.test(head)   // 한국어로 바꾸지 못한 원문(JSON 파싱 오류 등)은 통째로 '기술 정보'에
  const msg = korean ? head : '처리하지 못했습니다. 잠시 뒤 다시 시도하고, 계속되면 관리자에게 알려 주세요.', raw = korean ? tail : text
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => { ref.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' }) }, [text])   // 창 아래 고정 버튼 줄에 가려지지 않게
  return (
    <div ref={ref} className="error">
      <p>{msg}</p>
      {raw && <details className="tech"><summary>기술 정보</summary><code>{raw}</code></details>}
    </div>
  )
}
