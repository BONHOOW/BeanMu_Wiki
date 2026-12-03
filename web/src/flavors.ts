// 컵노트 색 — 앱 FlavorWheel.swift(SCA 플레이버 휠 129개 + 한국 로스터리 표기)를 그대로 읽어 쓴다. 표는 앱 파일 하나만 고치면 됨
import wheel from '../../BeanMuWiki/FlavorWheel.swift?raw'

interface Flavor { name: string; aliases: string[]; hex: string }

export const FLAVORS: Flavor[] = [...wheel.matchAll(/Flavor\(name: "([^"]+)", english: "([^"]*)", hex: "(#[0-9A-Fa-f]{6})"\)/g)]
  .map(([, name, english, hex]) => ({ name, aliases: english.split(' · '), hex }))

/** 대소문자·공백·하이픈 무시 (Swift matchKey) */
const key = (s: string) => s.toLowerCase().replace(/[\s\-–]/g, '')

/** 원문 → 휠 이름 (Swift FlavorWheel.canonicalName): 이름 일치 → 이름·별칭 느슨한 일치 → 원문에 든 가장 긴 이름(2자 이상) */
export function flavorName(raw: string): string | undefined {
  if (FLAVORS.some((f) => f.name === raw)) return raw
  const k = key(raw)
  if (!k) return undefined
  const hit = FLAVORS.find((f) => key(f.name) === k || f.aliases.some((a) => key(a) === k))
  if (hit) return hit.name
  return FLAVORS.map((f) => f.name).filter((n) => n.length >= 2 && raw.includes(n)).sort((a, b) => b.length - a.length)[0]
}

/** 컵노트 색 점. 휠에 없는 말은 회색 */
export const flavorColor = (raw: string) => FLAVORS.find((f) => f.name === flavorName(raw))?.hex ?? '#8E8E93'
