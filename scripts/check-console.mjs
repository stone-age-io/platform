#!/usr/bin/env node
// Opens every console screen in a real browser, against a real server with the
// demo data, as each of the roles. It fails on an error toast, a refused API
// request, a browser console error, or a screen that never finishes loading.
//
// v0.38.0 removed a field that two forms still filtered on. Neither form could
// load, and every other test passed: the unit tests mock PocketBase.
//
//   cd ui && npm run build && cd ..       # the binary embeds the console
//   node scripts/check-console.mjs
//   BIN=./stone-age node scripts/check-console.mjs   # check a binary you have
//   ONLY=/nebula node scripts/check-console.mjs      # only paths that contain this
//   KEEP=1 node scripts/check-console.mjs            # keep the temp dir and the log
//
// Needs go, and Chrome (or Edge). The screens come from the console's own
// router, so a new one is covered without a change here, unless its path has a
// parameter: then say below where to find a value for it.

import { spawn, spawnSync } from 'node:child_process'
import { closeSync, mkdtempSync, openSync, readFileSync, rmSync } from 'node:fs'
import { createRequire } from 'node:module'
import { createServer } from 'node:net'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const require = createRequire(join(ROOT, 'ui', 'package.json'))
const { chromium } = require('playwright-core')
const { wsconnect, credsAuthenticator } = require('@nats-io/nats-core')
const { jetstreamManager } = require('@nats-io/jetstream')
const { Kvm } = require('@nats-io/kv')

const DEMO_PASSWORD = 'demo1234' // internal/demoseed/inventory.go
const SUPERUSER = 'su@console.test'
const SERVICE = 'console-check'
const STREAM = 'CONSOLE_CHECK'
const BUCKET = 'console_check'

// One person for each role, all in the northwind organization. The operator is
// an admin there, so they open only the screens that are for operators. `min` is the
// fewest screens the role must reach, so a check that is redirected away from
// every screen cannot pass.
const PEOPLE = [
  { role: 'owner', email: 'dana@northwind.example', min: 45, all: true, tabs: 3 },
  { role: 'operator', email: 'casey@msp.example', min: 5, all: true, operator: true },
  { role: 'member', email: 'elena@northwind.example', min: 8, tabs: 2 },
  { role: 'viewer', email: 'audit@northwind.example', min: 5, tabs: 2 },
  { role: 'dashboard', email: 'dock-display@northwind.example', min: 2, tabs: 2 },
]

// Where the value of an :id comes from: the longest prefix wins. A filter picks
// a record that has the most to show.
const RECORDS = {
  '/organizations/': ['organizations', 'code = "northwind"'],
  '/organization/members/': ['memberships'],
  '/things/types/': ['thing_types'],
  '/things/operations/': ['thing_type_operations'],
  '/things/': ['things', 'nats_user != "" && nebula_host != ""'],
  '/locations/types/': ['location_types'],
  '/locations/': ['locations', 'parent != ""'],
  '/nats/users/': ['nats_users'],
  '/nats/roles/': ['nats_roles'],
  '/nats/exports/': ['nats_account_exports'],
  '/nats/imports/': ['nats_account_imports'],
  '/nebula/networks/': ['nebula_networks'],
  '/nebula/hosts/': ['nebula_hosts'],
}
const NAMES = { '/nats/streams/': STREAM, '/nats/kv/': BUCKET, '/nats/services/': SERVICE }

const sleep = ms => new Promise(r => setTimeout(r, ms))
const work = mkdtempSync(join(tmpdir(), 'stone-age-console-'))
const cleanup = []
let failures = 0
const fail = msg => { failures++; console.log(`  FAIL  ${msg}`) }

async function freePorts(n) {
  const servers = await Promise.all(Array.from({ length: n }, () => new Promise(r => {
    const s = createServer().listen(0, '127.0.0.1', () => r(s))
  })))
  const ports = servers.map(s => s.address().port)
  await Promise.all(servers.map(s => new Promise(r => s.close(r))))
  return ports
}

