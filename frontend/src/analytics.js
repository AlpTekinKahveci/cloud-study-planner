const GA_ID = 'G-4M1MYXF5N3'

let enabled = false
let initialized = false

export function setAnalyticsEnabled(value) {
  enabled = value
  window[`ga-disable-${GA_ID}`] = !value

  if (!value || initialized) return

  window.dataLayer = window.dataLayer || []

  window.gtag = function () {
    window.dataLayer.push(arguments)
  }

  window.gtag('js', new Date())

  window.gtag('config', GA_ID, {
    send_page_view: false,
    allow_google_signals: false,
    allow_ad_personalization_signals: false,
    page_location: window.location.origin + '/',
    page_referrer: ''
  })

  const script = document.createElement('script')
  script.async = true
  script.referrerPolicy = 'no-referrer'
  script.src =
    'https://www.googletagmanager.com/gtag/js?id=' + GA_ID

  document.head.appendChild(script)

  initialized = true
}

export function trackEvent(name, parameters = {}) {
  if (!enabled) return

  window.gtag?.('event', name, {
    ...parameters,
    page_location: window.location.origin + '/',
    page_referrer: ''
  })
}
