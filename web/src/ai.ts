// AI로 레시피 만들기 — Firebase AI Logic + Gemini 무료 등급(카드 없음, Spark 그대로).
// 무료 등급엔 구글 검색이 없어서 조사는 판매 페이지 링크(URL context)와 사진만으로 한다.
// 이 파일은 AI로 만들기 창에서 필요할 때만 불러온다(번들 분리).
import { AIError, GoogleAIBackend, getAI, getGenerativeModel, type Part } from 'firebase/ai'
import promptUrl from '../../ChatGPT_Prompt.md?url'
import calibrate from './ai-calibrate.md?raw'
import rules from './ai-rules.md?raw'
import { aiResetText, app } from './firebase'
import type { Equipment } from './model'

// 무료 한도는 모델마다 따로라, 앞 모델이 한도(429)·혼잡(5xx)이면 다음 모델로.
// 하루 한도(팀 공용, 미국 서부 자정 초기화, 2026-11-27 Service Usage API 확인): 3.8 Flash 20 · 3.6 Flash 20 · 3.5 Flash-Lite 500
// 분당: Flash 5 · Flash-Lite 15 → ImportPage AI_DAILY
// Flash-Lite 먼저(2026-11-27 평가): 점검표를 숫자로 고친 뒤 3.6 Flash와 결과 차이는 작고(미디엄 라이트 온도 +2°C, 미디엄 블렌드 P1 정도)
// Flash-Lite는 15초 안팎, Flash는 1~4분에 혼잡 실패·하루 20회 소진이 잦음. Flash는 Flash-Lite가 붐빌 때 대신
const MODELS = ['gemini-3.5-flash-lite', 'gemini-3.8-flash', 'gemini-3.6-flash']

export interface Generated { text: string; model: string; pageRead: boolean | null }

// 한 번에 6개(ICED·HOT × 드리퍼 3). ICED·HOT을 두 요청으로 나누는 것도 실측했지만(2026-11-26, Flash-Lite)
// 규칙 위반 수·분량이 같았고, 둘째 요청이 앞 레시피를 다시 넣어 중복되는 문제가 생겨 한 번으로 둠.
export async function generateRecipe(input: { url: string; note: string; photos: File[]; equipment: Equipment }, onChars?: (n: number) => void): Promise<Generated> {
  // 지침 = 프롬프트 + ai-rules.md. 앱은 같은 글을 배포된 /ai/prompt.md로 받음(vite.config.ts — 이어 붙이는 방식을 같게)
  const system = (await (await fetch(promptUrl)).text()) + '\n\n' + rules
  const url = input.url.trim()
  const note = input.note.trim()
  const photos = await Promise.all(input.photos.map(toJpegPart))
  const g = await ask(system, [
    // 장비 줄은 ai-rules.md '장비' 절이 읽음(없으면 프롬프트의 고정 장비). 앱 AIRecipe.generate도 같은 줄을 보냄(2026-12-03)
    { text: [url && `판매 페이지: ${url}`, note && `요청·메모: ${note}`, photos.length && `사진 ${photos.length}장 첨부`,
      `장비: 드리퍼 ${input.equipment.drippers.join(', ')} / 그라인더 ${input.equipment.grinders.join(', ')}`].filter(Boolean).join('\n') },
    ...photos,
  ], !!url, onChars)
  // 근거 없이 지어낸 결과는 보여 주지 않음(실측: 페이지를 못 읽으면 프롬프트 예시 원두를 베껴 냄)
  if (g.pageRead === false && !photos.length) throw new Error('판매 페이지를 읽지 못했습니다. 봉투나 상세페이지 사진을 함께 올려 주세요.')
  if (!g.text.includes('{')) throw new Error('링크·사진에서 원두를 확인하지 못했습니다. 상세페이지 캡처나 봉투 사진을 올려 주세요.')
  return g
}

/** AI 맛 보정(모드 B) — 지침 = 프롬프트 + ai-calibrate.md(앱은 배포된 /ai/calibrate.md). 요청문은 model.ts calibrationText */
export async function calibrateRecipe(text: string, onChars?: (n: number) => void): Promise<Generated> {
  const system = (await (await fetch(promptUrl)).text()) + '\n\n' + calibrate
  const g = await ask(system, [{ text }], false, onChars)
  if (!g.text.includes('{')) throw new Error('보정 레시피를 받지 못했습니다. 다시 시도해 주세요.')
  return g
}

