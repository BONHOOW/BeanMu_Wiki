import { readFileSync } from 'node:fs'
import { defineConfig, loadEnv, type Plugin } from 'vite'
import react from '@vitejs/plugin-react'

// 맥·iOS 앱이 받는 AI 지침(src/ai.ts와 같은 글): 고정 주소 /ai/prompt.md(AI로 만들기)·/ai/calibrate.md(맛 보정)로 배포
const appPrompt: Plugin = {
  name: 'app-prompt',
  generateBundle() {
    const read = (p: string) => readFileSync(new URL(p, import.meta.url), 'utf8')
    const base = read('../ChatGPT_Prompt.md') + '\n\n'
    this.emitFile({ type: 'asset', fileName: 'ai/prompt.md', source: base + read('./src/ai-rules.md') })
    this.emitFile({ type: 'asset', fileName: 'ai/calibrate.md', source: base + read('./src/ai-calibrate.md') })
  },
}

// 가이드가 저장소 루트의 프롬프트·지침·예시 원본을 직접 가져옴
export default defineConfig(({ command, mode }) => {
  // web/.env 없는 사본(워크트리·새 클론)에서 빌드하면 운영이 빈 화면(auth/invalid-api-key)이 됨 — 2026-12-04 00:43~08:53 장애
  const env = loadEnv(mode, new URL('.', import.meta.url).pathname, 'VITE_FB_')
  const missing = ['VITE_FB_API_KEY', 'VITE_FB_AUTH_DOMAIN', 'VITE_FB_PROJECT_ID', 'VITE_FB_APP_ID'].filter((k) => !env[k])
  if (command === 'build' && missing.length) throw new Error(`web/.env에 ${missing.join(', ')} 없음 — 이대로 배포하면 사이트가 빈 화면이 됩니다`)
  return { plugins: [react(), appPrompt], server: { fs: { allow: ['..'] } } }
})
