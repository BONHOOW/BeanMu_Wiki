// AI로 레시피 만들기 — Firebase AI Logic + Gemini 무료 등급(카드 없음, Spark 그대로).
// 무료 등급엔 구글 검색이 없어서 조사는 판매 페이지 링크(URL context)와 사진만으로 한다.
// 이 파일은 가져오기 창에서 필요할 때만 불러온다(번들 분리).
import { AIError, GoogleAIBackend, getAI, getGenerativeModel, type Part } from 'firebase/ai'
import promptUrl from '../../ChatGPT_Prompt.md?url'
import { aiResetText, app } from './firebase'

// 무료 한도는 모델마다 따로라, 앞 모델이 한도(429)·혼잡(5xx)이면 다음 모델로.
// 하루 한도(팀 공용, 미국 서부 자정 초기화, 2026-11-27 Service Usage API 확인): 3.8 Flash 20 · 3.6 Flash 20 · 3.5 Flash-Lite 500
// 분당: Flash 5 · Flash-Lite 15 → ImportPage AI_DAILY
const MODELS = ['gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite']

const WEB_RULES = `

# 이 요청의 조건 (빈무위키 웹 — 위 규칙보다 우선)
- 지금은 모드 A(새 원두)입니다. 되묻지 말고 바로 설계하세요.
- 웹 검색 도구가 없습니다. 1단계 조사는 사용자가 준 **판매 페이지(URL — 직접 읽을 수 있음)**, **사진**(봉투·상세 이미지 — 글자와 배전도 그래픽까지 읽기), 메시지만 근거로 하세요. 거기 없는 값은 일반 지식으로 채우되 값 뒤에 \` (추정)\`을 붙이고(roastLevel은 앱 이름만, 근거는 memo), 그래도 모르면 "".
- 판매 페이지를 열지 못했으면 memo 🧭 첫 항목에 \`• 판매 페이지를 읽지 못해 사진·이름으로만 조사함\`을 적으세요.
- 위 프롬프트의 JSON 예시 원두(콜롬비아 엘 파라이소 리치피치 등)는 **형식 예시일 뿐**입니다. 그 원두의 이름·산지·노트·수치와 **푸어 구조 조합**을 가져다 쓰지 말고, 이 원두에 맞게 새로 고르세요.
- 페이지와 사진을 읽어도 어떤 원두인지 알 수 없으면 JSON 없이 \`원두를 확인할 수 없음\` 한 줄만 출력하세요.
- 출력은 📋·🧭·⚙️·⏱️·💡 섹션 없이 **📦 JSON 코드블록 하나만** 출력하세요. 설계 내용은 평소대로 JSON의 memo와 각 brew의 notes에 담으세요.
- bean.url에는 사용자가 준 판매 페이지 URL을 그대로 넣으세요(없으면 "").

# 출력 전 점검표 — 자주 틀리는 것. 하나라도 어기면 고친 뒤 출력
1. 푸어 구조는 4절 표의 '맞는 원두'로 고른다. **P1은 초콜릿·캐러멜·견과 위주이면서 미디엄 다크 이상일 때만**(쓰면 memo에 이유). 내추럴·무산소·허니·발효는 P5가 우선 후보.
2. **P5는 블룸 뒤 4~6회** 작은 푸어(3~5 g/s). 블룸 뒤 3회 이하면 P3다.
3. memo의 드리퍼 줄은 **실제 레시피의 구조와 같아야** 한다. ICED와 HOT 구조가 다르면 \`• 드리퍼 ICED: V60 P? / NEO P? / 스위치 S?\`와 \`• 드리퍼 HOT: …\` 두 줄로.
4. 같은 서빙에서 V60과 NEO는 다른 구조.
5. 물 온도는 2단계 3번의 배전도 범위 안. **ICED는 범위 상단**, NEO 스위치는 거기에 +1°C.
6. 시간은 3단계 범위로: ICED 20g:180g 1:45~2:30, P4는 HOT 3:00~3:30, P5는 +15~30초, **S1은 밸브를 2:00~2:30에 열고 3:00~3:45 종료**, S2·S3 종료 2:45~3:30.
7. cupNotes는 5개 이내. roaster는 판매 페이지 표기 그대로(띄어쓰기 포함).`

export interface Generated { text: string; model: string; pageRead: boolean | null }

// 한 번에 6개(ICED·HOT × 드리퍼 3). ICED·HOT을 두 요청으로 나누는 것도 실측했지만(2026-11-26, Flash-Lite)
// 규칙 위반 수·분량이 같았고, 둘째 요청이 앞 레시피를 다시 넣어 중복되는 문제가 생겨 한 번으로 둠.
export async function generateRecipe(input: { url: string; note: string; photos: File[] }, onChars?: (n: number) => void): Promise<Generated> {
  const system = (await (await fetch(promptUrl)).text()) + WEB_RULES
  const url = input.url.trim()
  const note = input.note.trim()
  const photos = await Promise.all(input.photos.map(toJpegPart))
  const g = await ask(system, [
    { text: [url && `판매 페이지: ${url}`, note && `요청·메모: ${note}`, photos.length && `사진 ${photos.length}장 첨부`].filter(Boolean).join('\n') || '사진의 원두' },
    ...photos,
  ], !!url, onChars)
  // 근거 없이 지어낸 결과는 보여 주지 않음(실측: 페이지를 못 읽으면 프롬프트 예시 원두를 베껴 냄)
  if (g.pageRead === false && !photos.length) throw new Error('판매 페이지를 읽지 못했습니다. 봉투나 상세페이지 사진을 함께 올려 주세요.')
  if (!g.text.includes('{')) throw new Error('링크·사진에서 원두를 확인하지 못했습니다. 상세페이지 캡처나 봉투 사진을 올려 주세요.')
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
      if (status !== 429 && status !== 404 && (status ?? 0) < 500) break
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
    if ((e.customErrorData?.status ?? 0) >= 500) return 'AI 서버가 지금 붐빕니다. 잠시 뒤 다시 시도하거나, 가이드의 ChatGPT 방법으로 만들어 주세요.'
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
