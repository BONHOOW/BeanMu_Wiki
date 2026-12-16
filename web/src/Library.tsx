// 원두 라이브러리 — 앱 MacRootView 사이드바(라이브러리 · 원두 색인)와 같은 분류. 내 원두(홈)와 팀원 원두가 같은 화면을 쓴다.
import type { User } from 'firebase/auth'
import { useMemo, useState } from 'react'
import { BackLink, useLive, useLoad, useTitle } from './App'
import { Sheet } from './BeanDialogs'
import { ImportDialog, type ImportResult, openImport, useAi } from './ImportPage'
import { FlavorDots, MarkBadge, RoastBar } from './BeanViews'
import { auth, getMember, watchBeans, watchEquipment, watchMarks } from './firebase'
import {
  BEAN_SORTS, type Bean, type BeanSort, type Brew, type Equipment, GRINDERS, type Marks, NO_MARKS, ROAST_LEVELS, countryParts, countryText, finalRatioText, flagged, gramsText,
  ratioText, recipeCards, dripperSiblings, sortBeans, splitGrind,
} from './model'

/** 필터 키: all | liked | hot | iced | recipes | single | blend | r:<로스터리> | c:<국가> | l:<배전도> */
type Facet = string
interface FacetItem { key: Facet; label: string; count: number; indent?: boolean }

const tally = (names: string[]) => {
  const m = new Map<string, number>()
  names.filter(Boolean).forEach((n) => m.set(n, (m.get(n) ?? 0) + 1))
  return [...m].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], 'ko'))
}

function facetGroups(beans: Bean[], marks: Marks): [string, FacetItem[]][] {
  const rc = (iced: boolean) => beans.reduce((n, b) => n + recipeCards(b, iced).length, 0)
  const levels = ROAST_LEVELS.map(([n]) => [n, beans.filter((b) => b.roastLevel === n).length] as const).filter(([, c]) => c)
  return [
    ['라이브러리', [
      { key: 'all', label: '전체 원두', count: beans.length },
      { key: 'liked', label: '즐겨찾기', count: beans.filter((b) => marks[b.id]?.liked).length },
      { key: 'recipes', label: '레시피', count: rc(true) + rc(false) },
      { key: 'iced', label: 'ICED', count: rc(true), indent: true },
      { key: 'hot', label: 'HOT', count: rc(false), indent: true },
    ]],
    ['유형', [
      { key: 'single', label: '싱글 오리진', count: beans.filter((b) => !b.isBlend).length },
      { key: 'blend', label: '블렌드', count: beans.filter((b) => b.isBlend).length },
    ]],
    ['로스터리', tally(beans.map((b) => b.roaster)).map(([n, c]) => ({ key: `r:${n}`, label: n, count: c }))],
    ['원산지', tally(beans.flatMap((b) => countryParts(b.country))).map(([n, c]) => ({ key: `c:${n}`, label: flagged(n), count: c }))],
    ['배전도', levels.map(([n, c]) => ({ key: `l:${n}`, label: n, count: c }))],
  ].filter(([, items]) => (items as FacetItem[]).length) as [string, FacetItem[]][]
}

function applyFacet(beans: Bean[], f: Facet, marks: Marks): Bean[] {
  if (f === 'liked') return beans.filter((b) => marks[b.id]?.liked)
  if (f === 'single') return beans.filter((b) => !b.isBlend)
  if (f === 'blend') return beans.filter((b) => b.isBlend)
  if (f.startsWith('r:')) return beans.filter((b) => b.roaster === f.slice(2))
  if (f.startsWith('c:')) return beans.filter((b) => countryParts(b.country).includes(f.slice(2)))
  if (f.startsWith('l:')) return beans.filter((b) => b.roastLevel === f.slice(2))
  return beans
}

const setFacet = (base: string, f: Facet) => { location.hash = f === 'all' ? base : `${base}?f=${encodeURIComponent(f)}` }

/** 분류 목록 — 넓은 화면은 왼쪽 사이드바, 좁은 화면은 '분류' 버튼으로 여는 시트(기본 드롭다운 대신) */
function FacetList({ groups, current, onPick }: { groups: [string, FacetItem[]][]; current: Facet; onPick: (f: Facet) => void }) {
  return (
    <>
      {groups.map(([group, items]) => (
        <div key={group} className="facet-group">
          <h4>{group}</h4>
          {items.map((i) => (
            <button key={i.key} className={`facet ${i.indent ? 'indent' : ''} ${i.key === current ? 'on' : ''}`} aria-pressed={i.key === current} onClick={() => onPick(i.key)}>
              <span>{i.label}</span><span className="count">{i.count}</span>
            </button>
          ))}
        </div>
      ))}
    </>
  )
}

