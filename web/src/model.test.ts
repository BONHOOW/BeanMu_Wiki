import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import {
  DEFAULT_EQUIPMENT, DRIPPERS, MAX_DRIPPERS, alignImport, canonicalMethod, dripperSiblings, equipmentOf, finalRatioText, flowSplit,
  grindParts, marksOf, memoHtml, mergeImport, mergeSnapshot, parseImport, parseSnapshot, recipeCards, secondsFrom, sortBeans,
  applyCalibration, beanOf, blockedShop, calibrationNote, calibrationText, copyBean, copyCalibrated, fitCalibration, recipeChanges, safePhoto, sharedRecipes,
  type Bean, historyLabel, restoreBrew, slotHistory, splitGrind, GRINDERS, noticesToShow, type Notice,
  applyPortion, type Brew, ORIGINAL, type Portion, ratioNote, totalGrams,
  brewFromForm, brewLog, formOf, newBrew, removeBrew, upsertBrew,
} from './model'
import { FLAVORS, flavorColor, flavorName } from './flavors'

const example = readFileSync(new URL('../../docs/import-example.json', import.meta.url), 'utf8')

describe('parseImport', () => {
  it('reads the prompt example: 6 favorites across 3 drippers, 5 grinders', () => {
    const r = parseImport('```json\n' + example + '\n```')   // 코드블록 감싸도 됨
    expect(r.brews).toHaveLength(6)
    expect(r.brews.every((b) => b.isFavorite)).toBe(true)
    expect(new Set(r.brews.map((b) => b.method))).toEqual(new Set(['V60', 'V60 NEO', 'V60 NEO 스위치']))
    for (const b of r.brews) {
      expect(grindParts(b.grind)).toHaveLength(5)
      expect(b.waterGrams).toBe(b.steps.at(-1)!.grams)
      expect(b.iceGrams === null).toBe(!b.isIced)
    }
  })

  it('normalizes legacy and alias input', () => {
    const r = parseImport(JSON.stringify({ bean: { name: 'x', blend: true }, brews: [
      { method: 'V60 ICED', iceGrams: 100, steps: [{ at: '0:30', grams: 40 }, { at: 75, grams: 200 }, { at: 'bad' }] },
      { method: '네오', iceGrams: 100, steps: [] },
    ] }))
    expect(r.bean.isBlend).toBe(true)
    expect(r.brews[0]).toMatchObject({ method: 'V60', isIced: true, iceGrams: 100, waterGrams: 200 })
    expect(r.brews[0].steps.map((s) => s.atSeconds)).toEqual([30, 75])   // grams 없는 단계 제거
    expect(r.brews[1]).toMatchObject({ method: 'V60 NEO', isIced: false, iceGrams: null })
  })

  it('cleans AI habits: name tags, unknown markers, 미디움, more than 5 notes', () => {
    const r = parseImport(JSON.stringify({ bean: { name: '[잔량 54kg] 예가체프 할로 베리티', country: '확인되지 않음', roastLevel: '미디움 라이트',
      cupNotes: ['a', 'b', 'c', 'd', 'e', 'f'] }, brews: [] }))
    expect(r.bean).toMatchObject({ name: '예가체프 할로 베리티', country: '', roastLevel: '미디엄 라이트', cupNotes: ['a', 'b', 'c', 'd', 'e'] })
    expect(parseImport('{"bean":{"name":"[드립백]"}}').bean.name).toBe('[드립백]')   // 머리표뿐이면 그대로
  })

  it('rejects missing name', () => {
    expect(() => parseImport('{"bean":{}}')).toThrow()
    expect(() => parseImport('nothing')).toThrow()
  })
})

describe('mergeImport', () => {
  it('replaces the same slot favorite instead of duplicating', () => {
    const first = mergeImport(undefined, parseImport(example))
    const again = mergeImport(first, parseImport(example))
    expect(again.id).toBe(first.id)
    expect(again.brews).toHaveLength(6)
    const iced = recipeCards(again, true)
    expect(iced).toHaveLength(1)
    expect(dripperSiblings(again, iced[0]).map((b) => b.method)).toEqual(['V60', 'V60 NEO', 'V60 NEO 스위치'])
  })
  it('keeps rated favorites as plain records like the app, stamps brews for sync', () => {
    const first = mergeImport(undefined, parseImport(example))
    const rated = { ...first, brews: first.brews.map((b, i) => (i === 0 ? { ...b, rating: 4 } : b)) }
    const again = mergeImport(rated, parseImport(example))
    expect(again.brews).toHaveLength(7)
    const kept = again.brews.find((b) => b.uuid === rated.brews[0].uuid)
    expect(kept?.isFavorite).toBe(false)
    expect(kept?.updatedAt).toBeTruthy()
    expect(again.brews.every((b) => b.updatedAt)).toBe(true)
    expect(first.createdAt).toBeTruthy()
  })
})

