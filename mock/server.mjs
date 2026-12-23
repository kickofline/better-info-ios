// node mock/server.mjs (optional PORT). POST JSON to /__mock:
// {"latencyMs":150,"fail":"500"} or fail "login", "garbage", "submit-timeout"
// (accept the hours, then drop the connection), "submit-lost" (the same, and INFO stays down after), "login-500" (sign-in crashes), "check" (browser check), "login-elsewhere"
// (the sign-in form points at another origin). Clear with {"latencyMs":0,"fail":""}.
// {"expireAfterForm":true} expires one session upon serving its next hours form.
// {"expire":true} expires all sessions. {"reset":true} restores data and counters.
// {"dining":"linked"} (default: stu.exposed already has this student's guest login), "guest" (setup is needed), "ended" (last semester's numbers), "none" (no plan),
// "arrived" (the guest invite came in), "busy" or "disconnected".
// {"posted":2} puts final grades on the first two classes. {"employed":false} is a student without a work-study job.
// {"changed":"stusched"} drops the first columns from that page, as if INFO had changed it. "" puts it back.
// GET /__mock returns counters without logging credentials or request bodies.
import http from 'node:http'
import { readFileSync, readdirSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import { setTimeout as delay } from 'node:timers/promises'

const dir = new URL('../InfoKit/Tests/InfoKitTests/Fixtures/', import.meta.url)
const fixtures = new Map(readdirSync(dir).filter(f => f.endsWith('.html')).map(f =>
  [f.slice(0, -5).toLowerCase(), readFileSync(new URL(f, dir), 'utf8')
    .replace(/<script\b[^>]*src=[^>]*>[\s\S]*?<\/script>|<link\b[^>]*>|<iframe\b[^>]*>[\s\S]*?<\/iframe>/gi, '')
    .replace(/\s+src\s*=\s*["'][^"']*["']/gi, '')]))

const sessions = new Map()
let dining, devices, posted, employed, latencyMs, fail, changed, reports, expireAfterForm, counts, entries, nextID
function reset() {
  sessions.clear()
  expireAfterForm = false
  latencyMs = 0
  dining = 'linked'
  posted = 0
  employed = true
  devices = new Set()
  fail = ''
  changed = ''
  reports = []
  counts = { logins: 0, submissions: 0, coursePages: 0, landings: 0 }
  entries = Array.from({length: 45}, (_, i) => ({
    id: 45-i, date: date(-2*i-1), hours: 1 + i%5 / 4,
    student: i < 3 ? '' : date(-2*i), supervisor: i < 6 ? '' : date(-2*i+2),
    paid: i < 10 ? '' : date(-7 - 14*Math.floor((i-10)/7))
  }))
  nextID = 46
}

function date(offset = 0) {
  const d = new Date()
  d.setDate(d.getDate() + offset)
  return d.toLocaleDateString('en-US', {month:'2-digit', day:'2-digit', year:'numeric'})
}

function login(error = '') {
  const action = fail === 'login-elsewhere' ? 'http://localhost:1/info/p3/P3LogIn.php' : 'P3LogIn.php'
  return `<!doctype html><title>Login - Info</title><div class="error">${error}</div>
    <form action="${action}" method="post">
    <input type="hidden" name="task" value="LOGIN"><input type="hidden" name="toprg" value="P4LMENU.php">
    <input type="hidden" name="pp" value=""><input name="USERID"><input name="PASSWD" type="password">
    <input type="submit" value="Sign in"></form>`
}

// Stands in for stu.exposed. The real one checks an App Attest statement, which simulators can't make.
function stuExposed(req, res, route, body) {
  const send = (status, value) => res.writeHead(status, {'Content-Type': 'application/json'}).end(JSON.stringify(value))
  const token = req.headers.authorization?.slice(7), email = 'k3m9x2p7q4w8t5r6n1vb@stu.exposed'
  if (route === 'reports') { reports.push(body); return res.writeHead(204).end() }
  if (route === 'challenge') return send(200, {challenge: 'mock-challenge'})
  if (req.method === 'DELETE') { devices.delete(token); return send(200, {}) }
  if (req.method === 'POST') {
    if (route === 'connect') {
      const claim = JSON.parse(body.client_data)
      if (body.attestation !== 'debug' || claim.challenge !== 'mock-challenge' || !claim.username) return send(403, {})
    }
    const made = randomUUID()
    devices.add(made)
    return send(201, {token: made, guest_email: dining === 'guest' || route === 'devices' ? email : null})
  }
  if (!devices.has(token)) return send(401, {})
  if (dining === 'guest') return send(200, {status: 'waiting', error: null, updated: null, guest_email: email, dining: null})
  const day = (n, time) => { const d = new Date(); d.setDate(d.getDate() - n); return `${d.toLocaleDateString('en-CA')}T${time}` }
  const ended = dining === 'ended'
  if (dining === 'none') return send(200, {status: 'ready', error: null, updated: Date.now() / 1000 - 60, guest_email: null, dining: {flex: null, meals: [], recent: [], semester: 'Fall 2026', ended: true}})
  send(200, {
    status: dining === 'busy' ? 'error' : dining === 'disconnected' ? 'disconnected' : 'ready',
    error: dining === 'busy' ? 'busy' : dining === 'disconnected' ? 'login_failed' : null,
    updated: ended ? Date.parse('2026-11-24T18:00:00Z') / 1000 : Date.now() / 1000 - 60, guest_email: null,
    dining: {
      flex: {balance: 212.4, started_with: 400, spent: 187.6, end: 'May 7', days_left: 135, per_week: 11, pace_per_week: 18, projected_left: null, runs_out: 'Mar 16', ran_out: null, week_budget: 18, week_spent: 10.7,
        ...ended && {balance: 23.15, spent: 376.85, end: null, days_left: null, per_week: null, pace_per_week: null, runs_out: null, week_budget: null, week_spent: null}},
      semester: ended ? 'Fall 2026' : 'Spring 2027', ended,
      meals: ended ? [] : [{name: 'Any 10 Meal Plan', left: 6, weekly: true}],
      recent: [
        {at: day(0, '08:12'), place: "Dr. Jack's", amount: 6.45, items: ['Latte', 'Blueberry muffin']},
        {at: day(0, '07:40'), place: 'the Caf', amount: null, items: []},
        {at: day(1, '12:20'), place: 'Chick-fil-A', amount: 9.87, items: ['Spicy sandwich', 'Waffle fries']},
        {at: day(1, '18:05'), place: 'the Caf', amount: null, items: []},
        {at: day(3, '21:30'), place: 'Tiger Express', amount: 4.25, items: ['Energy drink']}
      ]
    }
  })
}

async function handle(req, res) {
  const url = new URL(req.url, 'http://127.0.0.1')
  let route = url.pathname.split('/').pop().toLowerCase()
  let raw = ''
  for await (const chunk of req) raw += chunk
  const post = req.method === 'POST'
  const p = Object.fromEntries(post ? new URLSearchParams(raw) : url.searchParams)
  res.setHeader('Cache-Control', 'no-store')
  res.setHeader('Content-Security-Policy', "default-src 'none'; connect-src 'self'; form-action 'self'; base-uri 'none'")
  res.setHeader('X-DNS-Prefetch-Control', 'off')
  if (route === '__mock') {
    const c = post ? JSON.parse(raw) : {}
    if (c.reset) reset()
    if (c.expire) sessions.clear()
    expireAfterForm = c.expireAfterForm ?? expireAfterForm
    latencyMs = c.latencyMs ?? latencyMs
    fail = c.fail ?? fail
    changed = c.changed ?? changed
    dining = c.dining ?? dining
    posted = c.posted ?? posted
    employed = c.employed ?? employed
    res.setHeader('Content-Type', 'application/json')
    return res.end(JSON.stringify({...counts, reports}))
  }
  if (url.pathname.startsWith('/api/app/')) return stuExposed(req, res, route, post && raw ? JSON.parse(raw) : {})
  res.setHeader('Content-Type', 'text/html; charset=utf-8')
  if (latencyMs) await delay(latencyMs)
  // Stands in for Flex Bucks' guest page, already signed in.
  if (route === 'guestaccess.php') return res.end(`<!doctype html><meta name="viewport" content="width=device-width"><title>Friend/Relative Access</title>
    <h1>Friend/Relative Access</h1>${p.add ? '<form><p><label>Name <input name="gname"></label><p><label>Email address <input name="gemail"></label><p><button>ADD</button></form>' : '<a href="guestaccess.php?add=1">ADD</a>'}`)
  // Stands in for the browser check: requests are refused, and the page reloads itself until it clears.
  if (fail === 'check') {
    return res.writeHead(403, {'cf-mitigated':'challenge'}).end('<title>Just a moment...</title><meta http-equiv="refresh" content="1"><h1>Checking your connection</h1>')
  }
  if (fail === '500') return res.writeHead(500).end('Server error')
  if (fail === 'garbage') return res.end('<p>Unexpected page</p>')
  const id = req.headers.cookie?.match(/(?:^|;\s*)PHPSESSID=([^;]+)/)?.[1]
  const session = sessions.get(id)
  if (route === 'landingpage.php') counts.landings++
  if (post && route === 'p3login.php') {
    sessions.delete(id)
    if (!p.task && !p.USERID) {
      res.setHeader('Set-Cookie', 'PHPSESSID=; Path=/; Max-Age=0')
      return res.end(login())
    }
    counts.logins++
    if (fail === 'login-500') return res.writeHead(500).end('<title>Error</title>Server error')
    if (fail === 'login' || p.USERID !== 'student' || p.PASSWD !== 'tiger')
      return res.end(login('Incorrect username or password.'))
    const key = randomUUID()
    sessions.set(key, {semester:'727', program:'RES'})
    return res.writeHead(302, {'Set-Cookie':`PHPSESSID=${key}; Path=/; HttpOnly; SameSite=Lax`, Location:'P4LMENU.php'}).end()
  }
  if (session && changed && route.startsWith(changed)) return res.end(fixtures.get(route).replace(/<td\b[^>]*>\s*(&nbsp;)?\s*<\/td>/g, '').replace(/(<tr[^>]*>)\s*<td\b[\s\S]*?<\/td>\s*<td\b[\s\S]*?<\/td>/g, '$1'))
  const submit = route === 'ws_stuhours.php' && post && p.task === 'endmanage'
  if (submit) counts.submissions++
  if (!session || fail === 'login') {
    switch (route) {
      case '':
      case 'index.php':
      case 'landingpage.php': return res.end(login())
      case 'p4lmenu.php': return res.writeHead(302, {Location:'landingpage.php'}).end()
      case 'classsched.php': return res.writeHead(302, {Location:'PublicIFrame.php?ProgName=CLASSSCHED.php'}).end()
      case 'publiciframe.php': return res.end('<!doctype html><title>Ouachita Baptist University</title>')
      default: return res.end('<script type="text/javascript">\n window.open("/info/p3/index.php", "_top");\n</script>')
    }
  }
  const page = Math.max(1, parseInt(p.page, 10) || 1)
  if (route.startsWith('ws_stuh') && !employed) return res.end('<h1>Work Study</h1><p>You have no work study assignment.</p>')
  if (route === 'ws_stuhrssummary.php') return res.end(summary())
  if (route === 'ws_stuhours.php') {
    if (expireAfterForm && p.task === 'beginmanage') {
      sessions.delete(id)
      expireAfterForm = false
    }
    const html = workStudy(p, page, submit)
    if (submit && fail === 'submit-timeout') return res.destroy()
    if (submit && fail === 'submit-lost') { fail = '500'; return res.destroy() }
    return res.end(html)
  }
  if (route === 'classsched.php') {
    counts.coursePages++
    return res.end(courses(session, page, post && p.task === 'filter' ? p : {}))
  }
  if (route === 'stusched.php') {
    const now = new Date(), fall = now.getMonth() >= 6, year = now.getFullYear()
    return res.end(fixtures.get(route)
      .replace(/Fall 2026|Spring 2027|Fall Semester|Spring Semester/g, s => {
        const first = s.startsWith('Fall')
        const season = first === fall ? 'Fall' : 'Spring'
        return season + ' ' + (s.endsWith('Semester') ? 'Semester' : year + Number(!first && fall))
      })
      .replace('08/25/2026 - 12/17/2026', `${date(-56)} - ${date(55)}`)
      .replace('01/12/2027 - 05/07/2027', `${date(70)} - ${date(181)}`))
  }
  if (route === 'jobboard.php' && page > 1) {
    return res.end(fixtures.get(route).replace('if (50 == 50)', 'if (17 == 50)').replaceAll('Baptist Church', 'Community Church'))
  }
  if (route === 'grades.php') {
    let row = 0
    return res.end(fixtures.get(route).replace('12/22/2026', date(-1)).replace(/<tr\b(?:(?!<tr\b)[\s\S])*?<\/tr>/g, tr => {
      const cells = tr.match(/<td\b[\s\S]*?<\/td>/g) ?? []
      if (cells.length !== 7 || cells[1].includes('CHAP') || ++row > posted) return tr
      return tr.replace(cells[5], '<td>A</td>')
    }))
  }
  if (!route) route = 'p4lmenu.php'
  if (route === 'dplan.php') route = p.SMTRCK === '20261012145524099001' ? 'dplan_secondary.php' : 'dplan_primary.php'
  if (!fixtures.has(route)) return res.writeHead(404).end('Missing fixture')
  res.end(fixtures.get(route))
}

reset()
http.createServer((req,res) => handle(req,res).catch(() => res.writeHead(400).end()))
  .listen(Number(process.env.PORT || 4173), '127.0.0.1')

function escape(value = '') {
  return String(value).replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;')
}

function withTotals(html) {
  const sum = paid => entries.reduce((n,e) => n + (Boolean(e.paid) === paid ? e.hours : 0),0)
  const paid = sum(true), unpaid = sum(false), available = 1000/11-paid
  return html
    .replace('39.42',paid.toFixed(2)).replace('51.49',available.toFixed(2))
    .replace('433.62',(paid*11).toFixed(2)).replace('566.38',(available*11).toFixed(2))
    .replace('15.27',unpaid.toFixed(2)).replace('36.22',(available-unpaid).toFixed(2))
}

function summary() {
  const groups = new Map()
  for (const row of entries) {
    const key = row.paid || 'Unpaid Hours'
    groups.set(key, (groups.get(key) ?? 0) + row.hours)
  }
  const rows = Array.from(groups, ([label, hours]) =>
    `<tr><td>${label}</td><td>${hours.toFixed(2)}</td></tr>`).join('')
  return withTotals(fixtures.get('ws_stuhrssummary.php'))
    .replace(/<tr class="altcol1">[\s\S]*?<\/table>/, rows+'</table>')
}

function workStudy(p, page, submit) {
  const row = entries.find(e => e.id === Number(p.rrn))
  const mode = ['Add','Change','Delete'].find(m => m === p.mode)
  const hours = Number(p.SPHRS)
  let error = ''
  if (submit) {
    if (!mode || (mode !== 'Add' && (!row || row.student))) error = 'This entry cannot be changed.'
    else if (mode === 'Delete') entries.splice(entries.indexOf(row), 1)
    else if (!(hours > 0 && hours <= 25)) error = 'Enter more than 0 and at most 25 hours.'
    else if (!/^\d{2}\/\d{2}\/\d{4}$/.test(p.SPDATE) ||
      new Date(p.SPDATE).toLocaleDateString('en-US',{month:'2-digit',day:'2-digit',year:'numeric'}) !== p.SPDATE)
      error = 'Enter a valid date.'
    else if (Date.parse(p.SPDATE) > Date.parse(date())) error = 'The date cannot be in the future.'
    else {
      const entry = {date:p.SPDATE, hours}
      if (mode === 'Add') entries.push({...entry,id:nextID++, student:'', supervisor:'', paid:''})
      else Object.assign(row, entry)
    }
  }
  let form = ''
  if (mode && (p.task === 'beginmanage' || error)) {
    const hidden = {task:'endmanage', rrn:row?.id ?? 0, oldSPSUP:'12', oldSPID:'99001',
      oldSPDATE:row?.date ?? '', SPID:'99001', SPSUP:'12', SPSTSIGN:'', SPFSIGN:'', SPEMAIL:'staff@example.edu'}
    form = `<div class="error">${error}</div><form id="changeform" action="WS_StuHours.php" method="post">
      ${Object.entries(hidden).map(([k,v]) => `<input type="hidden" name="${k}" value="${v}">`).join('')}
      <input name="SPDATE" value="${escape(p.SPDATE ?? row?.date)}"><input name="SPHRS" value="${escape(p.SPHRS ?? row?.hours)}">
      <input type="submit" name="mode" value="${mode}"></form>`
  }
  entries.sort((a,b) => Date.parse(b.date)-Date.parse(a.date) || b.id-a.id)
  const visible = entries.slice((page-1)*30,page*30)
  const rows = visible.map(e => {
    const actions = e.student ? '<svg aria-label="Locked"><title>Locked</title><path d="M2 6h8v6H2z"/></svg>' :
      ['Change','Delete'].map(m => `<a href="WS_StuHours.php?task=beginmanage&mode=${m}&rrn=${e.id}"><img title="${m === 'Change' ? 'Edit' : m}"></a>`).join('')
    return `<tr><td class="actions">${actions}</td><td>${e.date}</td><td>${e.hours.toFixed(2)}</td>
      <td>${e.student}</td><td>${e.supervisor}</td><td>${e.paid}</td></tr>`
  }).join('')
  return withTotals(fixtures.get('ws_stuhours.php'))
    .replace(/<tr class="altcol1">[\s\S]*?<\/table>/, rows+'</table>')
    .replace('if (0 > 0)',`if (${page-1} > 0)`).replace('?page=0',`?page=${page-1}`)
    .replace('if (22 == 30)',`if (${visible.length} == 30)`).replace(/(nextlink.*?\?)page=2/, `$1page=${page+1}`)
    .replace('<div id="contents">', () => '<div id="contents">'+form)
}

const departments = [
  ['CSCI','Computer Science','Natural Sciences','Data Structures','Operating Systems','Software Engineering','Computer Graphics','Mobile Development'],
  ['MATH','Mathematics','Natural Sciences','College Algebra','Calculus I','Linear Algebra','Discrete Mathematics','Statistics'],
  ['BIOL','Biology','Natural Sciences','Genetics','Ecology','Cell Biology','Botany','Human Anatomy'],
  ['CHEM','Chemistry','Natural Sciences','General Chemistry','Organic Chemistry','Biochemistry','Chemical Analysis','Physical Chemistry'],
  ['ACCT','Accounting','Business','Financial Accounting','Cost Accounting','Taxation','Auditing','Managerial Accounting'],
  ['ECON','Economics','Business','Microeconomics','Macroeconomics','Econometrics','International Trade','Public Finance'],
  ['ENGL','English','Humanities','Composition','American Literature','Creative Writing','Poetry','Shakespeare'],
  ['HIST','History','Humanities','World History','Ancient Rome','Modern Europe','American History','Arkansas History'],
  ['ART','Visual Arts','Fine Arts','Drawing','Printmaking','Photography','Ceramics','Graphic Design'],
  ['MUS','Music','Fine Arts','Music Theory','Voice','Piano','Orchestration','Music History']
]
const semesters = {'727':'Winter 2027','227':'Spring 2027'}
const programs = {RES:'OBU Residential Campus', ONL:'Ouachita Online', '':'All programs'}
function select(name, values, selected) {
  return `<select name="${name}">${Object.entries(values).map(([k,v]) =>
    `<option value="${k}"${k === selected ? ' selected' : ''}>${v}</option>`).join('')}</select>`
}

function courses(s,page,p) {
  if (Object.hasOwn(semesters,p.SEM_filt)) s.semester = p.SEM_filt
  if (Object.hasOwn(programs,p.MLLOC_filt)) s.program = p.MLLOC_filt
  const winter = s.semester === '727'
  const count = winter ? 12 : 360
  const pages = Math.ceil(count/105)
  let html = `<form class="cf-panel" action="CLASSSCHED.php" method="POST">
    <input type="hidden" name="task" value="filter">
    ${select('SEM_filt',semesters,s.semester)}${select('MLLOC_filt',programs,s.program)}</form>
    <div class="pagination"><span class="pg-info">Page ${page} of ${pages}</span>
    ${Array.from({length:pages},(_,i)=>`<a href="CLASSSCHED.php?fromfile=&amp;page=${i+1}">${i+1}</a>`).join('')}</div>
    <div class="cs-list text-xs">`
  let last
  for (let i=(page-1)*105; i<Math.min(count,page*105); i++) {
    const [dept,name,school,...titles] = departments[Math.floor(i/(winter ? 2 : 36))]
    if (dept !== last) html += `<div class="cs-school"><span class="cs-school-name">School of ${school}</span></div><div class="cs-dept">${name}</div>`
    last = dept
    const n = i%36%5
    const seats = [24,23,0,8,17,22,10][i%7]
    const [slot,days,time] = s.program === 'ONL' ? ['','Online','TBA'] :
      [['A','MWF','8:00 - 8:50'],['B','TTH','8:30 - 9:45'],['E','MWF','10:00 - 10:50'],
       ['F','TTH','11:00 - 12:15'],['G','MWF','1:00 - 1:50'],['','TBA','TBA']][i%6]
    html += `<div class="cs-row"><div class="cs-actions"></div><div>${i+1}</div><div>${dept}</div>
      <div>${1003+n*510}.0</div><div class="cs-title">${titles[n]}</div><div class="cs-num">24</div>
      <div class="cs-seats" title="${seats} of 24 seats filled"><span class="cs-seat-count">${seats}</span></div>
      <div class="cs-num">${seats===24 ? 2 : ''}</div><div>${slot}</div><div>${winter?'Winter':'Spring'} Semester</div>
      <div>${days}</div><div class="cs-nowrap">${time}</div><div>${slot?'LH'+(201+i%13):'TBA'}</div>
      <div>${['Reed, Avery','Lee, Morgan','Gray, Sam','Bell, Jordan','Rivera, Alex'][Math.floor(i/3)%5]}</div></div>`
    if (i%11 === 0) html += '<div class="cs-note">Instructor permission required.</div>'
  }
  return html+'</div>'
}
