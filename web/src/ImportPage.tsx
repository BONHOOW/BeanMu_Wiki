import type { User } from 'firebase/auth'
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react'
import { useLive } from './App'
import { ErrorText } from './BeanDialogs'
import { aiResetText, countAiUse, saveBeans, watchAiUsage, watchEquipment } from './firebase'
import {
  type Bean, DRIPPERS, type Equipment, GRINDERS, type ImportResult as Parsed, MAX_DRIPPERS, alignImport, blockedShop, isUnidentified, mergeImport, mergeSnapshot, parseImport, parseSnapshot,
} from './model'

export interface ImportResult { text: string; href?: string }

/** 터치 기기(폰·태블릿): ⌘V·끌어다 놓기 안내 대신 길게 눌러 붙여넣기·파일 선택으로 */
const touch = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches

// 무료 하루 한도(팀 공용). 실제로 답하는 건 거의 3.5 Flash-Lite(500회) — Flash 둘(각 20회)은 혼잡으로 자주 실패해 빼고 셈.
// 앱이 센 횟수라 실패한 시도(Google은 셈)는 빠짐 → 실제 남은 양보다 조금 많게 보일 수 있음
export const AI_DAILY = 500
// 진행률 기준 — 실측 답변 길이 6,100~8,000자(드리퍼 3개 = 레시피 6개). 드리퍼 수에 비례
const AI_CHARS = 7500
const expectedChars = (input: AiInput) => (AI_CHARS * input.equipment.drippers.length) / 3

/** AI 작업은 창 밖(모듈)에 둬서 창을 닫아도 계속되고, 오른쪽 아래 AiPill로 보임. open = 열린 창(AI로 만들기 / 가져오기) */
interface AiInput { url: string; note: string; photos: File[]; equipment: Equipment }
interface AiJob {
  started: number; input: AiInput; chars: number
  draft?: { imp: Parsed; model: string; pageRead: boolean | null }; error?: string
}
export type Sheet = 'ai' | 'import'
let ai: { job: AiJob | null; open: Sheet | false } = { job: null, open: false }
const subs = new Set<() => void>()
const setAi = (p: Partial<typeof ai>) => { ai = { ...ai, ...p }; subs.forEach((f) => f()) }
const subscribe = (f: () => void) => { subs.add(f); return () => { subs.delete(f) } }
/** pick이 고른 값이 바뀔 때만 다시 그림(진행률 갱신마다 홈 목록이 다시 그려지지 않게) */
export const useAi = <T,>(pick: (s: typeof ai) => T) => useSyncExternalStore(subscribe, () => pick(ai))
export const openImport = (open: Sheet | false) => setAi({ open })
// 창이 열린 채로 페이지가 바뀌면(뒤로 가기·링크) 닫힌 것으로 — 그래야 오른쪽 아래 진행 표시가 보임.
// 창 안에서 들으면 안 됨: React가 hashchange를 즉시 처리해 창을 먼저 지우고, 지워진 창의 리스너는 불리지 않음(실측)
addEventListener('hashchange', () => { if (ai.open) setAi({ open: false }) })

function startJob(input: AiInput) {
  const started = Date.now()
  const put = (p: Partial<AiJob>) => { if (ai.job?.started === started) setAi({ job: { ...ai.job, ...p } }) }
  setAi({ job: { started, input, chars: 0 } })
  import('./ai')
    // 글자가 올 때마다(초당 수십 번)가 아니라 1%가 바뀔 때만 알림
    .then(({ generateRecipe }) => generateRecipe(input, (chars) => {
      const step = expectedChars(input) / 100
      if (Math.floor(chars / step) !== Math.floor((ai.job?.chars ?? 0) / step)) put({ chars })
    }))
    .then((g) => {
      const imp = parseImport(g.text)
      if (isUnidentified(imp)) throw new Error('링크·사진에서 원두를 확인하지 못했습니다. 상세페이지 캡처나 봉투 사진을 올려 주세요.')
      put({ draft: { imp, model: g.model, pageRead: g.pageRead } })
      countAiUse().catch(() => {}) // 레시피가 나왔을 때만 차감
    })
    .catch((e) => put({ error: String(e?.message ?? e) }))
}

export function useSeconds(since?: number) {
  const [, tick] = useState(0)
  useEffect(() => {
    if (!since) return
    const t = setInterval(() => tick((n) => n + 1), 1000)
    return () => clearInterval(t)
  }, [since])
  return since ? Math.floor((Date.now() - since) / 1000) : 0
}

