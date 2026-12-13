import { defineConfig } from 'vite'

export default defineConfig({
  server: {
    port: 5173,
    strictPort: true,
    proxy: process.env.API_URL ? {
      '/api': {
        target: process.env.API_URL,
        changeOrigin: true,
        rewrite: path => path.replace(/^\/api/, '')
      }
    } : {}
  }
})
