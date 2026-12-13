import { getToken } from './auth'

export async function api(path, method = 'GET', body) {
  const token = await getToken()

  const result = await fetch('/api' + path, {
    method,
    headers: {
      'Authorization': `Bearer ${token}`,
      ...(body !== undefined
        ? { 'Content-Type': 'application/json' }
        : {})
    },
    body: body !== undefined
      ? JSON.stringify(body)
      : undefined
  })

  const data = await result.json()

  if (!result.ok) {
    throw new Error(data.error || `HTTP ${result.status}`)
  }

  return data
}

export { trackEvent } from './analytics'
