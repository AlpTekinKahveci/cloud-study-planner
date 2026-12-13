import express from 'express'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const app = express()

const dirname = path.dirname(fileURLToPath(import.meta.url))
const apiUrl = process.env.API_URL?.replace(/\/+$/, '')

if (!apiUrl) {
  throw new Error('API_URL is required')
}

app.disable('x-powered-by')

app.use(
  '/api',
  express.raw({ type: () => true, limit: '3mb' }),
  async (req, res) => {
    try {
      const headers = {}

      if (req.headers.authorization) {
        headers.Authorization = req.headers.authorization
      }

      if (req.headers['content-type']) {
        headers['Content-Type'] = req.headers['content-type']
      }

      const result = await fetch(apiUrl + req.url, {
        method: req.method,
        headers,
        redirect: 'manual',
        signal: AbortSignal.timeout(30000),
        body: ['GET', 'HEAD'].includes(req.method)
          ? undefined
          : req.body
      })

      res.status(result.status)
      res.set('Cache-Control', 'no-store')
      res.set(
        'Content-Type',
        result.headers.get('content-type') || 'application/json'
      )

      res.send(Buffer.from(await result.arrayBuffer()))
    } catch {
      res.status(502).json({
        error: 'AWS backend connection failed'
      })
    }
  }
)

app.use(express.static(path.join(dirname, 'dist')))

app.get('/', (req, res) => {
  res.sendFile(path.join(dirname, 'dist', 'index.html'))
})

const port = Number(process.env.PORT || 8080)

app.listen(port, '0.0.0.0', () => {
  console.log(`Cloud Study Planner listening on port ${port}`)
})
