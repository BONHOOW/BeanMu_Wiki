// AI로 레시피 만들기 — Firebase AI Logic + Gemini 무료 등급(카드 없음, Spark 그대로).
// 무료 등급엔 구글 검색이 없어서 조사는 판매 페이지 링크(URL context)와 사진만으로 한다.
// 이 파일은 가져오기 창에서 필요할 때만 불러온다(번들 분리).
import { AIError, GoogleAIBackend, getAI, getGenerativeModel, type Part } from 'firebase/ai'
import promptUrl from '../../ChatGPT_Prompt.md?url'
import { app } from './firebase'

// 무료 한도는 모델마다 따로라, 앞 모델이 한도(429)면 다음 모델로. ponytail: 하루 수십 회 규모 — 더 필요하면 유료 등급
const MODELS = ['gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite']

const WEB_RULES = `

# 이 요청의 조건 (빈무위키 웹 — 위 규칙보다 우선)
- 지금은 모드 A(새 원두)입니다. 되묻지 말고 바로 설계하세요.
- 웹 검색 도구가 없습니다. 1단계 조사는 사용자가 준 **판매 페이지(URL — 직접 읽을 수 있음)**, **사진**(봉투·상세 이미지 — 글자와 배전도 그래픽까지 읽기), 메시지만 근거로 하세요. 거기 없는 값은 일반 지식으로 채우되 값 뒤에 \` (추정)\`을 붙이고(roastLevel은 앱 이름만, 근거는 memo), 그래도 모르면 "".
- 판매 페이지를 열지 못했으면 memo 🧭 첫 항목에 \`• 판매 페이지를 읽지 못해 사진·이름으로만 조사함\`을 적으세요.
- 위 프롬프트의 JSON 예시 원두(콜롬비아 엘 파라이소 리치피치 등)는 **형식 예시일 뿐**입니다. 그 원두의 이름·산지·노트·수치를 가져다 쓰지 마세요.
- 페이지와 사진을 읽어도 어떤 원두인지 알 수 없으면 JSON 없이 \`원두를 확인할 수 없음\` 한 줄만 출력하세요.
- 출력은 📋·🧭·⚙️·⏱️·💡 섹션 없이 **📦 JSON 코드블록 하나만** 출력하세요. 설계 내용은 평소대로 JSON의 memo와 각 brew의 notes에 담으세요.
- bean.url에는 사용자가 준 판매 페이지 URL을 그대로 넣으세요(없으면 "").`

export interface Generated { text: string; model: string; pageRead: boolean | null }

export async function generateRecipe(input: { url: string; note: string; photos: File[] }): Promise<Generated> {
  const system = (await (await fetch(promptUrl)).text()) + WEB_RULES
  const url = input.url.trim()
  const parts: Part[] = [
    { text: [url && `판매 페이지: ${url}`, input.note.trim() && `요청·메모: ${input.note.trim()}`, input.photos.length && `사진 ${input.photos.length}장 첨부`].filter(Boolean).join('\n') || '사진의 원두' },
    ...(await Promise.all(input.photos.map(toJpegPart))),
  ]
  const ai = getAI(app, { backend: new GoogleAIBackend() })
  let last: unknown
  for (const model of MODELS) {
    try {
      const m = getGenerativeModel(ai, { model, systemInstruction: system, tools: url ? [{ urlContext: {} }] : undefined }, { timeout: 300_000 })
      const res = (await m.generateContent({ contents: [{ role: 'user', parts }] })).response
      const meta = res.candidates?.[0]?.urlContextMetadata?.urlMetadata ?? []
      const pageRead = url ? meta.some((u) => u.urlRetrievalStatus === 'URL_RETRIEVAL_STATUS_SUCCESS') : null
      // 근거 없이 지어낸 결과는 보여 주지 않음(실측: 페이지를 못 읽으면 프롬프트 예시 원두를 베껴 냄)
      if (pageRead === false && !input.photos.length) throw new Error('판매 페이지를 읽지 못했습니다. 봉투나 상세페이지 사진을 함께 올려 주세요.')
      const text = res.text()
      if (!text.includes('{')) throw new Error('링크·사진에서 원두를 확인하지 못했습니다. 상세페이지 캡처나 봉투 사진을 올려 주세요.')
      return { text, model, pageRead }
    } catch (e) {
      last = e
      const status = e instanceof AIError ? e.customErrorData?.status : undefined
      if (status !== 429 && status !== 404 && status !== 500 && status !== 503) break   // 한도 초과·모델 없음·혼잡만 다음 모델로
    }
  }
  throw new Error(explain(last))
}

function explain(e: unknown): string {
  if (e instanceof AIError) {
    if (e.code === 'api-not-enabled') return 'AI 기능이 아직 켜지지 않았습니다 (관리자: Firebase 콘솔 → AI Logic → Gemini Developer API)'
    if (e.customErrorData?.status === 429) return '오늘 무료 사용량을 다 썼습니다. 내일 다시 하거나, 가이드의 ChatGPT 방법으로 만들어 주세요.'
    if (e.customErrorData?.status === 401) return 'AI 보안 설정(App Check)에 막혔습니다. 관리자에게 알려 주세요.'
    if ([500, 503].includes(e.customErrorData?.status ?? 0)) return 'AI 서버가 지금 붐빕니다. 잠시 뒤 다시 시도하거나, 가이드의 ChatGPT 방법으로 만들어 주세요.'
  }
  return String((e as Error)?.message ?? e)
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
