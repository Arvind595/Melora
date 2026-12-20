import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import react from '@vitejs/plugin-react'
import { build } from 'vite'
import { VitePWA } from 'vite-plugin-pwa'

const output = new URL('../artifacts/Melora-Web.html', import.meta.url)
const icon = await readFile(new URL('./public/favicon.png', import.meta.url))
const packageJson = JSON.parse(await readFile(new URL('./package.json', import.meta.url), 'utf8'))

const bundles = await build({
  root: fileURLToPath(new URL('./', import.meta.url)),
  configFile: false,
  base: './',
  publicDir: false,
  define: { __APP_VERSION__: JSON.stringify(packageJson.version) },
  plugins: [react(), VitePWA({ disable: true })],
  build: {
    write: false,
    assetsInlineLimit: 1000000,
    chunkSizeWarningLimit: 750,
    modulePreload: false,
    cssCodeSplit: false,
    rolldownOptions: { output: { codeSplitting: false } },
  },
})

const files = new Map((Array.isArray(bundles) ? bundles : [bundles])
  .flatMap((bundle) => bundle.output.map((file) => [
    file.fileName, file.type === 'chunk' ? file.code : String(file.source),
  ])))

function getFile(name) {
  const source = files.get(name.replace(/^\.\//, ''))
  if (source === undefined) throw new Error(`Portable build asset missing: ${name}`)
  return source
}

const html = getFile('index.html')
  .replace(/<script type="module" crossorigin src="([^"]+)"><\/script>/g,
    (_, name) => `<script type="module">${getFile(name).replace(/<\/script/gi, '<\\/script')}</script>`)
  .replace(/<link rel="stylesheet" crossorigin href="([^"]+)">/g,
    (_, name) => `<style>${getFile(name)}</style>`)
  .replace('./favicon.png', `data:image/png;base64,${icon.toString('base64')}`)
  .replace(/\s*<link rel="apple-touch-icon"[^>]*>/, '')

await mkdir(new URL('./', output), { recursive: true })
await writeFile(output, html)
console.log(fileURLToPath(output))
