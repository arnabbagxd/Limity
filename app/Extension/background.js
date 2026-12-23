// Reads usage pages for the Limity app, with the accounts already signed in to this browser.
// Limity can only ask for what is listed here. Cookies and passwords are never read or sent.
const uuid = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}'
const sites = {
  'Claude Duet': {
    origin: 'https://claude.ai',
    get: [/^\/api\/organizations$/, new RegExp(`^/api/organizations/${uuid}/usage$`, 'i')]
  },
  Gemini: {
    origin: 'https://gemini.google.com',
    get: [/^\/u\/[0-3]\/_\/BardChatUi\/graphql\/schemas\/GEMINI_WEB_GRAPHQL\/executeQuery\?[\w%&=.]+$/]
  },
  Muse: {
    origin: 'https://muse.ai',
    get: [/^\/$/, /^\/_next\/static\/(?:immutable\/)?chunks\/[\w~.-]+\.js$/],
    post: { path: '/', body: '[{"includeAgreement":true}]', action: /^[0-9a-f]{40,128}$/ }
  },
  'Grok Bot': {
    origin: 'https://cursor.com',
    get: [],
    post: { path: '/api/dashboard/get-sand-usage-status', body: '{}' }
  }
}

function allowed(site, { path, body, action }) {
  if (!body) return !action && site.get.some(rule => rule.test(path))
  const post = site.post
  return !!post && path === post.path && body === post.body && (post.action ? post.action.test(action ?? '') : !action)
}

async function read(message) {
  await ready
  const site = typeof message.service === 'string' && Object.hasOwn(sites, message.service) ? sites[message.service] : null
  if (!site || typeof message.path !== 'string' || !allowed(site, message)) return { status: 0 }
  const options = { credentials: 'include', cache: 'no-store', redirect: 'manual', signal: AbortSignal.timeout(30000) }
  if (message.body) {
    options.method = 'POST'
    options.body = message.body
    options.headers = message.action
      ? { 'Next-Action': message.action, Accept: 'text/x-component', 'Content-Type': 'text/plain;charset=UTF-8' }
      : { 'Content-Type': 'application/json' }
  }
  try {
    const reply = await fetch(site.origin + message.path, options)
    return { status: reply.status, type: reply.type, body: await reply.text() }
  } catch {
    return { status: 0 }
  }
}

let port = null

async function browserName() {
  if (await navigator.brave?.isBrave?.()) return 'Brave'
  return /Edg\//.test(navigator.userAgent) ? 'Edge' : 'Chrome'
}

// The open connection keeps this worker running. It ends when Limity quits, and starts again here.
function connect() {
  if (port) return
  const mine = chrome.runtime.connectNative('local.limity')
  const started = Date.now()
  port = mine
  mine.onMessage.addListener(async message => {
    // At most once a minute: a browser stops an extension that keeps reloading.
    if (message.reload) return setTimeout(() => chrome.runtime.reload(), Math.max(0, 60000 - performance.now()))
    const reply = await read(message)
    if (port !== mine) return
    try {
      mine.postMessage({ id: message.id, ...reply })
    } catch { // over the browser's 64 MB limit
      mine.postMessage({ id: message.id, status: 0 })
    }
  })
  mine.onDisconnect.addListener(() => {
    void chrome.runtime.lastError
    port = null
    // Limity isn't installed when this ends at once. The alarm tries again within a minute.
    if (Date.now() - started > 5000) setTimeout(connect, 2000)
  })
  browserName().then(browser => {
    if (port === mine) mine.postMessage({ hello: browser, version: chrome.runtime.getManifest().version })
  })
}

// These sites refuse a request that names an extension as its origin, so name the site itself.
const rules = Object.values(sites).filter(site => site.post).map((site, index) => ({
  id: index + 1,
  action: { type: 'modifyHeaders', requestHeaders: [{ header: 'origin', operation: 'set', value: site.origin }] },
  condition: {
    initiatorDomains: [chrome.runtime.id], requestDomains: [new URL(site.origin).hostname],
    requestMethods: ['post'], resourceTypes: ['xmlhttprequest', 'other']
  }
}))
const ready = chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: rules.map(rule => rule.id), addRules: rules }).catch(() => {})

chrome.runtime.onStartup.addListener(connect)
chrome.runtime.onInstalled.addListener(connect)
chrome.alarms.create('connect', { periodInMinutes: 1 })
chrome.alarms.onAlarm.addListener(connect)
ready.then(connect)