async function startPlatform() {
  let bin = process.env.BIN && resolve(process.env.BIN)
  if (!bin) {
    if (readFileSync(join(ROOT, 'pb_public', 'index.html'), 'utf8').includes('Placeholder.')) {
      throw new Error('the console is not built. Run: cd ui && npm run build')
    }
    bin = join(work, process.platform === 'win32' ? 'stone-age.exe' : 'stone-age')
    console.log('=== building ===')
    if (spawnSync('go', ['build', '-o', bin, '.'], { cwd: ROOT, stdio: 'inherit' }).status !== 0) throw new Error('go build failed')
  }

  const [http, nats, ws, leaf] = await freePorts(4)
  const password = `check-${Math.random().toString(36).slice(2)}-${Date.now()}`
  const env = {
    ...process.env,
    STONE_AGE_BOOTSTRAP_PASSWORD: password,
    STONE_AGE_NATS_SERVER_URL: `nats://127.0.0.1:${nats}`,
    STONE_AGE_NATS_WEBSOCKET_URLS: `ws://127.0.0.1:${ws}`,
  }
  const natsDir = join(work, 'nats-config')
  const base = [`--dir=${join(work, 'pb_data')}`, '--dev=false']
  const run = (...args) => {
    const r = spawnSync(bin, [...base, ...args], { cwd: work, env, encoding: 'utf8' })
    if (r.status !== 0) throw new Error(`stone-age ${args[0]} failed:\n${r.stdout}${r.stderr}`.slice(-3000))
  }
  console.log('=== a new install, with the demo data ===')
  run('init', '--email', SUPERUSER, '--operator-org', 'Console Check')
  run('nats', 'export', '--output', natsDir, '--port', `${nats}`, '--websocket-port', `${ws}`, '--leafnode-port', `${leaf}`)
  run('demo-seed', '--confirm', '--things', '20')

  const log = openSync(join(work, 'server.log'), 'w')
  const proc = spawn(bin, [...base, 'serve', '--nats', '--nats-config', join(natsDir, 'nats.conf'), '--http', `127.0.0.1:${http}`],
    { cwd: work, env, stdio: ['ignore', log, log] })
  closeSync(log)
  cleanup.push(async () => {
    const gone = new Promise(r => proc.once('exit', r))
    if (proc.exitCode === null && proc.kill()) await gone
  })

  const url = `http://127.0.0.1:${http}`
  for (let i = 0; ; i++) {
    if (proc.exitCode !== null || i > 240) throw new Error('the server did not become ready')
    if (await fetch(`${url}/api/ready`).then(r => r.ok, () => false)) break
    await sleep(250)
  }
  return { url, ws: `ws://127.0.0.1:${ws}`, password }
}