/** 정렬은 이 브라우저에 기억(앱은 기기마다 @AppStorage). 기본 최신순 */
function useSort(): [BeanSort, (s: BeanSort) => void] {
  const [sort, set] = useState<BeanSort>(() => { try { return BEAN_SORTS.find(([k]) => k === localStorage.getItem('beanSort'))?.[0] ?? 'recent' } catch { return 'recent' } })
  return [sort, (s) => { set(s); try { localStorage.setItem('beanSort', s) } catch { /* 저장 못 하면 이번만 */ } }]
}

/** user가 있으면 내 원두(홈, 가져오기 가능), 없으면 팀원 원두(읽기 전용) */
export function Library({ uid, user, facet }: { uid: string; user?: User; facet: Facet }) {
  const own = !!user
  const [member] = useLoad(() => (own ? Promise.resolve(null) : getMember(uid)), [uid])
  const [list, err] = useLive<Bean[]>((next, fail) => watchBeans(uid, next, fail), [uid])
  const [marks = NO_MARKS] = useLive<Marks>(watchMarks(uid), [uid])   // 팀원 원두는 그 팀원이 남긴 ♥·별점
  const data = list && ([member ?? null, list] as const)
  const [q, setQ] = useState('')
  const [sort, setSort] = useSort()
  const [picking, setPicking] = useState(false)
  const importing = useAi((s) => s.open)
  useTitle(own ? undefined : data?.[0]?.name)
  const [done, setDone] = useState<ImportResult | null>(null)
  const base = own ? '#/' : `#/m/${uid}`
  const beans = data?.[1] ?? []
  const groups = useMemo(() => facetGroups(beans, marks), [beans, marks])
  const shown = useMemo(() => {
    const key = q.trim().toLowerCase()
    return sortBeans(applyFacet(beans, facet, marks)
      .filter((b) => !key || [b.name, b.roaster, b.country, b.region, b.process, ...b.cupNotes].join(' ').toLowerCase().includes(key)), sort, marks)
  }, [beans, facet, q, sort, marks])

  if (err) return <p className="error">{err}</p>
  if (!data) return <p className="muted">불러오는 중…</p>
  const current = groups.flatMap(([, items]) => items).find((i) => i.key === facet) ?? groups[0][1][0]
  const title = own ? '내 원두' : `${data[0]?.name ?? '팀원'}의 원두`
  const recipeMode = facet === 'recipes' || facet === 'hot' || facet === 'iced'

  const dialog = importing && user && (
    <ImportDialog sheet={importing} user={user} beans={beans} onClose={() => openImport(false)}
      onDone={(r) => { openImport(false); setDone(r) }} />
  )
  if (own && beans.length === 0) return <>{dialog}<Welcome /></>
  // 원두 0개인 팀원: 검색·정렬·0으로 찬 분류를 보여 준 뒤 '조건에 맞는 원두가 없습니다'라고 내 잘못처럼 말하던 것
  if (!own && beans.length === 0) return (
    <section className="narrow">
      <BackLink href="#/team">팀원</BackLink>
      <h2>{title}</h2>
      <div className="card empty">{data[0]?.name ?? '이 팀원'} 님은 아직 원두를 올리지 않았어요.</div>
    </section>
  )

  return (
    <div className="library">
      {dialog}
      <aside className="facets"><FacetList groups={groups} current={current.key} onPick={(k) => setFacet(base, k)} /></aside>
      {picking && (
        <Sheet title="분류" onClose={() => setPicking(false)}>
          <div className="facet-sheet"><FacetList groups={groups} current={current.key} onPick={(k) => { setPicking(false); setFacet(base, k) }} /></div>
        </Sheet>
      )}

      <section className="grow">
        {!own && <BackLink href="#/team">팀원</BackLink>}
        <div className="titlebar">
          <h2>{title} <span className="muted">{beans.length}</span></h2>
          {own && (
            <div className="inline">
              <button onClick={() => { setDone(null); openImport('import') }}>+ 가져오기</button>
              <button className="primary" onClick={() => { setDone(null); openImport('ai') }}>AI로 만들기</button>
            </div>
          )}
        </div>
        {done && (
          <p className="banner ok">{done.text} {done.href && <a href={done.href}>보기 ›</a>}
            <button className="link" onClick={() => setDone(null)} aria-label="닫기">✕</button></p>
        )}
        <button className="facet-pick" onClick={() => setPicking(true)} aria-haspopup="dialog">
          <span className="muted">분류</span><b>{current.label}</b><span className="count">{current.count}</span><span className="chev" aria-hidden>▾</span>
        </button>
        <div className="searchbar">
          <input type="search" placeholder="원두, 로스터리, 원산지, 가공, 컵노트" value={q} onChange={(e) => setQ(e.target.value)} aria-label="검색" />
          <div className="seg sort" role="group" aria-label="정렬">
            {BEAN_SORTS.map(([k, label]) => (
              <button key={k} className={sort === k ? 'on' : ''} aria-pressed={sort === k} onClick={() => setSort(k)}>{label}</button>
            ))}
          </div>
        </div>
        {(current.key !== 'all' || q) && <h3 className="section">{current.label}{q && ` · "${q}"`} <span className="muted">{recipeMode ? '' : `${shown.length}개`}</span></h3>}

        {recipeMode
          ? <RecipeList uid={uid} beans={shown} servings={facet === 'hot' ? [false] : facet === 'iced' ? [true] : [true, false]} />
          : <BeanRows uid={uid} beans={shown} marks={marks} />}
        {shown.length === 0 && <p className="muted">{facet === 'liked' && !q ? (own ? '아직 즐겨찾기한 원두가 없어요. 원두를 열고 ♡ 즐겨찾기를 누르면 여기에 모입니다.' : '즐겨찾기한 원두가 없어요.') : '조건에 맞는 원두가 없습니다.'}</p>}
      </section>
    </div>
  )
}