/** 첫 글자 전엔 조사·설계 중(흐르는 막대 — 페이지 읽기와 생각. Flash가 답하면 3분 넘게 걸리기도 함), 이후엔 받은 글자 수로 % */
function Progress({ job }: { job: AiJob }) {
  const sec = useSeconds(job.started)
  const pct = Math.min(99, Math.round((job.chars / expectedChars(job.input)) * 100))
  return (
    <span className="progress" role="status">
      <span className="small">{job.chars ? `레시피 쓰는 중 ${pct}%` : '원두 조사·설계 중'} · {sec}초</span>
      <span className={`bar ${job.chars ? '' : 'wait'}`}><i style={{ width: `${pct}%` }} /></span>
    </span>
  )
}

/** AI로 만들기 창을 닫았을 때 오른쪽 아래에 남는 진행 표시. 누르면 창을 다시 엶 */
export function AiPill({ onOpen }: { onOpen: () => void }) {
  const job = useAi((s) => s.job)
  const open = useAi((s) => s.open)
  if (!job || open) return null
  const done = job.draft || job.error
  return (
    <div className={`aipill ${job.error ? 'error' : job.draft ? 'ok' : ''}`} role="status">
      <button type="button" onClick={onOpen}>
        {job.draft ? <><b>레시피 완성</b><span className="small muted block">{job.draft.imp.bean.name} · 눌러서 저장</span></>
          : job.error ? <><b>레시피를 만들지 못했습니다</b><span className="small muted block">눌러서 보기</span></>
          : <Progress job={job} />}
      </button>
      {done && <button type="button" className="link" aria-label="닫기"
        onClick={() => (!job.draft || confirm('저장하지 않은 레시피를 버릴까요?')) && setAi({ job: null })}>✕</button>}
    </div>
  )
}

/** 홈의 "AI로 만들기"(sheet 'ai') / "+ 가져오기"(ChatGPT JSON 붙여넣기 · 앱 백업 파일) 버튼으로 여는 창 */
export function ImportDialog({ sheet, user, beans, onClose, onDone }: {
  sheet: Sheet; user: User; beans: Bean[]; onClose: () => void; onDone: (r: ImportResult) => void
}) {
  const ref = useRef<HTMLDialogElement>(null)
  const [tab, setTab] = useState<'json' | 'file'>('json')
  const [text, setText] = useState('')
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => { ref.current?.showModal(); ref.current?.focus() }, [])   // 첫 버튼(닫기)이 아니라 창에 포커스

  const run = async (job: () => Promise<ImportResult | void>) => {
    setBusy(true); setErr('')
    try { const r = await job(); if (r) onDone(r) } catch (e: any) { setErr(`실패했습니다: ${e.message ?? e}`) }
    setBusy(false)
  }

  /** 같은 이름의 원두가 있으면 정보와 ★ 기준 레시피를 새것으로 */
  const save = (raw: Parsed) => run(async () => {
    const [existing, imp] = alignImport(beans, raw)
    const bean = mergeImport(existing, imp)
    await saveBeans(user.uid, [bean], existing?.brews.filter((o) => !bean.brews.some((n) => n.uuid === o.uuid)).map((o) => o.uuid))
    if (ai.job?.draft?.imp === raw) setAi({ job: null })
    return { text: `${existing ? '갱신' : '추가'}: ${imp.bean.name} (레시피 ${imp.brews.length}개)`, href: `#/m/${user.uid}/b/${bean.id}` }
  })

  const importFile = (file: File) => run(async () => {
    const backup = parseSnapshot(await file.text())
    const changed = mergeSnapshot(beans, backup)
    if (changed.length) await saveBeans(user.uid, changed)
    return { text: `앱 백업 원두 ${backup.length}개 중 ${changed.length}개를 반영했습니다 (나머지는 웹 쪽이 같거나 더 최근)` }
  })

  return (
    <dialog ref={ref} className="sheet" tabIndex={-1} onClose={() => { if (ai.job?.error) setAi({ job: null }); onClose() }} onClick={(e) => e.target === ref.current && !busy && ref.current?.close()}>
      <div className="sheet-body">
        <div className="titlebar">
          <h2>{sheet === 'ai' ? 'AI로 만들기' : '가져오기'}</h2>
          <button className="close" onClick={() => ref.current?.close()} disabled={busy} aria-label="닫기">✕</button>
        </div>
        {sheet === 'import' && (
          <div className="seg">
            {([['json', 'ChatGPT'], ['file', '앱 백업']] as const).map(([k, label]) => (
              <button key={k} className={tab === k ? 'on' : ''} aria-pressed={tab === k} onClick={() => { setTab(k); setErr('') }} disabled={busy}>{label}</button>
            ))}
          </div>
        )}

        {sheet === 'ai' && <AiTab uid={user.uid} busy={busy} save={save} />}
        {sheet === 'import' && tab === 'json' && (
          <>
            <p className="muted small">ChatGPT 답변 맨 끝의 📦 JSON 블록을 통째로 붙여넣으세요(코드블록 표시가 섞여도 됩니다). 처음이면 <a href="#/guide" onClick={() => ref.current?.close()}>가이드</a>부터.</p>
            <textarea rows={9} value={text} autoFocus onChange={(e) => setText(e.target.value)} placeholder='{"bean": {...}, "brews": [...]}' />
            <div className="sheet-foot">
              <span className="muted small">같은 이름의 원두는 정보와 ★ 기준 레시피가 새것으로 바뀝니다</span>
              <button className="primary" disabled={busy || !text.trim()} onClick={() => { try { save(parseImport(text)) } catch (e: any) { setErr(`가져오지 못했습니다: ${e.message ?? e}`) } }}>{busy ? '올리는 중…' : '가져오기'}</button>
            </div>
          </>
        )}
        {sheet === 'import' && tab === 'file' && (
          <>
            <p className="muted small">빈무위키 앱 › 설정 › JSON 백업 › 내보내기…로 만든 .json으로 앱에 있는 원두를 한 번에 옮깁니다. 같은 원두·기록은 더 최근에 고친 쪽이 남습니다.</p>
            <div className="drop" onDragOver={(e) => e.preventDefault()} onDrop={(e) => { e.preventDefault(); const f = e.dataTransfer.files[0]; if (f && !busy) importFile(f) }}>
              <span className="muted small">{touch ? '백업 파일(.json)을 골라 주세요' : '백업 파일(.json)을 끌어다 놓거나'}</span>
              <label className={`button sm ${busy ? 'disabled' : ''}`}>
                {busy ? '올리는 중…' : '파일 선택'}
                <input type="file" accept="application/json,.json" hidden disabled={busy}
                  onChange={(e) => { const f = e.target.files?.[0]; if (f) importFile(f); e.target.value = '' }} />
              </label>
            </div>
          </>
        )}
        {err && <ErrorText text={err} />}
      </div>
    </dialog>
  )
}