/** One API call. Throws on a refusal, with the server's words. */
async function api(url, token, path, body, method = body ? 'POST' : 'GET') {
  const r = await fetch(`${url}/api${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token && { Authorization: token }) },
    body: body && JSON.stringify(body),
  })
  const text = await r.text()
  if (!r.ok) throw new Error(`${path}: ${r.status} ${text}`)
  return JSON.parse(text)
}

const signIn = (url, collection, identity, password) =>
  api(url, '', `/collections/${collection}/auth-with-password`, { identity, password })

const first = async (url, token, collection, filter) => {
  const q = filter ? `&filter=${encodeURIComponent(filter)}` : ''
  return (await api(url, token, `/collections/${collection}/records?perPage=1${q}`)).items[0]
}

/** What the demo data lacks: an export, an import, an invitation, a stream, a bucket, a service. */
async function addFixtures({ url, ws, password }) {
  const su = (await signIn(url, '_superusers', SUPERUSER, password)).token
  const { token, record: owner } = await signIn(url, 'users', PEOPLE[0].email, DEMO_PASSWORD)
  const organization = owner.current_organization
  const account = await first(url, su, 'nats_accounts', `organization = "${organization}"`)
  const other = await first(url, su, 'nats_accounts', `organization != "${organization}" && public_key != ""`)

  const create = (collection, body) => api(url, token, `/collections/${collection}/records`, { organization, ...body })
  await create('nats_account_exports', { account_id: account.id, name: 'check', subject: 'check.out.>', type: 'stream' })
  await create('nats_account_imports', { account_id: account.id, name: 'check', subject: 'check.in.>', type: 'stream', account: other.public_key })
  await create('invites', { email: 'invited@console.test', role: 'member', invited_by: owner.id })

  // As an identity that may do each thing: the owner for JetStream, a gateway for the service.
  const membership = await first(url, su, 'memberships', `user = "${owner.id}" && organization = "${organization}"`)
  const ownerNats = await first(url, su, 'nats_users', `id = "${membership.nats_user}"`)
  const gateway = await first(url, su, 'nats_users', `organization = "${organization}" && role_id.name = "gateway"`)
  // pb-nats publishes the accounts after a delay, and until then the server refuses them.
  const connect = async user => {
    for (let i = 0; ; i++) {
      try {
        const nc = await wsconnect({ servers: ws, authenticator: credsAuthenticator(new TextEncoder().encode(user.creds_file)) })
        cleanup.push(() => nc.close())
        return nc
      } catch (err) {
        if (i > 90) throw new Error(`NATS refused ${user.nats_username}: ${err.message}`)
        await sleep(500)
      }
    }
  }
  const [nc, svc] = await Promise.all([connect(ownerNats), connect(gateway)])
  const jsm = await jetstreamManager(nc)
  await jsm.streams.add({ name: STREAM, subjects: ['check.stream.>'], max_bytes: 1024 * 1024 })
  const kv = await new Kvm(nc).create(BUCKET, { max_bytes: 1024 * 1024 })
  await kv.put('a.key', '{"value":1}')

  const id = { name: SERVICE, id: 'CHECK1', version: '1.0.0', metadata: {} }
  const answers = {
    PING: { ...id, type: 'io.nats.micro.v1.ping_response' },
    INFO: { ...id, type: 'io.nats.micro.v1.info_response', description: 'check', endpoints: [{ name: 'e', subject: 'check.e', queue_group: 'q', metadata: {} }] },
    STATS: { ...id, type: 'io.nats.micro.v1.stats_response', started: new Date().toISOString(),
      endpoints: [{ name: 'e', subject: 'check.e', queue_group: 'q', num_requests: 1, num_errors: 0, last_error: '', processing_time: 1, average_processing_time: 1 }] },
  }
  for (const verb of Object.keys(answers)) {
    for (const subject of [`$SRV.${verb}`, `$SRV.${verb}.${SERVICE}`]) {
      svc.subscribe(subject, { callback: (_err, m) => m.respond(JSON.stringify(answers[verb])) })
    }
  }
  await svc.flush()

  // Casey starts in another organization, as a viewer.
  const casey = await signIn(url, 'users', PEOPLE[1].email, DEMO_PASSWORD)
  await api(url, casey.token, `/collections/users/records/${casey.record.id}`, { current_organization: organization }, 'PATCH')
  return token
}

/** The path with its parameters filled in from the owner's organization. */
async function fill(url, token, path) {
  if (!path.includes(':')) return path
  const longest = table => Object.keys(table).filter(p => path.startsWith(p)).sort((a, b) => b.length - a.length)[0]
  const named = longest(NAMES)
  if (named) return path.replace(/:\w+/, NAMES[named])
  const prefix = longest(RECORDS)
  if (!prefix) throw new Error(`${path} is a new screen with a parameter. Add it to RECORDS or NAMES in this script.`)
  const [collection, filter] = RECORDS[prefix]
  const record = await first(url, token, collection, filter)
  if (!record) throw new Error(`${path}: the demo data has no ${collection}${filter ? ` where ${filter}` : ''}`)
  return path.replace(/:\w+/, record.id)
}

async function launch() {
  const args = ['--enable-unsafe-swiftshader'] // the maps need WebGL, and CI has no GPU
  for (const channel of ['chrome', 'msedge']) {
    try { return await chromium.launch({ channel, args }) } catch { /* not installed */ }
  }
  throw new Error('neither Chrome nor Edge is installed')
}

/** A signed-in browser session that notes each error toast. */
async function openAs(browser, url, person) {
  const context = await browser.newContext({ viewport: { width: 1280, height: 900 } })
  // Nothing leaves this machine: a map style with no tiles, and nothing else.
  await context.route(u => !u.href.startsWith(url), route =>
    /\/styles\//.test(route.request().url())
      ? route.fulfill({ json: { version: 8, sources: {}, layers: [] } })
      : route.fulfill({ status: 204 }))
  // A toast disappears after a few seconds, so note it when it appears.
  await context.addInitScript(() => {
    window.__toasts = []
    new MutationObserver(records => {
      for (const r of records) for (const n of r.addedNodes) {
        const el = n.nodeType === 1 && (n.matches('.toast .alert-error') ? n : n.querySelector('.toast .alert-error'))
        if (el) window.__toasts.push(el.textContent.trim())
      }
    }).observe(document, { childList: true, subtree: true })
  })

  const page = await context.newPage()
  await page.goto(`${url}/login`)
  await page.fill('input[type="email"]', person.email)
  await page.fill('input[type="password"]', DEMO_PASSWORD)
  await page.click('button[type="submit"]')
  await page.waitForURL(`${url}/`, { timeout: 15000 })
  await page.close()
  return context
}

/** A tab, and the list of what goes wrong in it. */
async function openTab(context, url) {
  const page = await context.newPage()
  const problems = []
  page.on('pageerror', e => problems.push(`exception: ${e.message}`))
  page.on('console', m => { if (m.type() === 'error') problems.push(`console: ${m.text()}`) })
  page.on('response', r => {
    if (r.status() >= 400) problems.push(`HTTP ${r.status()}: ${r.request().method()} ${decodeURIComponent(r.url().replace(url, ''))}`)
  })
  return { page, problems }
}

/** Wait until the screen stops loading. False if it never does. */
async function settle(page) {
  await page.waitForLoadState('networkidle', { timeout: 10000 }).catch(() => {})
  return page.waitForFunction(() =>
    document.querySelector('#app')?.textContent.trim() &&
    ![...document.querySelectorAll('.loading')].some(e => e.offsetParent) &&
    ![...document.querySelectorAll('h3')].some(e => e.textContent === 'Not connected to NATS'),
  null, { timeout: 10000 }).then(() => true, () => false)
}

async function check(browser, url, person, all) {
  const context = await openAs(browser, url, person)
  const screens = person.operator ? all.filter(s => s.operatorOnly) : all
  const queue = [...screens]
  let reached = 0
  const tab = async () => {
    const { page, problems } = await openTab(context, url)
    for (let s; (s = queue.shift());) {
      problems.length = 0
      await page.goto(url + s.path)
      const loaded = await settle(page)
      const found = [...problems, ...(await page.evaluate(() => window.__toasts)).map(t => `toast: ${t}`)]
      if (!loaded) found.push('still loading, or not connected to NATS, after 10 s')
      const at = new URL(page.url()).pathname
      if (at === s.path) reached++
      else if (person.all && (!s.operatorOnly || person.operator)) found.push(`redirected to ${at}`)
      if (found.length) fail(`${person.role} ${s.path}\n${[...new Set(found)].map(p => `          ${p.slice(0, 400)}`).join('\n')}`)
    }
  }
  await Promise.all(Array.from({ length: person.tabs ?? 1 }, tab))
  if (!process.env.ONLY && reached < person.min) fail(`${person.role} reached only ${reached} screens, expected at least ${person.min}`)
  console.log(`  ${person.role}: ${reached} of ${screens.length} screens${reached < screens.length ? ', the rest redirect' : ''}`)
  await context.close()
}

try {
  const server = await startPlatform()
  const token = await addFixtures(server)
  const browser = await launch()
  cleanup.push(() => browser.close())

  // The router knows every screen. Read it from the running console.
  const page = await browser.newPage()
  await page.goto(`${server.url}/login`)
  // The page can finish loading before the app is mounted.
  await page.waitForFunction(() => document.querySelector('#app')?.__vue_app__)
  const routes = await page.evaluate(() => document.querySelector('#app').__vue_app__.config.globalProperties.$router.getRoutes()
    .filter(r => r.components && !r.redirect && r.meta.requiresAuth !== false && r.meta.title)
    .map(r => ({ path: r.path, operatorOnly: !!r.meta.requiresOperator })))
  await page.close()
  if (routes.length < 50) throw new Error(`found only ${routes.length} screens in the router`)

  const operator = (await signIn(server.url, 'users', PEOPLE[1].email, DEMO_PASSWORD)).token
  const screens = []
  for (const r of routes) {
    if (process.env.ONLY && !r.path.includes(process.env.ONLY)) continue
    screens.push({ ...r, path: await fill(server.url, r.operatorOnly ? operator : token, r.path) })
  }
  console.log(`=== ${screens.length} screens, as ${PEOPLE.length} roles ===`)
  const started = Date.now()
  await Promise.all(PEOPLE.map(p => check(browser, server.url, p, screens)))
  console.log(`  ${Math.round((Date.now() - started) / 1000)} s`)
} catch (err) {
  fail(err.stack)
  try { console.log(readFileSync(join(work, 'server.log'), 'utf8').split('\n').slice(-20).join('\n')) } catch { /* not started */ }
}

for (const stop of cleanup.reverse()) await Promise.resolve(stop()).catch(() => {})
if (process.env.KEEP) console.log(`kept: ${work}`)
else rmSync(work, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 })
console.log(failures ? `\n${failures} failed` : '\nOK: every screen loads for every role')
process.exit(failures ? 1 : 0)
