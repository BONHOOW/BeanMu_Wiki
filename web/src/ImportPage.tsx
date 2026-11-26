import type { User } from 'firebase/auth'
import { useEffect, useMemo, useRef, useState } from 'react'
import { saveBeans } from './firebase'
import { type Bean, type ImportResult as Parsed, alignImport, mergeImport, parseImport, parseSnapshot } from './model'

export interface ImportResult { text: string; href?: string }

/** 홈의 "+ 가져오기"로 여는 창. AI로 만들기 / ChatGPT JSON 붙여넣기 / 앱 백업 파일 */
export function ImportDialog({ user, beans, onClose, onDone }: {
  user: User; beans: Bean[]; onClose: () => void; onDone: (r: ImportResult) => void
}) {
  const ref = useRef<HTMLDialogElement>(null)
  const [tab, setTab] = useState<'ai' | 'json' | 'file'>('ai')
  const [text, setText] = useState('')
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => { ref.current?.showModal() }, [])

  const run = async (job: () => Promise<ImportResult | void>) => {
    setBusy(true); setErr('')
    try { const r = await job(); if (r) onDone(r) } catch (e: any) { setErr(`실패했습니다: ${e.message ?? e}`) }
    setBusy(false)
  }

  /** 같은 이름의 원두가 있으면 정보와 ★ 기준 레시피를 새것으로 */
  const save = (raw: Parsed) => run(async () => {
    const [existing, imp] = alignImport(beans, raw)
    const bean = mergeImport(existing, imp)
    await saveBeans(user.uid, [bean])
    return { text: `${existing ? '갱신' : '추가'}: ${imp.bean.name} (레시피 ${imp.brews.length}개)`, href: `#/m/${user.uid}/b/${bean.id}` }
  })

  const importFile = (file: File) => run(async () => {
    const list = parseSnapshot(await file.text())
    await saveBeans(user.uid, list)
    return { text: `앱 백업에서 원두 ${list.length}개를 올렸습니다 (같은 원두는 덮어씀)` }
  })

  return (
    <dialog ref={ref} className="sheet" onClose={onClose} onClick={(e) => e.target === ref.current && !busy && ref.current?.close()}>
      <div className="sheet-body">
        <div className="titlebar">
          <h2>가져오기</h2>
          <button className="link" onClick={() => ref.current?.close()} disabled={busy} aria-label="닫기">닫기</button>
        </div>
        <div className="seg">
          {([['ai', 'AI로 만들기'], ['json', 'ChatGPT'], ['file', '앱 백업']] as const).map(([k, label]) => (
            <button key={k} className={tab === k ? 'on' : ''} onClick={() => { setTab(k); setErr('') }} disabled={busy}>{label}</button>
          ))}
        </div>

        {tab === 'ai' && <AiTab busy={busy} run={run} save={save} />}
        {tab === 'json' && (
          <>
            <p className="muted small">ChatGPT 답변 맨 끝의 📦 JSON 블록을 통째로 붙여넣으세요(코드블록 표시가 섞여도 됩니다). 이미 있는 이름의 원두는 정보와 ★ 기준 레시피가 새것으로 바뀝니다. 처음이면 <a href="#/guide" onClick={() => ref.current?.close()}>가이드</a>부터.</p>
            <textarea rows={9} value={text} autoFocus onChange={(e) => setText(e.target.value)} placeholder='{"bean": {...}, "brews": [...]}' />
            <button className="primary" disabled={busy || !text.trim()} onClick={() => { try { save(parseImport(text)) } catch (e: any) { setErr(`가져오지 못했습니다: ${e.message ?? e}`) } }}>{busy ? '올리는 중…' : '가져오기'}</button>
          </>
        )}
        {tab === 'file' && (
          <>
            <p className="muted small">빈무위키 앱 › 설정 › 백업 파일 내보내기로 만든 .json. 앱에 있는 원두를 한 번에 옮길 때 씁니다.</p>
            <label className={`button primary ${busy ? 'disabled' : ''}`}>
              {busy ? '올리는 중…' : '파일 선택…'}
              <input type="file" accept="application/json,.json" hidden disabled={busy}
                onChange={(e) => { const f = e.target.files?.[0]; if (f) importFile(f); e.target.value = '' }} />
            </label>
          </>
        )}
        {err && <p className="error">{err}</p>}
      </div>
    </dialog>
  )
}