/** 판매 페이지 링크·사진 → Gemini가 조사·설계 → 미리 보고 저장 */
function AiTab({ uid, busy, save }: { uid: string; busy: boolean; save: (imp: Parsed) => void }) {
  const job = useAi((s) => s.job)
  const [used] = useLive<number>(watchAiUsage, [])
  const [account] = useLive<Equipment>(watchEquipment(uid), [uid])
  // 이번 요청 장비: 계정 기본값(설정 › 내 장비)에서 한 번만 복사하고 계정엔 저장하지 않음 — 요청에서 고른 그라인더는 레시피에 다 적힘.
  // 한 번만: 회원 문서가 원두 수·시각으로 자주 바뀌어(onSnapshot) 매번 복사하면 고르던 게 지워짐
  const [equipment, setEquipment] = useState<Equipment | undefined>(job?.input.equipment)
  useEffect(() => { if (!equipment && account) setEquipment(account) }, [account, equipment])
  const [url, setUrl] = useState(job?.input.url ?? '')
  const [note, setNote] = useState(job?.input.note ?? '')
  const [photos, setPhotos] = useState<File[]>(job?.input.photos ?? [])
  // 목록을 먼저 꺼내 둠: 파일 선택 창은 고른 직후 칸을 비우는데(value=''), 그때 FileList도 비어 나중에 도는 setPhotos가 빈 목록을 읽었음
  const addPhotos = (files: Iterable<File>) => {
    const add = [...files].filter((f) => f.type.startsWith('image/'))
    setPhotos((p) => [...p, ...add].slice(0, 6))
  }
  const thumbs = useMemo(() => photos.map((f) => URL.createObjectURL(f)), [photos])
  const blocked = blockedShop(url)
  useEffect(() => () => thumbs.forEach((u) => URL.revokeObjectURL(u)), [thumbs])
  const editing = !job || !!job.error
  const left = used === undefined ? undefined : Math.max(0, AI_DAILY - used)

  // 복사한 사진은 창 어디서든 ⌘V/Ctrl+V로 들어옴(휴대폰은 아래 붙여넣기 칸을 길게 눌러 붙여넣기)
  useEffect(() => {
    if (!editing) return
    const onPaste = (e: ClipboardEvent) => {
      const files = [...(e.clipboardData?.files ?? [])].filter((f) => f.type.startsWith('image/'))
      if (!files.length) return
      e.preventDefault()
      addPhotos(files)
    }
    addEventListener('paste', onPaste)
    return () => removeEventListener('paste', onPaste)
  }, [editing])

  if (job?.draft) {
    const { imp, model, pageRead } = job.draft
    const b = imp.bean
    return (
      <>
        <div className="card draft">
          <b>{b.name}</b>{b.isBlend && <span className="pill">블렌드</span>}
          <span className="muted small block">{[b.roaster, b.country, b.process, b.roastLevel].filter(Boolean).join(' · ')}</span>
          {b.cupNotes.length > 0 && <span className="small block">{b.cupNotes.join(', ')}</span>}
          <span className="muted small block">레시피 {imp.brews.length}개 · {model}</span>
        </div>
        {pageRead === false && <p className="banner error small">판매 페이지를 읽지 못해 사진·이름으로만 조사했습니다. 정보가 틀리면 상세페이지 캡처를 올려 다시 만들어 주세요.</p>}
        {/* 링크만 넣은 이미지 전용 페이지(2026-11-27 평가): Flash-Lite는 산지·노트를 지어내고 ai-rules의 표시도 거의 안 남김 → 산지가 비었거나 (추정)이면 경고 */}
        {pageRead !== false && (!b.country || b.country.includes('(추정)') || b.memo.includes('페이지 글에 원두 정보가 없어')) && <p className="banner error small">산지를 판매 페이지·사진에서 찾지 못해 원두 이름으로 추정했습니다. 산지·컵노트·배전도가 틀릴 수 있으니 상세페이지 캡처나 봉투 사진을 함께 넣어 다시 만들어 주세요.</p>}
        <p className="muted small">원두 이름·로스터리·배전도가 맞는지 확인하고 저장하세요. 저장하면 원두 화면에서 레시피를 볼 수 있습니다.</p>
        <div className="sheet-foot end">
          <button disabled={busy} onClick={() => setAi({ job: null })}>다시 만들기</button>
          <button className="primary" disabled={busy} onClick={() => save(imp)}>{busy ? '저장하는 중…' : '저장'}</button>
        </div>
      </>
    )
  }

  if (job && !job.error) {
    return (
      <>
        <div className="card"><Progress job={job} /></div>
        <p className="muted small">보통 30초 안팎, AI가 붐비면 몇 분 걸립니다. <b>창을 닫고 다른 레시피를 봐도 계속 만들고</b>, 오른쪽 아래에 진행 상황이 보입니다. 브라우저 탭만 닫지 마세요.</p>
      </>
    )
  }

  return (
    <>
      <p className="muted small">판매 페이지 링크나 원두 봉투·상세페이지 사진을 넣으면 AI가 원두를 조사해 <b>이번 요청 장비</b>의 드리퍼마다 ICED·HOT 레시피를 만듭니다. <b>둘 다 넣으면 가장 정확합니다.</b></p>
      <input type="url" inputMode="url" placeholder="판매 페이지 링크 (https://…)" value={url} onChange={(e) => setUrl(e.target.value)} aria-label="판매 페이지 링크" />
      {blocked && !photos.length && <p className="banner small">{blocked} 페이지는 외부 프로그램이 못 열게 막아 둬서 AI가 링크를 읽을 수 없어요. <b>상세페이지를 캡처해 사진으로 올려 주세요.</b></p>}
      {/* 점선 상자 하나에 붙여넣기 칸·사진·선택 버튼. 붙여넣기 칸 안엔 아무것도 넣지 않음(contentEditable이라 비워 두는 처리와 placeholder가 깨짐) */}
      <div className="drop" onDragOver={(e) => e.preventDefault()} onDrop={(e) => { e.preventDefault(); addPhotos(e.dataTransfer.files) }}>
        {/* 붙여넣기 칸: 내용은 항상 비워 둠(글자 입력 막음). 휴대폰에서 길게 눌러 '붙여넣기' 메뉴를 띄우는 용도 */}
        <div className="dropzone" contentEditable suppressContentEditableWarning inputMode="none" role="textbox" aria-label="사진 붙여넣기"
          data-placeholder={touch ? '봉투·상세페이지 사진을 길게 눌러 붙여넣거나 아래 사진 선택' : '봉투·상세페이지 사진을 붙여넣거나(⌘V) 끌어다 놓기'}
          onKeyDown={(e) => { if (!e.metaKey && !e.ctrlKey && e.key !== 'Tab') e.preventDefault() }}
          onInput={(e) => { e.currentTarget.textContent = '' }} />
        <div className="thumbs">
          {thumbs.map((src, i) => (
            <span key={src} className="thumb">
              <img src={src} alt={`사진 ${i + 1}`} />
              <button type="button" aria-label={`사진 ${i + 1} 빼기`} onClick={() => setPhotos((p) => p.filter((_, k) => k !== i))}>✕</button>
            </span>
          ))}
          <label className={`button sm ${photos.length >= 6 ? 'disabled' : ''}`}>
            {photos.length ? `사진 추가 ${photos.length}/6` : '사진 선택'}
            <input type="file" accept="image/*" multiple hidden onChange={(e) => { addPhotos(e.target.files ?? []); e.target.value = '' }} />
          </label>
        </div>
      </div>
      <input placeholder="요청 (선택) — 예: 아이스만" value={note} onChange={(e) => setNote(e.target.value)} aria-label="원두 이름·요청" />
      {equipment && <EquipmentPicker value={equipment} onChange={setEquipment} request />}
      {job?.error && <ErrorText text={job.error} />}
      <div className="sheet-foot">
        {left !== undefined && (
          <span className="muted small">
            {left === 0 ? <><b>오늘 횟수를 다 썼습니다.</b> {aiResetText()}에 다시 채워집니다. 그동안은 <a href="#/guide">가이드</a>의 ChatGPT 방법으로 만들어 주세요.</>
              : <span title="레시피가 만들어졌을 때만 1회 차감">오늘 남은 횟수 <b>{left}</b> / {AI_DAILY} · 팀 공용 · 매일 {aiResetText()} 초기화</span>}
          </span>
        )}
        <button className="primary" disabled={(!url.trim() && !photos.length) || (!!blocked && !photos.length) || left === 0 || !equipment} onClick={() => equipment && startJob({ url, note, photos, equipment })}>레시피 만들기</button>
      </div>
    </>
  )
}