/** 모델 체인으로 한 번 요청. 한도·모델 없음·혼잡이면 다음 모델로. 스트리밍으로 받아 글자 수를 진행률로 알림 */
async function ask(system: string, parts: Part[], withUrl: boolean, onChars?: (n: number) => void): Promise<Generated> {
  const ai = getAI(app, { backend: new GoogleAIBackend() })
  let last: unknown
  for (const model of MODELS) {
    try {
      const m = getGenerativeModel(ai, { model, systemInstruction: system, tools: withUrl ? [{ urlContext: {} }] : undefined }, { timeout: 300_000 })
      onChars?.(0)
      const r = await m.generateContentStream({ contents: [{ role: 'user', parts }] })
      let n = 0
      for await (const c of r.stream) onChars?.(n += c.text().length)
      const res = await r.response
      const meta = res.candidates?.[0]?.urlContextMetadata?.urlMetadata ?? []
      return { text: res.text(), model, pageRead: withUrl ? meta.some((u) => u.urlRetrievalStatus === 'URL_RETRIEVAL_STATUS_SUCCESS') : null }
    } catch (e) {
      last = e
      const status = e instanceof AIError ? e.customErrorData?.status : undefined
      // 상태 코드 없는 실패(연결 끊김·시간 초과 — 브라우저엔 'Failed to fetch'만 보임, 2026-11-27 3.6 Flash에서 실제 발생)도 다음 모델로.
      // 멈추는 건 요청 자체가 틀린 4xx(400·401·403)뿐
      if (status !== undefined && status !== 429 && status !== 404 && status < 500) break
    }
  }
  throw new Error(explain(last))
}

function explain(e: unknown): string {
  if (e instanceof AIError) {
    if (e.code === 'api-not-enabled') return 'AI 기능이 아직 켜지지 않았습니다 (관리자: Firebase 콘솔 → AI Logic → Gemini Developer API)'
    // 분당 한도(Flash-Lite 15회)일 수도, 하루 한도일 수도 있음 — Google이 구분해 주지 않음
    if (e.customErrorData?.status === 429) return `무료 사용 한도에 걸렸습니다. 1분 뒤 다시 해 보고, 그래도 안 되면 오늘 한도를 다 쓴 것이라 ${aiResetText()}에 다시 채워집니다. 급하면 가이드의 ChatGPT 방법으로 만들어 주세요.`
    if (e.customErrorData?.status === 401) return 'AI 보안 설정(App Check)에 막혔습니다. 관리자에게 알려 주세요.'
    if (e.customErrorData?.status === undefined && e.message.includes('Error fetching from')) return 'AI 서버와 연결이 끊겼습니다. 잠시 뒤 다시 시도하거나, 가이드의 ChatGPT 방법으로 만들어 주세요.'
    if ((e.customErrorData?.status ?? 0) >= 500) return 'AI 서버가 지금 붐빕니다. 잠시 뒤 다시 시도하거나, 가이드의 ChatGPT 방법으로 만들어 주세요.'
  }
  // 그 밖(400·403 등)은 할 일이 보이는 한국어 + 원문은 접힌 '기술 정보'로(ErrorText) — 원문 URL·JSON이 그대로 보이던 것
  const status = e instanceof AIError ? e.customErrorData?.status : undefined
  return `AI 요청이 실패했습니다${status ? ` (HTTP ${status})` : ''}. 사진 수를 줄이거나 잠시 뒤 다시 해 보고, 계속되면 관리자에게 알려 주세요.\n기술 정보: ${String((e as Error)?.message ?? e).slice(0, 400)}`
}

/** 사진을 JPEG로 줄여 보냄(폰 사진 4~5MB → 수백 KB). 긴 상세페이지 캡처도 글자가 읽히게 넓이 1600·면적 1200만 픽셀까지 */
async function toJpegPart(file: File): Promise<Part> {
  const bmp = await createImageBitmap(file)
  const s = Math.min(1, 1600 / bmp.width, Math.sqrt(12e6 / (bmp.width * bmp.height)))
  const c = document.createElement('canvas')
  c.width = Math.round(bmp.width * s); c.height = Math.round(bmp.height * s)
  c.getContext('2d')!.drawImage(bmp, 0, 0, c.width, c.height)
  return { inlineData: { mimeType: 'image/jpeg', data: c.toDataURL('image/jpeg', 0.85).split(',')[1] } }
}