describe('alignImport', () => {
  it('matches existing name and roaster ignoring spaces and case', () => {
    const mine = mergeImport(undefined, parseImport(example))
    const owned = { ...mine, name: '게이샤 벤치 마지', roaster: '니토 로스터스' }
    const imp = parseImport(example)
    const [existing, aligned] = alignImport([owned], { ...imp, bean: { ...imp.bean, name: '게이샤 벤치마지', roaster: '니토로스터스' } })
    expect(existing?.id).toBe(owned.id)
    expect(aligned.bean.name).toBe('게이샤 벤치 마지')
    expect(aligned.bean.roaster).toBe('니토 로스터스')
    const tagged = { ...owned, id: 'tagged', name: '[신규입고] 케냐 미샤디' }   // 머리표 붙은 채 저장된 원두
    expect(alignImport([tagged], { ...imp, bean: { ...imp.bean, name: '케냐 미샤디' } })[0]?.id).toBe('tagged')
    const [none, fresh] = alignImport([owned], { ...imp, bean: { ...imp.bean, name: '새 원두', roaster: 'NEW Roasters' } })
    expect(none).toBeUndefined()
    expect(fresh.bean.roaster).toBe('NEW Roasters')
  })
})

describe('parseSnapshot', () => {
  it('maps app backup records', () => {
    const beans = parseSnapshot(JSON.stringify({ schemaVersion: 1, beans: [{ uuid: 'B1', name: 'n', isBlend: true, brews: [
      { uuid: 'R1', method: 'V60', isIced: true, doseGrams: 20, waterGrams: 180, iceGrams: 120, steps: [{ atSeconds: 0, grams: 40, note: '' }] },
    ] }] }))
    expect(beans[0]).toMatchObject({ id: 'B1', isBlend: true })
    expect(finalRatioText(beans[0].brews[0])).toBe('1:15')
    expect(() => parseSnapshot('{"schemaVersion":2,"beans":[]}')).toThrow()
  })
})

describe('helpers', () => {
  it('splits flow targets out of notes', () => {
    expect(flowSplit('4~5 g/s · 가는 나선형')).toEqual(['4~5 g/s', '가는 나선형'])
    expect(flowSplit('센터 3 g/s')).toEqual(['3 g/s', '센터'])
    expect(flowSplit('밸브 열기')).toEqual([null, '밸브 열기'])
  })
  it('parses times and aliases', () => {
    expect(secondsFrom('1:15')).toBe(75)
    expect(secondsFrom('1:75')).toBeNull()
    expect(canonicalMethod('neo switch')).toBe('V60 NEO 스위치')
    expect(canonicalMethod('Kalita')).toBe('칼리타 101')
  })
  it('renders memo safely without strikethrough', () => {
    expect(memoHtml('**굵게** 3~4 g/s <b>')).toBe('<strong>굵게</strong> 3~4 g/s &lt;b&gt;')
  })
})

// 프롬프트 속 예시가 규칙을 어기면 AI가 그대로 베낀다(2026-11-26 실측: HOT V60 P1·memo 구조 불일치가 매번 복사됨)
describe('prompt example follows the prompt rules', () => {
  const imp = parseImport(example)
  const structure = (notes: string) => notes.match(/구조\s*([PS]\d)/)?.[1]
  it('uses P1 only for medium-dark or darker', () => {
    const dark = ['미디엄 다크', '다크', '베리 다크'].includes(imp.bean.roastLevel)
    for (const r of imp.brews) if (structure(r.notes) === 'P1') expect(dark).toBe(true)
  })
  it('memo dripper lines match each serving\'s actual structures', () => {
    for (const iced of [true, false]) {
      const line = imp.bean.memo.split('\n').find((l) => l.startsWith(`• 드리퍼 ${iced ? 'ICED' : 'HOT'}:`)) ?? ''
      const want = ['V60', 'V60 NEO', 'V60 NEO 스위치'].map((m) => structure(imp.brews.find((r) => r.isIced === iced && r.method === m)!.notes))
      expect(line.match(/V60 ([PS]\d) .*NEO ([PS]\d) .*스위치 ([PS]\d)/)?.slice(1)).toEqual(want)
    }
  })
  it('keeps S1 valve and P5 pour counts in range, water equals last step', () => {
    for (const r of imp.brews) {
      expect(r.waterGrams).toBe(r.steps.at(-1)!.grams)
      const st = structure(r.notes)
      if (st === 'P5') expect(r.steps.filter((x) => !/제거/.test(x.note)).length - 1).toBeGreaterThanOrEqual(4)
      if (st === 'S1') {
        const open = r.steps.find((x) => /밸브 열/.test(x.note))!.atSeconds
        expect(open).toBeGreaterThanOrEqual(120); expect(open).toBeLessThanOrEqual(150)
        expect(secondsFrom(r.time)).toBeGreaterThanOrEqual(180)
      }
    }
  })
})