/** 판매 페이지 링크·사진 → Gemini가 조사·설계 → 미리 보고 저장 */
function AiTab({ busy, run, save }: { busy: boolean; run: (job: () => Promise<void>) => Promise<void>; save: (imp: Parsed) => void }) {
  const [url, setUrl] = useState('')
  const [note, setNote] = useState('')
  const [photos, setPhotos] = useState<File[]>([])
  const [draft, setDraft] = useState<{ imp: Parsed; model: string; pageRead: boolean | null } | null>(null)
  const [sec, setSec] = useState(0)
  const addPhotos = (files: Iterable<File>) => setPhotos((p) => [...p, ...[...files].filter((f) => f.type.startsWith('image/'))].slice(0, 6))
  const thumbs = useMemo(() => photos.map((f) => URL.createObjectURL(f)), [photos])
  useEffect(() => () => thumbs.forEach((u) => URL.revokeObjectURL(u)), [thumbs])

  // 복사한 사진은 창 어디서든 ⌘V/Ctrl+V로 들어옴(휴대폰은 아래 붙여넣기 칸을 길게 눌러 붙여넣기)
  useEffect(() => {
    if (busy || draft) return
    const onPaste = (e: ClipboardEvent) => {
      const files = [...(e.clipboardData?.files ?? [])].filter((f) => f.type.startsWith('image/'))
      if (!files.length) return
      e.preventDefault()
      addPhotos(files)
    }
    addEventListener('paste', onPaste)
    return () => removeEventListener('paste', onPaste)
  }, [busy, draft])

  useEffect(() => {
    if (!busy) return
    setSec(0)
    const t = setInterval(() => setSec((s) => s + 1), 1000)
    return () => clearInterval(t)
  }, [busy])

  const generate = () => run(async () => {
    const { generateRecipe } = await import('./ai')
    const g = await generateRecipe({ url, note, photos })
    setDraft({ imp: parseImport(g.text), model: g.model, pageRead: g.pageRead })
  })

  if (draft) {
    const b = draft.imp.bean
    return (
      <>
        <div className="card draft">
          <b>{b.name}</b>{b.isBlend && <span className="pill">블렌드</span>}
          <span className="muted small block">{[b.roaster, b.country, b.process, b.roastLevel].filter(Boolean).join(' · ')}</span>
          {b.cupNotes.length > 0 && <span className="small block">{b.cupNotes.join(', ')}</span>}
          <span className="muted small block">레시피 {draft.imp.brews.length}개 · {draft.model}</span>
        </div>
        {draft.pageRead === false && <p className="banner error small">판매 페이지를 읽지 못해 사진·이름으로만 조사했습니다. 정보가 틀리면 상세페이지 캡처를 올려 다시 만들어 주세요.</p>}
        <p className="muted small">원두 이름·로스터리·배전도가 맞는지 확인하고 저장하세요. 저장하면 원두 화면에서 레시피를 볼 수 있습니다.</p>
        <div className="inline">
          <button className="primary" disabled={busy} onClick={() => save(draft.imp)}>{busy ? '저장하는 중…' : '저장'}</button>
          <button disabled={busy} onClick={() => setDraft(null)}>다시 만들기</button>
        </div>
      </>
    )
  }

  return (
    <>
      <p className="muted small">판매 페이지 링크나 원두 봉투·상세페이지 사진을 넣으면 AI가 원두를 조사해 ICED·HOT 레시피 6개를 만듭니다. <b>둘 다 넣으면 가장 정확합니다.</b> 무료라 하루 횟수에 한도가 있습니다.</p>
      <input type="url" inputMode="url" placeholder="판매 페이지 링크 (https://…)" value={url} onChange={(e) => setUrl(e.target.value)} disabled={busy} aria-label="판매 페이지 링크" />
      {/* 붙여넣기 칸: 내용은 항상 비워 둠(글자 입력 막음). 휴대폰에서 길게 눌러 '붙여넣기' 메뉴를 띄우는 용도 */}
      <div className="dropzone" contentEditable={!busy} suppressContentEditableWarning inputMode="none" role="textbox" aria-label="사진 붙여넣기"
        data-placeholder="복사한 사진을 붙여넣기 (⌘V · 길게 눌러 붙여넣기) 또는 끌어다 놓기"
        onKeyDown={(e) => { if (!e.metaKey && !e.ctrlKey && e.key !== 'Tab') e.preventDefault() }}
        onInput={(e) => { e.currentTarget.textContent = '' }}
        onDragOver={(e) => e.preventDefault()} onDrop={(e) => { e.preventDefault(); if (!busy) addPhotos(e.dataTransfer.files) }} />
      <div className="thumbs">
        {thumbs.map((src, i) => (
          <span key={src} className="thumb">
            <img src={src} alt={`사진 ${i + 1}`} />
            <button type="button" aria-label={`사진 ${i + 1} 빼기`} disabled={busy} onClick={() => setPhotos((p) => p.filter((_, k) => k !== i))}>✕</button>
          </span>
        ))}
        <label className={`button ${busy || photos.length >= 6 ? 'disabled' : ''}`}>
          {photos.length ? `사진 추가 (${photos.length}/6)` : '사진 선택 (봉투·상세페이지)'}
          <input type="file" accept="image/*" multiple hidden disabled={busy} onChange={(e) => { addPhotos(e.target.files ?? []); e.target.value = '' }} />
        </label>
      </div>
      <input placeholder="요청 (선택) — 예: 아이스만" value={note} onChange={(e) => setNote(e.target.value)} disabled={busy} aria-label="원두 이름·요청" />
      <button className="primary" disabled={busy || (!url.trim() && !photos.length)} onClick={generate}>
        {busy ? `조사하고 설계하는 중… ${sec}초` : '레시피 만들기'}
      </button>
      {busy && <p className="muted small">보통 1~2분 걸립니다. 창을 닫지 마세요.</p>}
    </>
  )
}
