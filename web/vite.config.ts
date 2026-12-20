/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'
import { VitePWA } from 'vite-plugin-pwa'

// A relative base works for local use and for GitHub Pages project sites
// (https://<user>.github.io/<repo>/) because the app uses hash-based routes.
// Set BASE_PATH=/your-path/ to build for a fixed sub-path instead.
const base = process.env.BASE_PATH ?? './'

export default defineConfig({
  base,
  define: {
    __APP_VERSION__: JSON.stringify(process.env.MELORA_APP_VERSION ?? process.env.npm_package_version ?? 'dev'),
  },
  plugins: [
    react(),
    VitePWA({
      disable: process.env.MELORA_ANDROID === '1',
      registerType: 'autoUpdate',
      includeAssets: ['favicon.png', 'apple-touch-icon.png'],
      manifest: {
        name: 'Melora: your music collection',
        short_name: 'Melora',
        description:
          'Search MusicBrainz, save the songs, albums and artists you love, and open them in your favourite music app.',
        theme_color: '#111017',
        background_color: '#111017',
        display: 'standalone',
        start_url: '.',
        scope: '.',
        icons: [
          { src: 'pwa-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'pwa-512.png', sizes: '512x512', type: 'image/png' },
          { src: 'pwa-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
      },
      workbox: {
        // Only the app shell is cached. Cover images rely on the normal browser
        // cache so opaque cross-origin responses never eat into storage quota.
        globPatterns: ['**/*.{js,css,html,svg,png,woff2}'],
      },
    }),
  ],
  build: {
    rolldownOptions: {
      output: {
        // Long-lived vendor chunks cache well between app updates.
        codeSplitting: {
          groups: [
            {
              name: 'react',
              test: /node_modules[\\/](react|react-dom|scheduler|react-router)[\\/]/,
            },
            { name: 'dexie', test: /node_modules[\\/](dexie|dexie-react-hooks)[\\/]/ },
          ],
        },
      },
    },
  },
  test: {
    environment: 'jsdom',
    setupFiles: ['./src/test/setup.ts'],
    include: ['src/**/*.test.{ts,tsx}'],
  },
})
