import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// 가이드가 저장소 루트의 프롬프트·지침·예시 원본을 직접 가져옴
export default defineConfig({ plugins: [react()], server: { fs: { allow: ['..'] } } })