describe('prompt example timing and grinder tips', () => {
  const imp = parseImport(example)
  it('keeps HOT P4 within 3:00~3:30 and names all five grinders in tips', () => {
    for (const r of imp.brews.filter((b) => !b.isIced && /구조\s*P4/.test(b.notes))) {
      expect(secondsFrom(r.time)).toBeGreaterThanOrEqual(180); expect(secondsFrom(r.time)).toBeLessThanOrEqual(210)
    }
    expect(imp.bean.memo).toMatch(/떫으면[^\n]*매버릭/)
    expect(imp.bean.memo).not.toMatch(/네 그라인더/)
  })
})

describe('equipment', () => {
  it('keeps only known items in list order, falls back to defaults, caps drippers', () => {
    expect(equipmentOf(undefined)).toEqual(DEFAULT_EQUIPMENT)
    expect(equipmentOf({ drippers: ['클레버', 'V60', '없는 드리퍼'], grinders: [] }))
      .toEqual({ drippers: ['V60', '클레버'], grinders: DEFAULT_EQUIPMENT.grinders })
    expect(equipmentOf({ drippers: DRIPPERS }).drippers).toHaveLength(MAX_DRIPPERS)
  })
  it('maps teammate dripper names', () => {
    expect(canonicalMethod('Hario Switch')).toBe('하리오 스위치')
    expect(canonicalMethod('오리가미 에어')).toBe('오리가미')
    expect(canonicalMethod('Clever Dripper')).toBe('클레버')
    expect(canonicalMethod('스위치')).toBe('V60 NEO 스위치')   // 본호님 ChatGPT 출력은 그대로
  })
})

describe('app alignment (2026-12-03)', () => {
  const brew = (uuid: string, updatedAt?: string) => ({ ...parseImport('{"bean":{"name":"x"},"brews":[{"method":"V60"}]}').brews[0], uuid, updatedAt })
  const bean = (id: string, updatedAt: string, brews: ReturnType<typeof brew>[], extra = {}) =>
    ({ ...parseImport('{"bean":{"name":"x"}}').bean, id, updatedAt, brews, ...extra })

  it('backup import keeps the newer side and never drops web-only brews', () => {
    const web = [bean('A', '2026-12-03T10:00:00.000Z', [brew('a1', '2026-12-03T10:00:00.000Z'), brew('a2')], { name: '웹에서 고침' }),
      bean('B', '2026-12-01T00:00:00.000Z', [brew('b1', '2026-12-01T00:00:00.000Z')])]
    const backup = [bean('A', '2026-12-02T00:00:00.000Z', [brew('a1', '2026-12-02T00:00:00.000Z'), brew('a2', '2026-12-02T00:00:00.000Z')], { name: '옛 이름' }),
      bean('B', '2026-12-01T00:00:00.000Z', [brew('b1', '2026-12-01T00:00:00.000Z')]),
      bean('C', '2026-12-02T00:00:00.000Z', [])]
    const out = mergeSnapshot(web, backup)
    expect(out.map((b) => b.id)).toEqual(['A', 'C'])   // B는 같아서 다시 쓰지 않음
    const a = out[0]
    expect(a.name).toBe('웹에서 고침')                   // 원두 정보는 웹이 더 최근
    expect(a.brews.find((r) => r.uuid === 'a1')?.updatedAt).toBe('2026-12-03T10:00:00.000Z')
    expect(a.brews.find((r) => r.uuid === 'a2')?.updatedAt).toBe('2026-12-02T00:00:00.000Z')   // updatedAt 없던 옛 웹 기록은 백업이 이김
    expect(mergeSnapshot(web, [bean('A', '2026-12-04T00:00:00.000Z', [])])[0].brews).toHaveLength(2)   // 백업에 없는 기록은 남김
  })

  it('sorts by recent (createdAt, falling back to updatedAt) or Korean name', () => {
    const list = [bean('1', '2026-12-01T00:00:00.000Z', [], { name: '나', createdAt: '2026-11-01T00:00:00.000Z' }),
      bean('2', '2026-12-02T00:00:00.000Z', [], { name: '가' }), bean('3', '2026-10-01T00:00:00.000Z', [], { name: '다', createdAt: '2026-12-03T00:00:00.000Z' })]
    expect(sortBeans(list, 'recent').map((b) => b.id)).toEqual(['3', '2', '1'])
    expect(sortBeans(list, 'name').map((b) => b.name)).toEqual(['가', '나', '다'])
    // 별점순: 높은 점수 먼저, 같은 점수와 별점 없음은 최신순
    expect(sortBeans(list, 'score', marksOf({ 1: { score: 5 }, 2: { liked: true } })).map((b) => b.id)).toEqual(['1', '3', '2'])
  })

  it('reads marks defensively', () => {
    expect(marksOf({ a: { liked: true, score: 4, at: 'x' }, b: { score: 99 }, c: 'junk', d: null, e: { liked: 'yes', score: '5' } })).toEqual({
      a: { liked: true, score: 4 }, b: { liked: false, score: 5 }, c: { liked: false, score: 0 }, d: { liked: false, score: 0 }, e: { liked: false, score: 0 } })
    expect([marksOf(undefined), marksOf([1]), marksOf('x')]).toEqual([{}, {}, {}])
  })

  it('reads the app flavor wheel for cup note colors', () => {
    expect(FLAVORS).toHaveLength(129)
    expect(flavorColor('블루베리')).toBe('#6569B0')
    expect(flavorName('Blueberry')).toBe('블루베리')       // 영문 별칭
    expect(flavorName('잘 익은 블루베리')).toBe('블루베리') // 포함
    expect(flavorColor('없는맛')).toBe('#8E8E93')
  })
})

