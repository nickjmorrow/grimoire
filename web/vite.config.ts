import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// Two pages: the app (index.html) and passkey enrollment (enroll.html), which the server puts on separate listeners.
// The build lands in dist/client. In dev, /api goes to the app listener and /enroll to the enrollment one.
export default defineConfig({
  plugins: [react()],
  build: { outDir: 'dist/client', emptyOutDir: true, rollupOptions: { input: ['index.html', 'enroll.html'] } },
  server: { proxy: { '/api': 'http://127.0.0.1:8795', '/enroll/': 'http://127.0.0.1:8796' } },
})
