// 앱(BeanMuWiki/Models.swift)의 가져오기·표시 로직을 웹으로 옮긴 것. 레시피 공유용이라 편집·타이머·컵 재계산은 없다.
import { FLAGS } from './flags'

export interface Step { atSeconds: number; grams: number; note: string }
export interface Brew {
  uuid: string
  date: string
  method: string
  isIced: boolean
  doseGrams: number | null
  waterGrams: number | null
  iceGrams: number | null
  waterTempC: number | null
  grind: string
  time: string
  notes: string
  variant: string
  isFavorite: boolean
  rating: number
  steps: Step[]
  /** 앱과 동기화(기록별 LWW)용. 2026-12 이전 웹 문서엔 없음 → 앱은 date로 봄 */
  updatedAt?: string
}
export interface Bean {
  id: string
  name: string
  roaster: string
  country: string
  region: string
  farm: string
  altitude: string
  variety: string
  process: string
  roastLevel: string
  url: string
  memo: string
  cupNotes: string[]
  isBlend: boolean
  updatedAt: string
  createdAt?: string
  brews: Brew[]
}

export const BREW_METHODS = ['V60', 'V60 NEO', 'V60 NEO 스위치', '하리오 스위치', '칼리타 101', '칼리타 웨이브', '오리가미', '클레버', '에어로프레스', '프렌치프레스', '모카포트', '에스프레소', '콜드브루', '기타']

/** AI로 만들기 장비(회원마다 저장). 고른 드리퍼마다 ICED·HOT 1개씩 — 기본은 프롬프트의 고정 장비 */
export interface Equipment { drippers: string[]; grinders: string[] }
export const DRIPPERS = ['V60', 'V60 NEO', 'V60 NEO 스위치', '하리오 스위치', '칼리타 웨이브', '칼리타 101', '오리가미', '클레버']
export const GRINDERS = ['타임모어 C3S', '타임모어 S5 PRO', '코만단테 C40', '홀츠클로츠 E80', '홀츠클로츠 매버릭 1.0']
export const MAX_DRIPPERS = 3 // 레시피 6개(답변 ~7,500자)까지 — 더 늘리면 무료 모델 답이 잘리거나 규칙을 덜 지킴
export const DEFAULT_EQUIPMENT: Equipment = { drippers: DRIPPERS.slice(0, 3), grinders: GRINDERS }

/** 저장값에서 지금 목록에 있는 것만 목록 순으로. 드리퍼·그라인더가 하나도 없으면 기본 */
export function equipmentOf(saved?: Partial<Equipment> | null): Equipment {
  const pick = (all: string[], got: unknown) => all.filter((x) => Array.isArray(got) && got.includes(x))
  const drippers = pick(DRIPPERS, saved?.drippers).slice(0, MAX_DRIPPERS), grinders = pick(GRINDERS, saved?.grinders)
  return { drippers: drippers.length ? drippers : DEFAULT_EQUIPMENT.drippers, grinders: grinders.length ? grinders : DEFAULT_EQUIPMENT.grinders }
}

export const ROAST_LEVELS: [string, string][] = [
  ['라이트', '#C9A277'], ['라이트 미디엄', '#B38A5C'], ['미디엄 라이트', '#9C7247'], ['미디엄', '#7F5A38'],
  ['미디엄 다크', '#62432A'], ['다크', '#452D1C'], ['베리 다크', '#2A1A10'],
]

const uuid = () => crypto.randomUUID().toUpperCase()
const now = () => new Date().toISOString()
const str = (v: unknown) => (typeof v === 'string' ? v : '')
// AI가 자주 내는 표기 정리(2026-11-27 평가): 모르는 값을 '확인되지 않음'으로, 판매 페이지 상품명 머리표([잔량 54kg]·[신규입고])까지 이름에
const known = (v: unknown) => (str(v).trim() === '확인되지 않음' ? '' : str(v))
/** 상품명 앞 머리표를 뺀 이름. 머리표뿐이면 그대로 */
const stripTags = (name: string) => name.replace(/^(\s*\[[^\]]*\])+\s*/, '') || name
const num = (v: unknown) => (typeof v === 'number' && isFinite(v) ? v : null)

/** 대소문자·공백·하이픈 무시 비교 키 (Swift matchKey) */
const matchKey = (s: string) => s.toLowerCase().replace(/[\s\-–]/g, '')

const ALIASES: Record<string, string> = {
  칼리타: '칼리타 101', kalita: '칼리타 101', 칼리타101: '칼리타 101', kalita101: '칼리타 101',
  칼리타웨이브: '칼리타 웨이브', kalitawave: '칼리타 웨이브', 웨이브: '칼리타 웨이브',
  v60: 'V60', 하리오v60: 'V60', hariov60: 'V60', 하리오: 'V60',
  v60네오: 'V60 NEO', 네오: 'V60 NEO', 하리오v60neo: 'V60 NEO', hariov60neo: 'V60 NEO', neo: 'V60 NEO',
  origami: '오리가미', origamiair: '오리가미', 오리가미에어: '오리가미', clever: '클레버', 클레버드리퍼: '클레버', cleverdripper: '클레버',
  switch: 'V60 NEO 스위치', 스위치: 'V60 NEO 스위치', 하리오스위치: '하리오 스위치', harioswitch: '하리오 스위치', neo스위치: 'V60 NEO 스위치',
  네오스위치: 'V60 NEO 스위치', v60neoswitch: 'V60 NEO 스위치', neoswitch: 'V60 NEO 스위치', aeropress: '에어로프레스',
}

export function canonicalMethod(raw: string): string {
  const key = matchKey(raw)
  return ALIASES[key] ?? BREW_METHODS.find((m) => matchKey(m) === key) ?? raw.trim()
}

/** "45", "1:15" → 초. 그 외 null */
export function secondsFrom(text: string): number | null {
  const parts = text.trim().split(':')
  const int = (p: string) => (/^\d+$/.test(p) ? Number(p) : null)
  if (parts.length === 1) return int(parts[0])
  if (parts.length === 2) {
    const m = int(parts[0]), s = int(parts[1])
    return m !== null && s !== null && s < 60 ? m * 60 + s : null
  }
  return null
}

export const timeText = (sec: number) => `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')}`

// MARK: - 가져오기