describe('AI 맛 보정', () => {
  const imp = parseImport(example)
  const bean = { ...imp.bean, id: 'B', updatedAt: '2026-12-01T00:00:00.000Z', brews: imp.brews }
  const old = imp.brews[0]   // ICED V60 ★

  it('builds the request from the brewed recipe and feedback', () => {
    const t = calibrationText(bean, old, { picks: ['쓴맛이 난다', '떫다 / 입안이 마른다'], memo: ' 끝맛 텁텁 ', time: '2:50' })
    expect(t).toContain(`원두: ${bean.name}`)
    expect(t).toContain('피드백: 쓴맛이 난다, 떫다 / 입안이 마른다')
    expect(t).toContain('메모: 끝맛 텁텁')
    expect(t).toContain('실제 추출 시간: 2:50')
    expect(t).toContain(`쓸 그라인더: ${grindParts(old.grind).map((p) => p.replace(/\s+[\d.~–-]+\s*(클릭|step|단계)?\s*$/i, '')).join(', ')}`)
    const prev = JSON.parse(t.split('이전 레시피:\n')[1].split('\n')[0])
    expect(prev).toMatchObject({ method: old.method, iced: true, grind: old.grind, waterGrams: old.waterGrams })
    expect(prev.steps[0].at).toBe('0:00')
  })

  it('keeps the brewed star as a record and stars the new recipe in the same slot', () => {
    const ai = { ...old, uuid: 'NEW', method: 'v60', isIced: false, variant: '엉뚱', grind: '타임모어 C3S 15클릭', rating: 3 }
    const out = applyCalibration(bean, old, ai, 4)
    expect(out.brews).toHaveLength(bean.brews.length + 1)
    const was = out.brews.find((b) => b.uuid === old.uuid)!, now = out.brews.find((b) => b.uuid === 'NEW')!
    expect(was).toMatchObject({ isFavorite: false, rating: 4 })
    expect(was.updatedAt! > '2026-12-02').toBe(true)                  // 앱 동기화가 되돌리지 않게
    expect(now).toMatchObject({ method: old.method, isIced: true, variant: old.variant, isFavorite: true, rating: 0 })
    expect(out.name).toBe(bean.name)
    expect(JSON.stringify(out)).not.toContain('undefined')
    expect(Object.values(out).includes(undefined)).toBe(false)
  })

  it('keeps only the grinders the brewed recipe had', () => {
    const was = { ...old, grind: '타임모어 C3S 13클릭 · S5 PRO 6.1 · 코만단테 C40 23클릭 · 홀츠클로츠 E80 33 Step' }
    const ai = { ...old, grind: '타임모어 C3S 14클릭 · S5 PRO 6.5 · 코만단테 C40 24클릭 · 홀츠클로츠 E80 35 Step · 매버릭 90클릭' }
    expect(fitCalibration(was, ai).grind).toBe('타임모어 C3S 14클릭 · S5 PRO 6.5 · 코만단테 C40 24클릭 · 홀츠클로츠 E80 35 Step')
    expect(fitCalibration({ ...old, grind: '' }, ai).grind).toBe(ai.grind)   // 이전에 분쇄도가 없으면 그대로
    expect(fitCalibration({ ...old, grind: '코만단테 22클릭' }, ai).grind).toBe('코만단테 C40 24클릭')   // 짧게 적힌 옛 이름도 같은 그라인더
    expect(fitCalibration(old, { ...ai, isIced: false, iceGrams: null }).iceGrams).toBe(old.iceGrams)   // AI가 iced를 빠뜨려도 얼음 유지
  })

  it('lists only changed values and finds the calibration section', () => {
    const next = { ...old, waterTempC: (old.waterTempC ?? 0) - 1, grind: old.grind.replace(/14클릭/, '15클릭') }
    const rows = recipeChanges(old, next)
    expect(rows.map(([k]) => k)).toEqual(['온도', '분쇄'])
    expect(calibrationNote('**보정 2차**\n• 변경: 온도 94→93℃\n\n**준비**\n• 린싱')).toBe('**보정 2차**\n• 변경: 온도 94→93℃')
    expect(calibrationNote('**준비**\n• 린싱')).toBe('')
  })
})

