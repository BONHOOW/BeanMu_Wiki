import { readFileSync } from 'node:fs'
import { defineConfig, type Plugin } from 'vite'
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
export default defineConfig({ plugins: [react(), appPrompt], server: { fs: { allow: ['..'] } } })