/** 장비 칩 — 설정의 '내 장비'(계정 기본값)와 AI 창의 '이번 요청 장비'(request, 저장 안 함)가 같이 씀. 드리퍼는 MAX_DRIPPERS개까지, 둘 다 하나 이상.
 *  체크박스는 그대로 두고 CSS로 칩 모양(.checks) — 키보드·스크린리더 동작 유지 */
export function EquipmentPicker({ value, onChange, request, open }: { value: Equipment; onChange: (e: Equipment) => void; request?: boolean; open?: boolean }) {
  const group = (key: keyof Equipment, title: string, hint: string, all: string[], max = all.length) => (
    <fieldset>
      <legend><b>{title}</b> <span className="muted">{hint}</span></legend>
      <div className="checks">
        {all.map((x) => {
          const on = value[key].includes(x)
          return (
            <label key={x}>
              <input type="checkbox" checked={on} disabled={on ? value[key].length === 1 : value[key].length >= max}
                onChange={() => onChange({ ...value, [key]: all.filter((y) => (y === x ? !on : value[key].includes(y))) })} />
              {x}
            </label>
          )
        })}
      </div>
    </fieldset>
  )
  return (
    <details className="equip" open={open}>
      <summary>{request ? '이번 요청 장비' : '내 장비'}<span className="muted">{value.drippers.join(' · ')} · 그라인더 {value.grinders.length}대</span></summary>
      {request && <p className="muted small">이번 요청에만 쓰고 저장하지 않습니다. 고른 그라인더 값은 레시피에 모두 적힙니다. 기본값은 <a href="#/settings">설정</a>에서.</p>}
      {group('drippers', '드리퍼', `${value.drippers.length}/${MAX_DRIPPERS} · 드리퍼마다 ICED·HOT 1개씩`, DRIPPERS, MAX_DRIPPERS)}
      {group('grinders', '그라인더', request ? '고른 것은 레시피에 모두 적힘' : '레시피 카드에 이 값을 먼저 보여 줌', GRINDERS)}
    </details>
  )
}