describe('reading Firestore docs (2026-12-03 보안 점검)', () => {
  it('fixes types so one malformed doc cannot break viewers', () => {
    const b = beanOf('X', { name: 7, cupNotes: '꽃향', memo: 3, brews: [{ steps: 'x', rating: 'a' }, null, 'junk'], url: 5 })
    expect(b).toMatchObject({ id: 'X', name: '(이름 없음)', cupNotes: [], memo: '', url: '', isBlend: false })
    expect(b.brews).toHaveLength(1)
    expect(b.brews[0]).toMatchObject({ steps: [], rating: 0, doseGrams: null, isFavorite: false })
    expect(memoHtml(b.memo)).toBe('')
    expect(recipeCards(b, false)).toHaveLength(1)
    expect(beanOf('Y', null).brews).toEqual([])
  })
  it('keeps only Google profile photos', () => {
    expect(safePhoto('https://lh3.googleusercontent.com/a/abc')).toBe('https://lh3.googleusercontent.com/a/abc')
    expect(safePhoto('https://evil.example/pixel.gif')).toBe('')
    expect(safePhoto(42)).toBe('')
  })
})

describe('팀원 원두 가져오기', () => {
  const imp = parseImport(example)
  const T = '2026-12-01T00:00:00.000Z'
  const theirs = { ...imp.bean, id: 'THEIRS', memo: '팀원 메모', updatedAt: T, createdAt: T,
    brews: [...imp.brews.map((b) => ({ ...b, rating: 5, date: T })), { ...imp.brews[0], uuid: 'HIST', isFavorite: false, rating: 2, date: T }] }
  const stars = (b: { brews: { isFavorite: boolean; isIced: boolean; method: string; variant: string }[] }) =>
    b.brews.filter((r) => r.isFavorite).map((r) => `${r.isIced}|${r.method}|${r.variant}`)
  const oneStarPerSlot = (b: Parameters<typeof stars>[0]) => expect(new Set(stars(b)).size).toBe(stars(b).length)

  it('copies the shown recipes as a new bean with fresh ids, without their history or ratings', () => {
    const out = copyBean([], theirs, sharedRecipes(theirs))
    expect(out.id).not.toBe('THEIRS')
    expect(out).toMatchObject({ name: theirs.name, memo: '팀원 메모' })
    expect(out.brews).toHaveLength(imp.brews.filter((b) => b.isFavorite).length)
    expect(out.brews.some((b) => imp.brews.some((o) => o.uuid === b.uuid) || b.uuid === 'HIST')).toBe(false)
    expect(out.brews.every((b) => b.rating === 0 && b.updatedAt! > T && b.date > T)).toBe(true)
    expect(out.createdAt! > T).toBe(true)
    oneStarPerSlot(out)
  })

  it('adds to my same-named bean: keeps my info and my recipes as records', () => {
    const mineStar = { ...imp.brews[0], uuid: 'MINE', rating: 0, date: T, updatedAt: T }
    const mine = { ...imp.bean, name: ` ${theirs.name.toUpperCase()} `, id: 'MY', memo: '내 메모', updatedAt: T, brews: [mineStar] }
    const out = copyBean([mine], theirs, sharedRecipes(theirs))
    expect(out).toMatchObject({ id: 'MY', memo: '내 메모' })
    expect(out.brews.find((b) => b.uuid === 'MINE')).toMatchObject({ isFavorite: false })   // 지우지 않고 ★만 뗌
    expect(out.brews.find((b) => b.uuid === 'MINE')!.updatedAt! > T).toBe(true)
    oneStarPerSlot(out)
  })

  it('calibrating their recipe lands in my bean the same way as my own calibration', () => {
    const old = imp.brews[0]
    const ai = { ...old, uuid: 'AI', waterTempC: 90, grind: '타임모어 C3S 15클릭' }
    const fresh = copyCalibrated([], theirs, old, ai, 3)
    expect(fresh.id).not.toBe('THEIRS')
    expect(fresh.brews).toHaveLength(imp.brews.filter((b) => b.isFavorite).length + 1)
    const now = fresh.brews.find((b) => b.uuid === 'AI')!
    expect(now).toMatchObject({ isFavorite: true, waterTempC: 90, rating: 0, method: old.method, isIced: old.isIced })
    expect(fresh.brews.filter((b) => !b.isFavorite)).toMatchObject([{ method: old.method, rating: 3 }])   // 팀원 레시피는 이번 평점으로 기록
    oneStarPerSlot(fresh)

    const mineStar = { ...old, uuid: 'MINE', rating: 4, date: T, updatedAt: T }
    const mine = { ...imp.bean, id: 'MY', memo: '내 메모', updatedAt: T, brews: [mineStar] }
    const merged = copyCalibrated([mine], theirs, old, ai, null)
    expect(merged).toMatchObject({ id: 'MY', memo: '내 메모' })
    expect(merged.brews).toHaveLength(3)                                         // 내 ★(기록) + 팀원 레시피(기록) + 보정 ★
    expect(merged.brews.find((b) => b.uuid === 'MINE')).toMatchObject({ isFavorite: false, rating: 4 })
    expect(stars(merged)).toEqual([`${old.isIced}|${old.method}|${old.variant}`])

    // 팀원의 '최근 기록' 카드(★ 아님)를 보정해 같은 자리에 ★가 있는 내 원두로 — 내 ★도 떼야 자리마다 ★ 하나
    const recent = { ...old, uuid: 'RECENT', isFavorite: false }
    const theirsRecent = { ...theirs, brews: [recent] }
    const merged2 = copyCalibrated([mine], theirsRecent, recent, ai, null)
    oneStarPerSlot(merged2)
    expect(merged2.brews.find((b) => b.uuid === 'MINE')).toMatchObject({ isFavorite: false })
    expect(merged2.brews.find((b) => b.uuid === 'AI')).toMatchObject({ isFavorite: true })
  })
})