function BeanRows({ uid, beans, marks }: { uid: string; beans: Bean[]; marks: Marks }) {
  if (!beans.length) return null
  return (
    <div className="list">
      {beans.map((b) => {
        return (
          <a key={b.id} className="row bean" href={`#/m/${uid}/b/${b.id}`}>
            <span className="grow">
              <b>{b.name}</b>{b.isBlend && <span className="pill">블렌드</span>} <MarkBadge mark={marks[b.id]} />
              <span className="muted small block">{[b.roaster, countryText(b), b.process].filter(Boolean).join(' · ')}</span>
              <FlavorDots notes={b.cupNotes} />
            </span>
            <RoastBar level={b.roastLevel} />
          </a>
        )
      })}
    </div>
  )
}

function RecipeList({ uid, beans, servings }: { uid: string; beans: Bean[]; servings: boolean[] }) {
  const [equipment] = useLive<Equipment>(watchEquipment(auth.currentUser?.uid ?? uid), [])
  const items: [Bean, Brew][] = beans.flatMap((b) => servings.flatMap((iced) => recipeCards(b, iced).map((r) => [b, r] as [Bean, Brew])))
  if (!items.length) return null
  return (
    <div className="list">
      {items.map(([b, r]) => {
        const others = dripperSiblings(b, r).length - 1
        const cond = [
          r.doseGrams !== null && gramsText(r.doseGrams), r.waterGrams !== null && gramsText(r.waterGrams),
          r.isIced && r.iceGrams !== null && `얼음 ${gramsText(r.iceGrams)}`, r.waterTempC !== null && `${r.waterTempC}℃`,
          r.isIced ? finalRatioText(r) && `최종 ${finalRatioText(r)}` : ratioText(r.doseGrams, r.waterGrams), r.time,
        ].filter(Boolean).join(' · ')
        return (
          <a key={r.uuid} className="row bean" href={`#/m/${uid}/b/${b.id}?s=${r.isIced ? 'iced' : 'hot'}`}>
            <span className="grow">
              <span className={`badge ${r.isIced ? 'iced' : 'hot'}`}>{r.isIced ? 'ICED' : 'HOT'}</span> <b>{b.name}</b>
              <span className="muted small block">{r.method}{r.variant && ` · ${r.variant}`}{others > 0 && ` 외 ${others}`} · {cond}</span>
              {r.grind && <span className="small block notes">{splitGrind(r.grind, equipment?.grinders ?? GRINDERS).mine.join(' · ')}</span>}
            </span>
            <span className="chev">›</span>
          </a>
        )
      })}
    </div>
  )
}

function Welcome() {
  return (
    <section className="welcome">
      <h2>내 원두</h2>
      <div className="card">
        <h3>아직 원두가 없어요</h3>
        <p className="muted">레시피를 올리면 여기서 로스터리·원산지·배전도별로 모아 볼 수 있고, 팀원들도 볼 수 있습니다.</p>
        <ol className="steps-guide">
          <li><b>AI로 만들기</b>에 판매 페이지 링크나 봉투 사진을 넣으면 AI가 조사해 레시피를 만들어 줍니다</li>
          <li><b>가져오기</b>로 ChatGPT에서 받은 📦 JSON 붙여넣기, 빈위키 앱 백업 파일(.json) 올리기도 됩니다</li>
        </ol>
        <div className="inline">
          <button className="primary" onClick={() => openImport('ai')}>AI로 만들기</button>
          <button onClick={() => openImport('import')}>가져오기</button>
          <a className="button" href="#/guide">사용 가이드</a>
        </div>
      </div>
      <p className="muted small">팀원 레시피는 위쪽 <a href="#/team">팀원</a>에서 볼 수 있습니다.</p>
    </section>
  )
}