export interface ImportResult { bean: Omit<Bean, 'id' | 'updatedAt' | 'brews'>; brews: Brew[] }

/** ChatGPT 📦 JSON. 코드블록·설명이 섞여 있어도 첫 `{`~마지막 `}`만 파싱 (Swift BeanImport.parse) */
export function parseImport(text: string): ImportResult {
  const start = text.indexOf('{'), end = text.lastIndexOf('}')
  if (start < 0 || end <= start) throw new Error('JSON 객체가 없습니다')
  const root = JSON.parse(text.slice(start, end + 1))
  const b = root?.bean
  if (!b || !str(b.name)) throw new Error('bean.name이 비어 있습니다')
  const seen = new Set<string>()
  const bean = {
    name: stripTags(str(b.name)), roaster: known(b.roaster), country: known(b.country), region: known(b.region), farm: known(b.farm),
    altitude: known(b.altitude), variety: known(b.variety), process: known(b.process), roastLevel: known(b.roastLevel).replace(/미디움/g, '미디엄'),
    url: str(b.url), memo: str(b.memo), isBlend: b.blend === true,
    // 프롬프트 규칙은 5개 이내(로스터 원문은 memo에 남음)
    cupNotes: (Array.isArray(b.cupNotes) ? b.cupNotes : []).map(str).filter((n: string) => n && !seen.has(n) && seen.add(n)).slice(0, 5),
  }
  const brews: Brew[] = (Array.isArray(root.brews) ? root.brews : []).map((d: any): Brew => {
    const rawMethod = str(d.method)
    const method = rawMethod.replace(/iced/gi, '').trim()
    const isIced = d.iced === true || /iced/i.test(rawMethod)
    const steps: Step[] = (Array.isArray(d.steps) ? d.steps : [])
      .filter((s: any) => num(s?.grams) !== null)
      .map((s: any) => ({
        atSeconds: (typeof s.at === 'number' ? Math.trunc(s.at) : secondsFrom(str(s.at))) ?? 0,
        grams: s.grams,
        note: str(s.note),
      }))
    const temp = num(d.waterTempC)
    return {
      uuid: uuid(), date: now(), updatedAt: now(),
      method: method ? canonicalMethod(method) : BREW_METHODS[0],
      isIced,
      doseGrams: num(d.doseGrams),
      waterGrams: num(d.waterGrams) ?? steps.at(-1)?.grams ?? null,
      iceGrams: isIced ? num(d.iceGrams) : null,
      waterTempC: temp === null ? null : Math.round(temp),
      grind: str(d.grind), time: str(d.time), notes: str(d.notes),
      variant: str(d.variant).trim(),
      isFavorite: d.isFavorite === true,
      rating: num(d.rating) ?? 0,
      steps,
    }
  })
  return { bean, brews }
}

const loose = (s: string) => stripTags(s).replace(/\s+/g, '').toLowerCase()   // 머리표 붙은 채 저장된 원두도 같은 원두로

/** 띄어쓰기·대소문자만 다른 원두 이름·로스터리는 기존 표기로 맞춘다(같은 원두 중복·로스터리 분류 갈림 방지) */
export function alignImport(beans: Bean[], imp: ImportResult): [Bean | undefined, ImportResult] {
  const existing = sameBean(beans, imp.bean.name)
  const roaster = beans.find((b) => b.roaster && loose(b.roaster) === loose(imp.bean.roaster))?.roaster ?? imp.bean.roaster
  return [existing, { ...imp, bean: { ...imp.bean, name: existing?.name ?? imp.bean.name, roaster } }]
}

/** 내 원두 중 이름이 같은 것(띄어쓰기·대소문자·머리표 무시) */
export const sameBean = (beans: Bean[], name: string) => beans.find((b) => loose(b.name) === loose(name))

const sameSlot = (a: Brew, b: Brew) => a.isIced === b.isIced && a.method === b.method && a.variant === b.variant

/**
 * 가져오기 결과를 내 원두에 합친다. 같은 이름 원두가 있으면 정보를 갱신하고, 들어온 ★레시피는
 * 같은 서빙 × 드리퍼 × 변형의 기존 ★를 대신한다 — 앱 regenerate와 같게 평점 0인 ★는 지우고, 평점 준 기록은 ★만 뗀다.
 */
export function mergeImport(existing: Bean | undefined, imp: ImportResult): Bean {
  const base: Bean = existing ?? { id: uuid(), createdAt: now(), updatedAt: now(), brews: [], ...imp.bean }
  const info = Object.fromEntries(Object.entries(imp.bean).filter(([, v]) => (Array.isArray(v) ? v.length : v !== '')))
  let brews = [...base.brews]
  for (const nb of imp.brews) {
    if (nb.isFavorite) {
      brews = brews.flatMap((o) => {
        if (!(o.isFavorite && sameSlot(o, nb))) return [o]
        if (o.rating) return [{ ...o, isFavorite: false, updatedAt: now() }]
        return []
      })
    }
    brews.push(nb)
  }
  return { ...base, ...info, isBlend: imp.bean.isBlend || (existing?.isBlend ?? false), brews, updatedAt: now() }
}

/** 앱 백업 파일(Settings › 내보내기, Sync/Snapshot.swift) → 원두 목록 */
export function parseSnapshot(text: string): Bean[] {
  const root = JSON.parse(text)
  if (!Array.isArray(root?.beans)) throw new Error('앱 백업 파일이 아닙니다 (beans 없음)')
  if ((root.schemaVersion ?? 1) > 1) throw new Error('더 새로운 앱의 백업 파일입니다')
  return root.beans.map((b: any): Bean => ({
    id: str(b.uuid) || uuid(),
    name: str(b.name), roaster: str(b.roaster), country: str(b.country), region: str(b.region), farm: str(b.farm),
    altitude: str(b.altitude), variety: str(b.variety), process: str(b.process), roastLevel: str(b.roastLevel),
    url: str(b.url), memo: str(b.memo), cupNotes: (b.cupNotes ?? []).map(str), isBlend: b.isBlend === true,
    updatedAt: str(b.updatedAt) || now(), createdAt: str(b.createdAt) || str(b.updatedAt) || now(),
    brews: (b.brews ?? []).map((r: any): Brew => ({
      uuid: str(r.uuid) || uuid(), date: str(r.date) || now(), updatedAt: str(r.updatedAt) || str(r.date) || now(),
      method: str(r.method), isIced: r.isIced === true,
      doseGrams: num(r.doseGrams), waterGrams: num(r.waterGrams), iceGrams: num(r.iceGrams), waterTempC: num(r.waterTempC),
      grind: str(r.grind), time: str(r.time), notes: str(r.notes), variant: str(r.variant),
      isFavorite: r.isFavorite === true, rating: num(r.rating) ?? 0,
      steps: (r.steps ?? []).map((s: any) => ({ atSeconds: num(s.atSeconds) ?? 0, grams: num(s.grams) ?? 0, note: str(s.note) })),
    })),
  }))
}

