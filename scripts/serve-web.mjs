import { createServer } from 'node:http'
import { createReadStream } from 'node:fs'
import { stat } from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { spawn } from 'node:child_process'

const directory = fileURLToPath(new URL('../web/dist/', import.meta.url))
const hostname = '127.0.0.1'
const port = 4278
const address = `http://${hostname}:${port}/`
const types = {
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.webmanifest': 'application/manifest+json',
  '.woff2': 'font/woff2',
}

const server = createServer(async (request, response) => {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    response.writeHead(405, { Allow: 'GET, HEAD' }).end()
    return
  }

  try {
    const pathname = decodeURIComponent(new URL(request.url, address).pathname)
    const filename = path.resolve(directory, pathname === '/' ? 'index.html' : `.${pathname}`)
    const relative = path.relative(directory, filename)
    if (relative === '..' || relative.startsWith(`..${path.sep}`) || path.isAbsolute(relative)) {
      response.writeHead(404).end()
      return
    }

    const info = await stat(filename)
    if (!info.isFile()) {
      response.writeHead(404).end()
      return
    }

    response.writeHead(200, {
      'Content-Type': types[path.extname(filename)] ?? 'application/octet-stream',
      'Content-Length': info.size,
      'X-Content-Type-Options': 'nosniff',
      'Cache-Control': relative.startsWith(`assets${path.sep}`) ? 'public, max-age=31536000, immutable' : 'no-cache',
    })
    if (request.method === 'HEAD') response.end()
    else createReadStream(filename).on('error', () => response.destroy()).pipe(response)
  } catch {
    response.writeHead(404).end()
  }
})

server.on('error', (error) => {
  const message = error.code === 'EADDRINUSE' ? `Port ${port} is already in use.` : error.message
  console.error(`Melora could not start. ${message}`)
  process.exitCode = 1
})

server.listen(port, hostname, () => {
  console.log(`Melora is ready at ${address}`)
  if (process.argv.includes('--open') && process.platform === 'win32') {
    const child = spawn('rundll32.exe', ['url.dll,FileProtocolHandler', address], { stdio: 'ignore' })
    child.on('error', () => console.log(`Open ${address} in your browser.`))
  }
})