describe('보정 기록·되돌리기', () => {
  const imp = parseImport(example)
  const T = '2026-12-01T00:00:00.000Z'
  const old = { ...imp.brews[0], date: T, updatedAt: T, notes: '**준비**\n• 린싱' }   // 보정 전 ★
  const bean: Bean = { ...imp.bean, id: 'B', updatedAt: T, brews: [old, ...imp.brews.slice(1)] }
  const ai = (notes: string) => ({ ...old, uuid: crypto.randomUUID(), notes })
  const slot = (b: Bean) => slotHistory(b, old)
  const starred = (b: Bean) => slot(b).filter((r) => r.isFavorite)

  it('numbers calibrations by the slot, not by the AI, and keeps every version', () => {
    const b1 = applyCalibration(bean, old, ai('**보정 1차**\n• 변경: 온도'), null)
    const b2 = applyCalibration(b1, starred(b1)[0], ai('**보정 2차**\n• 변경: 분쇄'), 4)
    expect(slot(b2).map(historyLabel)).toEqual(['보정 전', '1차 보정', '2차 보정'])   // 같은 밀리초에 저장돼도 차수 순
    // 1차로 되돌린 뒤 다시 보정 — AI는 1차 다음이라 2차라 적지만 그 자리엔 2차가 있으니 3차
    const back = restoreBrew(b2, slot(b2)[1])
    expect(starred(back).map(historyLabel)).toEqual(['1차 보정'])
    const b3 = applyCalibration(back, slot(back)[1], ai('**보정 2차**\n• 변경: 온도'), null)
    expect(slot(b3).map(historyLabel)).toEqual(['보정 전', '1차 보정', '2차 보정', '3차 보정'])
    expect(calibrationNote(starred(b3)[0].notes)).toBe('**보정 3차**\n• 변경: 온도')   // 카드 설명과 목록 이름이 같게
    expect(historyLabel(starred(applyCalibration(b3, starred(b3)[0], ai('**준비**'), null))[0])).toBe('4차 보정')   // AI가 제목을 빠뜨려도
  })

  it('going back stars the old version without deleting the newer one', () => {
    const b1 = applyCalibration(bean, old, ai('**보정 1차**'), null)
    const back = restoreBrew(b1, slot(b1)[0])
    expect(back.brews).toHaveLength(b1.brews.length)
    expect(starred(back).map((r) => r.uuid)).toEqual([old.uuid])
    expect(slot(back).every((r) => r.updatedAt! > T)).toBe(true)                     // 앱 동기화가 되돌리지 않게
    expect(back.brews.filter((r) => r.isFavorite)).toHaveLength(b1.brews.filter((r) => r.isFavorite).length)   // 다른 자리는 그대로
  })

  it('calibrating a past version (not starred) still leaves one star in the slot', () => {
    const b1 = applyCalibration(bean, old, ai('**보정 1차**'), null)
    const out = applyCalibration(b1, slot(b1)[0], ai('**보정 1차**'), 3)
    expect(starred(out).map(historyLabel)).toEqual(['2차 보정'])
    expect(slot(out).map((r) => r.rating)).toEqual([3, 0, 0])                        // 이번 평점은 보정한 옛 버전에만
  })

  it('calls later records without a calibration title just records', () => {
    const b1 = applyCalibration(bean, old, ai('**보정 1차**'), null)
    const log = { ...starred(b1)[0], uuid: 'LOG', isFavorite: false, notes: '', date: '2099-01-01T00:00:00.000Z' }   // 앱 '추출 끝'(notes 복사 안 함)
    expect(slot({ ...b1, brews: [...b1.brews, log] }).map(historyLabel)).toEqual(['보정 전', '1차 보정', '기록'])
  })
})

describe('내 그라인더 값 먼저(splitGrind)', () => {
  const grind = '타임모어 C3S 13클릭 · S5 PRO 6.1 · 코만단테 C40 23클릭 · 홀츠클로츠 E80 33 Step · 매버릭 85클릭'
  it('picks my grinders across spellings and keeps the rest in order', () => {
    expect(splitGrind(grind, ['타임모어 S5 PRO', '홀츠클로츠 매버릭 1.0'])).toEqual({
      mine: ['S5 PRO 6.1', '매버릭 85클릭'], others: ['타임모어 C3S 13클릭', '코만단테 C40 23클릭', '홀츠클로츠 E80 33 Step'] })
    expect(splitGrind(grind, ['타임모어 C3S']).mine).toEqual(['타임모어 C3S 13클릭'])
  })
  it('shows everything when equipment is the default (all grinders) or nothing matches', () => {
    expect(splitGrind(grind, GRINDERS)).toEqual({ mine: grindParts(grind), others: [] })
    expect(splitGrind('코만단테 C40 23클릭', ['타임모어 C3S'])).toEqual({ mine: ['코만단테 C40 23클릭'], others: [] })
  })
})