const EPOCH = '1970-01-01T00:00:00.000Z'   // updatedAt 없는 2026-12 이전 웹 기록 — 앱 FirestoreSync.epoch와 같게 가장 오래된 것으로
const ms = (s?: string) => Date.parse(s || EPOCH) || 0

/**
 * 앱 백업 → 내 원두. 앱 Snapshot.merge처럼 원두·기록마다 더 최근에 고친 쪽을 남기고, 백업에 없는 기록은 그대로 둔다.
 * 바뀐 원두만 돌려준다 — 안 바뀐 문서를 다시 쓰면 updateTime이 올라 앱 동기화가 충돌로 한 번 더 돈다.
 */
export function mergeSnapshot(mine: Bean[], backup: Bean[]): Bean[] {
  return backup.flatMap((nb) => {
    const old = mine.find((b) => b.id === nb.id)
    if (!old) return [nb]
    const newer = ms(nb.updatedAt) > ms(old.updatedAt)
    let changed = newer
    const brews = [...old.brews]
    for (const r of nb.brews) {
      const i = brews.findIndex((o) => o.uuid === r.uuid)
      if (i < 0) { brews.push(r); changed = true } else if (ms(r.updatedAt) > ms(brews[i].updatedAt)) { brews[i] = r; changed = true }
    }
    return changed ? [{ ...(newer ? nb : old), id: old.id, createdAt: old.createdAt ?? nb.createdAt, brews }] : []
  })
}

// MARK: - Firestore 문서 읽기

const list = (v: unknown): any[] => (Array.isArray(v) ? v : [])

/**
 * Firestore 문서 → Bean. 규칙은 모양을 대략만 보므로(본인 문서엔 무엇이든 쓸 수 있음) 보는 쪽에서 타입을 맞춘다 —
 * 틀린 문서 하나로 팀원 화면이 통째로 깨지지 않게(2026-12-03 보안 점검). 모르는 키는 버리지 않고 아는 키만 바로잡는다
 */
export function beanOf(id: string, d: any): Bean {
  const s = (k: string) => str(d?.[k])
  return {
    id, name: s('name') || '(이름 없음)', roaster: s('roaster'), country: s('country'), region: s('region'), farm: s('farm'), altitude: s('altitude'),
    variety: s('variety'), process: s('process'), roastLevel: s('roastLevel'), url: s('url'), memo: s('memo'),
    cupNotes: list(d?.cupNotes).map(str).filter(Boolean), isBlend: d?.isBlend === true,
    updatedAt: s('updatedAt') || EPOCH, ...(s('createdAt') ? { createdAt: s('createdAt') } : {}),
    brews: list(d?.brews).filter((r) => r && typeof r === 'object').map((r: any): Brew => ({
      uuid: str(r.uuid) || uuid(), date: str(r.date) || EPOCH, method: str(r.method), isIced: r.isIced === true,
      doseGrams: num(r.doseGrams), waterGrams: num(r.waterGrams), iceGrams: num(r.iceGrams), waterTempC: num(r.waterTempC),
      grind: str(r.grind), time: str(r.time), notes: str(r.notes), variant: str(r.variant), isFavorite: r.isFavorite === true, rating: num(r.rating) ?? 0,
      steps: list(r.steps).map((x: any) => ({ atSeconds: num(x?.atSeconds) ?? 0, grams: num(x?.grams) ?? 0, note: str(x?.note) })),
      ...(str(r.updatedAt) ? { updatedAt: str(r.updatedAt) } : {}),
    })),
  }
}

/** 회원 사진은 Google 프로필 사진 주소만(다른 주소는 보는 사람 IP를 남기는 추적 이미지가 될 수 있음) */
export const safePhoto = (url: unknown) => (/^https:\/\/lh[0-9]+\.googleusercontent\.com\//.test(str(url)) ? str(url) : '')

// MARK: - AI 맛 보정 (앱 AIRecipe.calibrate·CalibrateSheet와 같은 요청·저장 규칙)

/** 프리셋 = 프롬프트 '맛 표현별 기본 진단' 제목과 같은 말(모델이 진단표를 그대로 타게). 앱 AIRecipe.tastePresets와 같은 목록 */
export const TASTE_PRESETS: [string, string[]][] = [
  ['맛', ['쓴맛이 난다', '떫다 / 입안이 마른다', '시다 / 산미가 날카롭다', '밋밋하다 / 물 같다', '너무 진하다', '단맛이 부족하다']],
  ['향', ['향이 안 난다', '산미가 향을 가린다', '탄 맛 / 스모키', '여운이 짧다']],
  ['추출', ['물이 너무 빨리 빠졌다', '물이 너무 늦게 빠졌다']],
]

export interface Feedback { picks: string[]; memo: string; time: string }

/** 보정 요청문: 원두 한 줄 + 이전 레시피 JSON(가져오기 스키마, 키는 가나다·알파벳순) + 피드백 */
export function calibrationText(bean: Bean, brew: Brew, f: Feedback): string {
  const prev = {
    doseGrams: brew.doseGrams, grind: brew.grind, iceGrams: brew.isIced ? brew.iceGrams : null, iced: brew.isIced, method: brew.method,
    notes: brew.notes, steps: brew.steps.map((s) => ({ at: timeText(s.atSeconds), grams: s.grams, note: s.note })),
    time: brew.time, variant: brew.variant, waterGrams: brew.waterGrams, waterTempC: brew.waterTempC,
  }
  const info = [bean.name, bean.roaster, bean.country, bean.process, bean.roastLevel].filter(Boolean).join(' / ')
  // 쓸 그라인더를 명시 — 없으면 AI가 프롬프트 기본 5대를 다시 적음(2026-12-03 8건 측정: 명시 전 4건 → 명시 후 0건)
  const grinders = [...new Set(grindParts(brew.grind).map(grinderName))]
  return [
    `원두: ${info}${bean.cupNotes.length ? ` / 컵노트 ${bean.cupNotes.join(', ')}` : ''}`,
    `이전 레시피:\n${JSON.stringify(prev)}`,
    grinders.length && `쓸 그라인더: ${grinders.join(', ')} (이전 표기 그대로, 다른 그라인더는 grind·notes 어디에도 적지 말 것)`,
    `피드백: ${f.picks.length ? f.picks.join(', ') : '(고른 항목 없음 — 메모 참고)'}`,
    f.memo.trim() && `메모: ${f.memo.trim()}`,
    f.time.trim() && `실제 추출 시간: ${f.time.trim()}`,
  ].filter(Boolean).join('\n')
}

/** "타임모어 C3S 14클릭" → "타임모어 C3S", "홀츠클로츠 E80 35 Step" → "홀츠클로츠 E80" */
const grinderName = (part: string) => part.replace(/\s+[\d.~–-]+\s*(클릭|step|단계)?\s*(\(추정\))?\s*$/i, '').trim()

/**
 * 레시피 분쇄 값을 내 그라인더('내 장비') 것과 나머지로 — 카드는 내 값만 크게, 나머지는 접음(2026-12-10 UX 진단: 젖은 손으로
 * 칩 5개 중 내 것을 찾다 옆 값을 읽음). 내 장비가 그라인더 전부(기본값)거나 맞는 게 없으면 고를 근거가 없어 전부 mine.
 * 표기가 제각각이라("S5 PRO 6.1" ↔ "타임모어 S5 PRO", "매버릭 85클릭" ↔ "홀츠클로츠 매버릭 1.0") 띄어쓰기 빼고 어느 쪽이든 포함하면 같은 것
 */
/** 봇을 막아 AI(Gemini 링크 읽기)가 못 여는 쇼핑몰 이름, 아니면 null — 2026-12-11 실측: 스마트스토어 429, 쿠팡 403. 앱 Models.swift blockedShop과 같은 규칙 */
export function blockedShop(url: string): string | null {
  let h: string
  try { h = new URL(url.trim()).hostname } catch { return null }
  return /(^|\.)(smartstore|brand)\.naver\.com$/.test(h) ? '네이버 스마트스토어' : /(^|\.)coupang\.com$/.test(h) ? '쿠팡' : null
}

export function splitGrind(grind: string, myGrinders: string[]): { mine: string[]; others: string[] } {
  const parts = grindParts(grind)
  if (myGrinders.length >= GRINDERS.length) return { mine: parts, others: [] }
  const key = (s: string) => s.replace(/\s+/g, '').toLowerCase()
  const isMine = (p: string) => { const n = key(grinderName(p)); return !!n && myGrinders.some((g) => key(g).includes(n) || n.includes(key(g))) }
  const mine = parts.filter(isMine)
  return mine.length ? { mine, others: parts.filter((p) => !isMine(p)) } : { mine: parts, others: [] }
}

/**
 * AI 보정 결과를 이전 레시피 자리에 맞춘다: 서빙·드리퍼·변형은 이전 그대로, 그라인더는 이전에 있던 것만
 * (2026-12-03 실측 4건 중 2건이 이전 메모에 적힌 매버릭을 grind에 끼워 넣음 — 지침으로는 안 막혀 코드로)
 */
export function fitCalibration(old: Brew, next: Brew): Brew {
  // 이름이 서로 포함되면 같은 그라인더("코만단테 22클릭"으로 적힌 옛 기록 ↔ AI의 "코만단테 C40 23클릭" — 2026-12-03 앱 실측)
  const had = grindParts(old.grind).map(grinderName)
  const kept = grindParts(next.grind).filter((p) => { const n = grinderName(p); return had.some((h) => h.includes(n) || n.includes(h)) })
  // AI가 iced를 빠뜨리면 parseImport가 얼음을 null로 둠 → 이전 얼음 유지
  return { ...next, method: old.method, isIced: old.isIced, variant: old.variant, iceGrams: old.isIced ? next.iceGrams ?? old.iceGrams : null,
    grind: had.length && kept.length ? kept.join(' · ') : next.grind }
}

/**
 * 보정 결과 저장: 마셔 본 이전 레시피는 지우지 않고 기록으로(평점을 줬으면 그 값), 새 레시피는 같은 자리(서빙·드리퍼·변형) ★.
 * 같은 자리의 다른 ★도 뗀다(보정 기록에서 옛 버전을 보고 보정했거나 팀원의 '최근 기록'을 가져와 보정한 경우). 차수는 numberCalibration.
 * 원두 정보는 건드리지 않는다. 바뀐 기록마다 updatedAt을 올려야 앱 동기화가 되돌리지 않음
 */
export function applyCalibration(bean: Bean, old: Brew, next: Brew, rating: number | null): Bean {
  const t = now()
  const brews = bean.brews.map((b) => (b.uuid === old.uuid ? { ...b, isFavorite: false, rating: rating ?? b.rating, updatedAt: t }
    : b.isFavorite && sameSlot(b, old) ? { ...b, isFavorite: false, updatedAt: t } : b))
  return { ...bean, updatedAt: t, brews: [...brews, { ...numberCalibration(bean, old, fitCalibration(old, next)), isFavorite: true, rating: 0, date: t, updatedAt: t }] }
}

const CAL = /(\*\*보정\s*)(\d+)(\s*차)/
/** notes 맨 앞 `**보정 N차**`의 N, 없으면 0 */
export const calibrationNo = (notes: string) => Number(notes.match(CAL)?.[2] ?? 0)

/** 같은 자리(서빙·드리퍼·변형)의 레시피 전부, 오래된 순 — 보정 기록. 같은 시각이면 차수 순(가져오기+보정은 같은 밀리초일 수 있음) */
export const slotHistory = (bean: Bean, brew: Brew) => bean.brews.filter((b) => sameSlot(b, brew))
  .sort((a, b) => ms(a.date) - ms(b.date) || calibrationNo(a.notes) - calibrationNo(b.notes))

/**
 * 보정 기록 이름(i = slotHistory 순번) — notes의 차수(카드 설명과 같은 이름). 차수가 없으면 맨 처음 것만 '보정 전',
 * 나머지는 '기록'(앱 '추출 끝' 기록은 notes를 복사하지 않아 보정 뒤에 내린 것도 차수가 없음)
 */
export const historyLabel = (b: Brew, i = 0) => { const n = calibrationNo(b.notes); return n ? `${n}차 보정` : i === 0 ? '보정 전' : '기록' }

/**
 * 보정 차수 = 그 자리 가장 큰 차수 + 1. AI는 이전 레시피 다음 차수를 적어서 되돌린 뒤 보정하면 같은 차수가 또 나옴.
 * 제목이 없으면 붙인다. 앱에서 한 보정은 AI 차수 그대로라 목록은 차수가 겹치거나 빠져도 날짜 순으로 보임
 */
export function numberCalibration(bean: Bean, old: Brew, next: Brew): Brew {
  const n = Math.max(calibrationNo(old.notes), ...slotHistory(bean, old).map((b) => calibrationNo(b.notes))) + 1
  return { ...next, notes: CAL.test(next.notes) ? next.notes.replace(CAL, `$1${n}$3`) : `**보정 ${n}차**\n${next.notes}` }
}

/** 보정 기록에서 되돌리기 — 앱 Bean.setFavorite와 같음: 이 기록을 ★로, 같은 자리의 다른 ★는 기록으로(지우지 않아 다시 앞으로 갈 수 있음) */
export function restoreBrew(bean: Bean, brew: Brew): Bean {
  const t = now()
  return { ...bean, updatedAt: t, brews: bean.brews.map((b) => (b.uuid === brew.uuid ? { ...b, isFavorite: true, updatedAt: t }
    : b.isFavorite && sameSlot(b, brew) ? { ...b, isFavorite: false, updatedAt: t } : b)) }
}

// MARK: - 추출 기록 남기기·편집 (앱 BrewFormView와 같은 규칙 — 2026-12-24 팀원 피드백 "추출로그 기록", "레시피 수동 수정")

/** 새 기록: 레시피 값만 복사(앱 Brew.copyRecipe) — 날짜·평점·★·노트는 비움(노트의 '보정 N차'가 따라오면 보정으로 셈) */
export function newBrew(t?: Brew): Brew {
  const at = now()
  return {
    uuid: uuid(), date: at, updatedAt: at, notes: '', rating: 0, isFavorite: false,   // 기록은 ★가 되지 않는다(★는 '★ 기준 레시피로'로만, 앱과 같음 2026-12-24)
    method: t?.method ?? 'V60', isIced: t?.isIced ?? false, variant: t?.variant ?? '', doseGrams: t?.doseGrams ?? null, waterGrams: t?.waterGrams ?? null,
    iceGrams: t?.iceGrams ?? null, waterTempC: t?.waterTempC ?? null, grind: t?.grind ?? '', time: t?.time ?? '', steps: (t?.steps ?? []).map((s) => ({ ...s })),
  }
}

/** 기록 폼 입력(글자 그대로) */
export interface BrewForm {
  isIced: boolean; date: string; method: string; dose: string; ice: string; temp: string; grind: string
  steps: { at: string; grams: string; note: string }[]; water: string; time: string; rating: number; isFavorite: boolean; variant: string; notes: string
}
/** ISO → datetime-local 값(이 기기 시간대, 분까지) */
export const localTime = (iso: string) => { const d = new Date(iso); return new Date(d.getTime() - d.getTimezoneOffset() * 60_000).toISOString().slice(0, 16) }
const numText = (n: number | null) => (n === null ? '' : String(n))
export const formOf = (b: Brew): BrewForm => ({
  isIced: b.isIced, date: localTime(b.date), method: b.method, dose: numText(b.doseGrams), ice: numText(b.iceGrams), temp: numText(b.waterTempC), grind: b.grind,
  steps: b.steps.map((s) => ({ at: timeText(s.atSeconds), grams: String(s.grams), note: s.note })), water: numText(b.waterGrams), time: b.time,
  rating: b.rating, isFavorite: b.isFavorite, variant: b.variant, notes: b.notes,
})

/**
 * 폼 → 기록. 틀린 칸이 있으면 오류 문구(string). 앱이 읽는 타입 그대로: g은 숫자·null, 온도·단계 시각은 정수(앱 PourStep.atSeconds가 Int라
 * 소수가 오면 그 원두 동기화가 깨짐). 물을 비우면 마지막 단계 g(앱처럼), 얼음은 ICED만. 날짜를 안 바꿨으면 초·밀리초까지 그대로(보정 기록 순서 유지)
 */
export function brewFromForm(base: Brew, f: BrewForm): Brew | string {
  const grams = (v: string, label: string) => (!v.trim() ? null : amount(v) ?? `${label}을(를) 숫자로 적어 주세요`)
  const dose = grams(f.dose, '원두'), ice = f.isIced ? grams(f.ice, '얼음') : null, temp = grams(f.temp, '물 온도')
  for (const v of [dose, ice, temp]) if (typeof v === 'string') return v
  const steps: Step[] = []
  for (const [i, s] of f.steps.entries()) {
    if (!s.at.trim() && !s.grams.trim() && !s.note.trim()) continue   // 빈 줄은 버림
    const at = secondsFrom(s.at), g = s.grams.trim() === '0' ? 0 : amount(s.grams)   // 0g 단계(린싱·대기)도 있음
    if (at === null) return `${i + 1}단계 시각을 0:30처럼 적어 주세요`
    if (g === null) return `${i + 1}단계 g을 숫자로 적어 주세요`
    steps.push({ atSeconds: at, grams: g, note: s.note.trim() })
  }
  const water = f.water.trim() ? amount(f.water) : steps.at(-1)?.grams ?? null
  if (water === null && f.water.trim()) return '물 총량을 숫자로 적어 주세요'
  if (!f.method) return '추출 방식을 골라 주세요'
  if (!f.date || Number.isNaN(Date.parse(f.date))) return '날짜를 확인해 주세요'
  const date = f.date === localTime(base.date) ? base.date : new Date(f.date).toISOString()
  return {
    ...base, isIced: f.isIced, date, method: f.method, doseGrams: dose as number | null, iceGrams: ice as number | null,
    waterTempC: temp === null ? null : Math.round(temp as number), grind: f.grind.trim(), steps, waterGrams: water, time: f.time.trim(),
    rating: Math.max(0, Math.min(5, Math.round(f.rating))), isFavorite: f.isFavorite, variant: f.variant, notes: f.notes,   // 드리퍼·변형은 다듬지 않음 — 글자가 바뀌면 다른 자리(slot)가 됨
  }
}

/** 기록 저장(앱 BrewFormView save + Bean.setFavorite): uuid로 바꾸거나 더함, ★면 같은 자리의 다른 ★는 기록으로. bean은 저장 순간의 최신 문서 */
export function upsertBrew(bean: Bean, brew: Brew): Bean {
  const t = now()
  const saved: Brew = { ...brew, iceGrams: brew.isIced ? brew.iceGrams : null, updatedAt: t }
  const brews = bean.brews.map((b) => (b.uuid === saved.uuid ? saved : saved.isFavorite && b.isFavorite && sameSlot(b, saved) ? { ...b, isFavorite: false, updatedAt: t } : b))
  return { ...bean, updatedAt: t, brews: brews.includes(saved) ? brews : [...brews, saved] }
}

/** 기록 삭제 — 저장할 때 saveBeans의 goneBrews에 uuid를 같이 넘겨야 앱이 되살리지 않음 */
export const removeBrew = (bean: Bean, id: string): Bean => ({ ...bean, updatedAt: now(), brews: bean.brews.filter((b) => b.uuid !== id) })

/** 추출 기록 목록 — 최근 것 먼저(앱 BeanDetailView brews) */
export const brewLog = (bean: Bean) => [...bean.brews].sort((a, b) => ms(b.date) - ms(a.date))

/** 팀원 원두 화면에 보이는 레시피(서빙마다 ★, 없으면 최근 기록) — 팀원 기록·평점은 빼고 레시피만 */
export const sharedRecipes = (bean: Bean): Brew[] => [true, false].flatMap((iced) => favoriteBrews(bean, iced)).map((b) => ({ ...b, rating: 0 }))

/**
 * 팀원 원두 → 내 원두. 새 id·uuid·시각(같은 id면 팀원 원두를 지운 톰스톤에 걸리고, 시각이 옛것이면 앱 동기화가 되돌림).
 * 같은 이름이 내게 있으면 그 원두에 레시피만 더한다 — 내 정보·메모는 그대로, 같은 자리 내 ★는 지우지 않고 ★만 뗀다(자리마다 ★ 하나)
 */
export function copyBean(mine: Bean[], src: Bean, brews: Brew[]): Bean {
  const t = now()
  const fresh = brews.map((b) => ({ ...b, uuid: uuid(), date: t, updatedAt: t }))
  const existing = sameBean(mine, src.name)
  if (!existing) return { ...src, id: uuid(), createdAt: t, updatedAt: t, brews: fresh }
  const kept = existing.brews.map((o) => (o.isFavorite && fresh.some((n) => n.isFavorite && sameSlot(o, n)) ? { ...o, isFavorite: false, updatedAt: t } : o))
  return { ...existing, updatedAt: t, brews: [...kept, ...fresh] }
}

/**
 * 팀원 원두에서 AI 맛 보정 → 내 원두로. 보정한 레시피를 먼저 가져온 뒤 내 원두와 같은 applyCalibration으로 저장 모양을 맞춘다
 * (팀원 레시피는 이번 평점과 함께 기록, 보정 레시피가 같은 자리 ★). 내게 없던 원두면 팀원의 다른 레시피도 함께 가져온다
 */
export function copyCalibrated(mine: Bean[], src: Bean, old: Brew, next: Brew, rating: number | null): Bean {
  const picked = sameBean(mine, src.name) ? [] : sharedRecipes(src)
  if (!picked.some((b) => b.uuid === old.uuid)) picked.push({ ...old, rating: 0 })
  const copy = copyBean(mine, src, picked)
  const twin = copy.brews[copy.brews.length - picked.length + picked.findIndex((b) => b.uuid === old.uuid)]
  return applyCalibration(copy, twin, next, rating)
}

/** 보정 미리보기: 바뀐 값만 [항목, 이전, 새] */
export function recipeChanges(a: Brew, b: Brew): [string, string, string][] {
  const g = (n: number | null) => (n === null ? '—' : gramsText(n))
  const c = (n: number | null) => (n === null ? '—' : `${n}℃`)
  const ga = grindParts(a.grind), gb = grindParts(b.grind)
  const rows: [string, string, string][] = [
    ['원두', g(a.doseGrams), g(b.doseGrams)], ['물', g(a.waterGrams), g(b.waterGrams)],
    ...(a.isIced ? [['얼음', g(a.iceGrams), g(b.iceGrams)] as [string, string, string]] : []),
    ['온도', c(a.waterTempC), c(b.waterTempC)], ['시간', a.time || '—', b.time || '—'],
    ...Array.from({ length: Math.max(ga.length, gb.length) }, (_, i) => ['분쇄', ga[i] ?? '—', gb[i] ?? '—'] as [string, string, string]),
    ['단계', a.steps.map((s) => `${timeText(s.atSeconds)} ${s.grams}`).join(' · '), b.steps.map((s) => `${timeText(s.atSeconds)} ${s.grams}`).join(' · ')],
  ]
  return rows.filter(([, x, y]) => x !== y)
}

/** notes 맨 앞 `**보정 N차**` 섹션(다음 `**` 제목 전까지). 없으면 '' */
export function calibrationNote(notes: string): string {
  const m = notes.match(/\*\*보정[^*]*\*\*[\s\S]*?(?=\n\s*\*\*|$)/)
  return m ? m[0].trim() : ''
}

// MARK: - 표시

/**
 * 원두 즐겨찾기(♥)와 별점(0 = 없음) — 2026-12-16 팀원 요청. 기준 레시피 ★(Brew.isFavorite)·기록 평점(Brew.rating)과 다른, 원두 자체의 표시.
 * 원두 문서가 아니라 회원 문서 marks에 둔다: 0.9.15 이하 앱은 동기화 때 원두 문서를 아는 칸만으로 통째로 다시 써서 새 칸이 지워진다
 */
export interface Mark { liked: boolean; score: number }
export type Marks = Record<string, Mark>
export const NO_MARKS: Marks = {}

/** 회원 문서의 marks → 타입을 맞춘 표시(남의 문서엔 무엇이든 있을 수 있음, beanOf와 같은 이유) */
export function marksOf(raw: unknown): Marks {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return NO_MARKS
  return Object.fromEntries(Object.entries(raw).map(([id, m]: [string, any]) =>
    [id, { liked: m?.liked === true, score: Math.max(0, Math.min(5, Math.round(num(m?.score) ?? 0))) }]))
}

/** 원두 목록 정렬 — 앱과 같은 세 가지. 최신순은 만든 날짜(옛 웹 문서는 createdAt이 없어 updatedAt). 별점순은 높은 점수 먼저, 같은 점수·별점 없음은 최신순 */
export const BEAN_SORTS = [['recent', '최신순'], ['name', '이름순'], ['score', '별점순']] as const
export type BeanSort = (typeof BEAN_SORTS)[number][0]
export function sortBeans(beans: Bean[], by: BeanSort, marks: Marks = NO_MARKS): Bean[] {
  const recent = (a: Bean, b: Bean) => ms(b.createdAt ?? b.updatedAt) - ms(a.createdAt ?? a.updatedAt)
  const score = (b: Bean) => marks[b.id]?.score ?? 0
  return [...beans].sort(by === 'name' ? (a, b) => a.name.localeCompare(b.name, 'ko') : by === 'score' ? (a, b) => score(b) - score(a) || recent(a, b) : recent)
}

const methodRank = (m: string) => { const i = BREW_METHODS.indexOf(m); return i < 0 ? BREW_METHODS.length : i }

/** 서빙(HOT/ICED)의 ★ 레시피, 드리퍼 목록 순. ★가 없으면 가장 최근 기록 하나 */
export function favoriteBrews(bean: Bean, iced: boolean): Brew[] {
  const same = bean.brews.filter((b) => b.isIced === iced)
  const stars = same.filter((b) => b.isFavorite)
    .sort((a, b) => methodRank(a.method) - methodRank(b.method) || a.variant.localeCompare(b.variant))
  if (stars.length) return stars
  const latest = same.reduce<Brew | null>((m, b) => (!m || b.date > m.date ? b : m), null)
  return latest ? [latest] : []
}

/** 변형마다 첫 드리퍼 하나 — 카드 목록 */
export function recipeCards(bean: Bean, iced: boolean): Brew[] {
  const seen = new Set<string>()
  return favoriteBrews(bean, iced).filter((b) => !seen.has(b.variant) && !!seen.add(b.variant))
}

/** 같은 서빙·변형의 ★ 레시피들 — 드리퍼 탭 */
export function dripperSiblings(bean: Bean, brew: Brew): Brew[] {
  const list = favoriteBrews(bean, brew.isIced).filter((b) => b.variant === brew.variant)
  return list.includes(brew) ? list : [brew]
}

/** "4~5 g/s · 가는 나선형" → ["4~5 g/s", "가는 나선형"] */
export function flowSplit(note: string): [string | null, string] {
  const m = note.match(/\d+(\.\d+)?(\s*[~–-]\s*\d+(\.\d+)?)?\s*g\/s/)
  if (!m || m.index === undefined) return [null, note]
  const flow = m[0].replace(/\s/g, '').replace('g/s', ' g/s')
  const rest = (note.slice(0, m.index) + note.slice(m.index + m[0].length)).replace(/^[\s·,—\-()]+|[\s·,—\-()]+$/g, '')
  return [flow, rest]
}

export const grindParts = (grind: string) => grind.split('·').map((s) => s.trim()).filter(Boolean)
/** AI가 원두를 못 알아보고 지어낸 결과(2026-12-03 실측: `미지의 블렌드 (추정)` / 로스터 `미확인 (추정)`) — 앱 BeanImport.isUnidentified와 같은 기준 */
export const isUnidentified = (imp: { bean: { name: string; roaster: string } }) =>
  [imp.bean.name, imp.bean.roaster].some((s) => s.includes('(추정)') || s.includes('미확인')) || !imp.bean.name.trim()

const fmt = (n: number) => (Math.round(n * 10) / 10).toString()
export const gramsText = (g: number) => `${fmt(g)}g`

export function ratioText(dose: number | null, water: number | null): string | null {
  return dose && water && dose > 0 ? `1:${fmt(water / dose)}` : null
}

/** ICED는 (물+얼음)/원두. 얼음이 없으면 null */
export function finalRatioText(b: Brew): string | null {
  if (!b.isIced) return ratioText(b.doseGrams, b.waterGrams)
  return b.waterGrams !== null && b.iceGrams !== null ? ratioText(b.doseGrams, b.waterGrams + b.iceGrams) : null
}

/* ── 용량·원두 직접 입력 ── 앱 Models.swift Portion·scaled·withDose와 같은 규칙(테스트 값도 같음) — 한쪽만 고치지 말 것 */
export type Strength = 'normal' | 'light' | 'strong'
export const STRENGTHS: [Strength, string, number][] = [['normal', '기본', 1], ['light', '연하게', 0.75], ['strong', '진하게', 1.2]]
/** 입력 칸 글자 그대로. 비우면 레시피대로. ml = 완성 음료 양 */
export interface Portion { ml: string; dose: string; strength: Strength }
export const ORIGINAL: Portion = { ml: '', dose: '', strength: 'normal' }

/** "17,5" → 17.5. 빈칸·0 이하·숫자가 아니거나 5,000 초과(잘못 친 값)면 null */
export function amount(text: string): number | null {
  const n = Number(text.trim().replace(',', '.'))
  return n > 0 && n <= 5000 ? n : null
}

/** 완성 음료(HOT = 물 + 단계 설명에만 적힌 바이패스 온수, ICED = 물 + 얼음). 얼음 g를 모르면 null */
export function totalGrams(b: Brew): number | null {
  if (b.waterGrams === null) return null
  if (b.isIced) return b.iceGrams === null ? null : b.waterGrams + b.iceGrams
  const bypass = b.steps.map((s) => s.note.match(/온수\s*(\d+(?:\.\d+)?)\s*g/)?.[1]).find(Boolean)
  return b.waterGrams + Number(bypass ?? 0)
}

/** 모든 양을 k배(단계·얼음은 정수, 원두 0.5g, 단계 설명의 "온수·얼음 N g"도). 시각·온도·분쇄는 그대로 */
function scaleBrew(b: Brew, k: number): Brew {
  if (!(k > 0) || k === 1) return b
  const by = (n: number) => Math.round(n * k)
  const steps = b.steps.map((s) => ({
    ...s, grams: by(s.grams), note: s.note.replace(/(온수|얼음)(\s*)(\d+(?:\.\d+)?)(\s*g)/g, (_, w, sp, n, g) => `${w}${sp}${by(Number(n))}${g}`),
  }))
  return {
    ...b, steps, waterGrams: steps.at(-1)?.grams ?? (b.waterGrams === null ? null : by(b.waterGrams)),
    iceGrams: b.isIced && b.iceGrams !== null ? by(b.iceGrams) : null, doseGrams: b.doseGrams === null ? null : Math.round(b.doseGrams * k * 2) / 2,
  }
}

/** 원두만 grams로. 블룸은 원두 비율대로, 중간 푸어는 간격을 유지해 다시 나눔. 0.5g 미만 차이(반올림)면 푸어는 그대로 */
function withDose(b: Brew, grams: number, variant: string): Brew {
  const next = { ...b, doseGrams: grams, variant }
  const bloom = b.steps[0]?.grams, final = b.steps.at(-1)?.grams
  if (!b.doseGrams || Math.abs(grams - b.doseGrams) < 0.5 || b.steps.length < 2 || !(final! > bloom!)) return next
  const first = Math.min(final!, Math.round((bloom! * grams) / b.doseGrams)), scale = (final! - first) / (final! - bloom!)
  return { ...next, steps: b.steps.map((s, i) => ({ ...s, grams: i === 0 ? first : i === b.steps.length - 1 ? s.grams : Math.round(first + (s.grams - bloom!) * scale) })) }
}

/** 용량·원두를 둘 다 적으면 비율은 그 둘이 정함 → 농도 버튼은 쉼 */
export const fixesRatio = (p: Portion) => amount(p.ml) !== null && amount(p.dose) !== null
export const isOriginal = (p: Portion) => amount(p.ml) === null && amount(p.dose) === null && p.strength === 'normal'

/** 보여 주기용 사본. uuid가 원본과 같으니 저장·보정·되돌리기에는 넘기지 말 것 */
export function applyPortion(b: Brew, p: Portion): Brew {
  const ml = amount(p.ml), dose = amount(p.dose)
  const [, name, factor] = STRENGTHS.find(([k]) => k === (fixesRatio(p) ? 'normal' : p.strength))!
  const variant = factor === 1 ? b.variant : name
  let plan = b
  if (ml !== null) { const total = totalGrams(b); if (total) plan = scaleBrew(b, ml / total) }
  else if (dose !== null && b.doseGrams) plan = scaleBrew(b, dose / b.doseGrams / factor)   // 연하게면 같은 원두에 물을 더
  if (dose !== null) return withDose(plan, dose, variant)
  return factor === 1 || !plan.doseGrams ? plan : withDose(plan, Math.round(plan.doseGrams * factor * 2) / 2, variant)
}

/** 드리퍼별 원두 상한 — 앱 Brew.doseCap */
export const doseCap = (method: string) => (method === '칼리타 101' ? 18 : method.includes('스위치') ? 25 : 30)

/** 비율이 레시피와 달라졌을 때 한 줄. 3% 안쪽(반올림)이면 null */
export function ratioNote(b: Brew, plan: Brew): string | null {
  const from = finalRatioText(b) ?? ratioText(b.doseGrams, b.waterGrams), to = finalRatioText(plan) ?? ratioText(plan.doseGrams, plan.waterGrams)
  if (!from || !to) return null
  const k = plan.doseGrams! / plan.waterGrams! / (b.doseGrams! / b.waterGrams!)
  if (Math.abs(k - 1) <= 0.03) return null
  const tip = k <= 0.6 || k >= 1.4 ? '차이가 커서 분쇄도·온도도 다시 맞추는 게 좋아요' : k < 1 ? '떫으면 한 눈금 굵게' : '텁텁하면 한 눈금 가늘게'
  return `비율 ${to} — 레시피(${from})보다 ${k < 1 ? '연해요' : '진해요'}. ${tip}`
}

export const roastColor = (level: string) => ROAST_LEVELS.find(([n]) => n === level)?.[1] ?? '#9C9A94'
export const roastIndex = (level: string) => ROAST_LEVELS.findIndex(([n]) => n === level)

/** "콜롬비아 · 브라질" → ["콜롬비아", "브라질"] (블렌드는 구성 산지마다) */
export const countryParts = (country: string) => country.split(/[·,/]/).map((s) => s.trim()).filter(Boolean)

export const flagged = (country: string) => (FLAGS[country] ? `${FLAGS[country]} ${country}` : country)

export function countryText(bean: Bean): string {
  const flag = FLAGS[bean.country]
  return flag ? `${flag} ${bean.country}` : bean.country
}

/** 메모 → 안전한 HTML: 이스케이프 후 **굵게**만. `~`는 그대로(취소선 없음), 줄바꿈 유지 */
export function memoHtml(text: string): string {
  const esc = text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
  return esc.replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>')
}

/** 업데이트 공지(web/public/notices.json, 웹·앱 공용). 최신이 앞. minBuild는 앱 전용(그 빌드부터 보임) */
export interface Notice {
  id: string; date?: string; title: string; minBuild?: number
  /** 구조화된 공지 — 요약 한 줄 · 소제목별 항목(이름·설명·어디서) · 맨 아래 안내. 없으면 body(예전 형식: **굵게**·줄바꿈만) */
  summary?: string; sections?: { title: string; items: { title: string; text?: string; path?: string }[] }[]; note?: string
  body?: string
}

/**
 * 띄울 공지 — seen(본 id들)이 없으면(처음 쓰는 브라우저) 가장 새 것 하나만(새로 온 사람에게 지난 소식이 쌓이지 않게),
 * 있으면 안 본 것 최대 3개. 닫으면 지금 있는 공지 전부를 본 것으로. 앱 Notices와 같은 규칙
 */
export function noticesToShow(notices: Notice[], seen: string[] | null): Notice[] {
  return seen === null ? notices.slice(0, 1) : notices.filter((n) => !seen.includes(n.id)).slice(0, 3)
}