describe('업데이트 공지(noticesToShow)', () => {
  const n = (id: string): Notice => ({ id, date: '2026-12-10', title: id, body: '' })
  const all = [n('c'), n('b'), n('a')]   // 최신이 앞
  it('shows only the newest on a first visit, then only unseen ones (max 3)', () => {
    expect(noticesToShow(all, null).map((x) => x.id)).toEqual(['c'])
    expect(noticesToShow(all, ['a', 'b', 'c'])).toEqual([])
    expect(noticesToShow([n('d'), ...all], ['a', 'b', 'c']).map((x) => x.id)).toEqual(['d'])
    expect(noticesToShow([n('g'), n('f'), n('e'), n('d')], []).map((x) => x.id)).toEqual(['g', 'f', 'e'])
  })
})

describe('blockedShop', () => {
  it('봇을 막는 쇼핑몰만 골라냄', () => {
    expect(blockedShop('https://smartstore.naver.com/jeunggaro/products/13789118019?NaPm=ct%3D1')).toBe('네이버 스마트스토어')
    expect(blockedShop(' https://m.smartstore.naver.com/a/products/1 ')).toBe('네이버 스마트스토어')
    expect(blockedShop('https://brand.naver.com/x/products/1')).toBe('네이버 스마트스토어')
    expect(blockedShop('https://www.coupang.com/vp/products/1')).toBe('쿠팡')
    expect(blockedShop('https://momos.co.kr/product/1')).toBeNull()
    expect(blockedShop('https://notsmartstore.naver.com.evil.com/')).toBeNull()
    expect(blockedShop('스마트스토어')).toBeNull()
  })
})

describe('applyPortion', () => {   // 앱 ModelTests portionAppliesTypedAmounts와 같은 값 — 한쪽만 고치면 앱과 웹이 다른 양을 보여 준다
  const step = (atSeconds: number, grams: number, note = '') => ({ atSeconds, grams, note })
  const base = { uuid: 'u', date: '', method: 'V60', isIced: true, doseGrams: 20, waterGrams: 180, iceGrams: 120, waterTempC: 94, grind: '', time: '2:25', notes: '', variant: '', isFavorite: true, rating: 0 }
  const brew: Brew = { ...base, steps: [step(0, 50, '3~4 g/s · 블룸'), step(40, 115), step(80, 180, '서버 얼음 120g 위에')] }
  const at = (p: Partial<Portion>, b = brew) => applyPortion(b, { ...ORIGINAL, ...p })
  const nums = (p: Partial<Portion>) => { const b = at(p); return [b.doseGrams, b.waterGrams, b.iceGrams, ...b.steps.map((s) => s.grams)] }

  it('빈칸·0·음수·터무니없는 값은 레시피 그대로', () => {
    for (const p of [{}, { ml: '0', dose: '-3' }, { ml: 'abc' }, { ml: '99999999999999999999' }]) expect(at(p)).toBe(brew)
  })
  it('용량만·원두만·둘 다·농도', () => {
    expect(nums({ ml: '450' })).toEqual([30, 270, 180, 75, 173, 270])
    expect(nums({ dose: '15' })).toEqual([15, 135, 90, 38, 86, 135])
    expect(nums({ dose: '17,3' })).toEqual([17.3, 156, 104, 43, 99, 156])
    expect(nums({ ml: '300', dose: '15' })).toEqual([15, 180, 120, 38, 109, 180])
    expect(nums({ ml: '300', dose: '15', strength: 'strong' })).toEqual([15, 180, 120, 38, 109, 180])
    expect(nums({ dose: '15', strength: 'light' })).toEqual([15, 180, 120, 38, 109, 180])
    expect(nums({ strength: 'light' })).toEqual([15, 180, 120, 38, 109, 180])
    expect(nums({ strength: 'strong' })).toEqual([24, 180, 120, 60, 120, 180])
    expect(nums({ ml: String(591 * 0.6) })).toEqual([23.5, 213, 142, 59, 136, 213])
    expect(at({ ml: '450' }).steps.map((s) => s.note)).toEqual(['3~4 g/s · 블룸', '', '서버 얼음 180g 위에'])
    expect([at({ ml: '450' }).variant, at({ strength: 'light' }).variant]).toEqual(['', '연하게'])
    expect(brew.steps[0].grams).toBe(50)
  })
  it('비율이 달라지면 알려 줌', () => {
    expect(ratioNote(brew, at({ ml: '450' }))).toBeNull()
    expect(ratioNote(brew, at({ ml: '300', dose: '12' }))).toContain('1:25 — 레시피(1:15)보다 연해요. 차이가 커서')
  })
  it('HOT 바이패스 온수는 완성 양에 넣고 설명의 g도 늘림, 얼음 g를 모르는 ICED는 원두만', () => {
    const hot: Brew = { ...base, isIced: false, doseGrams: 15, iceGrams: null, steps: [step(0, 40), step(100, 180), step(155, 180, '드리퍼 제거 후 온수 45g 바이패스, 스월링')] }
    expect(totalGrams(hot)).toBe(225)
    const big = at({ ml: '300' }, hot)
    expect([big.waterGrams, big.doseGrams, totalGrams(big), big.steps[2].note]).toEqual([240, 20, 300, '드리퍼 제거 후 온수 60g 바이패스, 스월링'])
    const noIce: Brew = { ...base, waterGrams: 190, iceGrams: null, steps: [] }
    expect(at({ ml: '355' }, noIce)).toBe(noIce)
    expect(at({ dose: '10' }, noIce).waterGrams).toBe(95)
  })
})

describe('추출 기록 남기기·편집 (2026-12-24 팀원 피드백)', () => {
  const imp = parseImport(example)
  const T = '2026-12-01T00:00:00.000Z'
  const star = { ...imp.brews[0], date: T, updatedAt: T, notes: '**보정 1차**\n• 변경: 온도', rating: 4 }
  const bean: Bean = { ...imp.bean, id: 'B', updatedAt: T, brews: [star, ...imp.brews.slice(1)] }

  it('a new log copies only the recipe, never the calibration title, rating or star', () => {
    const log = newBrew(star)
    expect([log.notes, log.rating, log.isFavorite, log.uuid === star.uuid]).toEqual(['', 0, false, false])
    expect(log.steps).toEqual(star.steps)
    expect(log.steps).not.toBe(star.steps)
    expect(newBrew().isFavorite).toBe(false)   // 원두의 첫 기록도 ★가 아니다 — ★는 '★ 기준 레시피로'로만(2026-12-24, 앱과 같음)
  })

  it('reads the form into the types the app decodes (numbers, integer seconds and temperature)', () => {
    const f = { ...formOf(star), dose: '15,5', temp: '92.6', water: '', ice: '', isIced: true,
      steps: [{ at: '0:00', grams: '45', note: '블룸' }, { at: '', grams: '', note: '' }, { at: '1:05', grams: '250.5', note: ' 나선 ' }] }
    const b = brewFromForm(star, f) as Brew
    expect(b.doseGrams).toBe(15.5)
    expect(b.waterTempC).toBe(93)
    expect(b.steps).toEqual([{ atSeconds: 0, grams: 45, note: '블룸' }, { atSeconds: 65, grams: 250.5, note: '나선' }])
    expect(b.waterGrams).toBe(250.5)                         // 물을 비우면 마지막 단계
    expect(b.iceGrams).toBeNull()
    expect(b.date).toBe(T)                                   // 날짜를 안 건드리면 원래 값 그대로
    expect(Number.isInteger(b.waterTempC) && b.steps.every((s) => Number.isInteger(s.atSeconds))).toBe(true)
    expect(brewFromForm(star, { ...f, steps: [{ at: '1분', grams: '40', note: '' }] })).toBe('1단계 시각을 0:30처럼 적어 주세요')
    expect(brewFromForm(star, { ...f, dose: '열다섯' })).toBe('원두을(를) 숫자로 적어 주세요')
    expect(typeof brewFromForm(star, formOf(star))).toBe('object')   // 그대로 저장하면 통과
  })

  it('saving replaces by uuid, keeps one star per slot, and bumps updatedAt for the app', () => {
    const edited = upsertBrew(bean, { ...star, time: '3:10' })
    expect(edited.brews).toHaveLength(bean.brews.length)
    expect(edited.brews[0].time).toBe('3:10')
    expect(edited.brews[0].updatedAt! > T && edited.updatedAt > T).toBe(true)

    const log = newBrew(star)
    const logged = upsertBrew(bean, log)
    expect(logged.brews).toHaveLength(bean.brews.length + 1)
    expect(logged.brews.filter((b) => b.isFavorite)).toHaveLength(bean.brews.filter((b) => b.isFavorite).length)   // 기록은 ★를 건드리지 않음

    const promoted = upsertBrew(bean, { ...log, isFavorite: true })
    expect(promoted.brews.find((b) => b.uuid === star.uuid)!.isFavorite).toBe(false)   // 같은 자리 ★는 기록으로
    expect(promoted.brews.find((b) => b.uuid === star.uuid)!.updatedAt! > T).toBe(true)
    expect(upsertBrew(bean, { ...star, isIced: false, iceGrams: 100 }).brews[0].iceGrams).toBeNull()   // 얼음은 ICED만

    const gone = removeBrew(logged, log.uuid)
    expect(gone.brews.map((b) => b.uuid)).toEqual(bean.brews.map((b) => b.uuid))
    expect(brewLog(logged)[0].uuid).toBe(log.uuid)                    // 최근 것 먼저
  })
})
