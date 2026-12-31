package routes

// vaultPageScript is GET /vault: the person's own entries, to read, and to give
// a new value one at a time. It runs on a web session (BindWebSession), so
// nothing on this page can change the account, whatever its script does, and
// each new value takes the passkey. Hidden values are not on the page until
// the passkey approves showing one.
const vaultPageScript = `
var vault = null;
var shown = {};
// The entry being changed: its id and the field, which keeps what was typed.
var editing = null;
var locked = false;
var lockAt = 0;

function lock() {
  if (locked) return;
  locked = true;
  session = null;
  vault = null;
  shown = {};
  editing = null;
  fail('');
  redraw();
}
// Timers stop while a phone sleeps or the tab is in the background.
function lockWhenDue() { if (lockAt && Date.now() >= lockAt) lock(); }
document.addEventListener('visibilitychange', lockWhenDue);
window.addEventListener('focus', lockWhenDue);
// A page kept for the back button would still show the entries.
window.addEventListener('pagehide', function () { if (session) lock(); });

function problem(e) {
  if (e && e.status === 401) { lock(); return; }
  if (e && e.name === 'NotAllowedError') return;
  fail((e && e.message) || t('err.generic'));
}

function display(type, value) {
  if (value === '' || value === undefined || value === null) return t('v.noValue');
  if (type === 'boolean') return t(String(value) === 'true' || String(value) === '1' ? 'v.yes' : 'v.no');
  if (type === 'datetime') {
    var d = new Date(String(value).replace(' ', 'T'));
    if (!isNaN(d.getTime())) return d.toLocaleString(lang === 'de' ? 'de-DE' : 'en-GB', { dateStyle: 'medium', timeStyle: 'short' });
  }
  return String(value);
}
function sizeOf(bytes) {
  if (!bytes) return '';
  var units = ['B', 'KB', 'MB', 'GB'], n = bytes, i = 0;
  while (n >= 1000 && i < units.length - 1) { n /= 1000; i++; }
  return n.toLocaleString(lang === 'de' ? 'de-DE' : 'en-GB', { maximumFractionDigits: i ? 1 : 0 }) + ' ' + units[i];
}
function link(value) {
  try {
    var u = new URL(value);
    if (u.protocol !== 'https:' && u.protocol !== 'http:') return null;
  } catch (e) { return null; }
  var a = el('a', 'summary-v', value);
  a.href = value;
  a.target = '_blank';
  a.rel = 'noopener noreferrer';
  return a;
}
function rowAction(r, key, work) {
  var b = el('button', 'text-btn', t(key));
  b.type = 'button';
  b.setAttribute('aria-label', t(key) + ': ' + labelOf(r, r.key));
  b.addEventListener('click', async function () {
    if (b.disabled) return;
    b.disabled = true;
    fail('');
    try { await work(); } catch (e) { problem(e); } finally { b.disabled = false; }
  });
  return b;
}
async function approvalFor(r) {
  return r.state === 'hidden' ? await passkeyApprove('reveal', r.id) : '';
}
async function reveal(r) {
  var approval = await approvalFor(r);
  var out = await api('POST', '/api/web/vault/' + encodeURIComponent(r.id) + '/value', { approval: approval });
  if (locked) return;
  shown[r.id] = out;
  redraw();
}
async function edit(r) {
  if (r.state === 'hidden' && !shown[r.id]) await reveal(r);
  if (locked) return;
  var input = el('textarea');
  input.rows = 1;
  input.setAttribute('aria-label', labelOf(r, r.key));
  var value = shown[r.id] ? shown[r.id].value : r.value;
  input.value = value === '-' ? '' : value || '';
  editing = { id: r.id, input: input };
  redraw();
  input.focus();
}
async function save(r) {
  var value = editing.input.value.trim();
  if (!value) { editing.input.focus(); throw new Error(t('v.needValue')); }
  var approval = await passkeyApprove('change', r.id);
  if (locked) return;
  await api('POST', '/api/web/vault/' + encodeURIComponent(r.id) + '/change', { approval: approval, value: value });
  editing = null;
  delete shown[r.id];
  // Other entries may read their value from this one.
  vault = await api('GET', '/api/web/vault');
  if (locked) return;
  redraw();
}
async function download(r) {
  var approval = await approvalFor(r);
  if (locked) return;
  var res = await fetch('/api/web/vault/' + encodeURIComponent(r.id) + '/file', {
    method: 'POST',
    headers: { Authorization: session.token, 'Content-Type': 'application/json' },
    body: JSON.stringify({ approval: approval })
  });
  if (!res.ok) {
    var data = await res.json().catch(function () { return {}; });
    var err = new Error(serverMessage(data));
    err.status = res.status;
    throw err;
  }
  var name = /filename\*=UTF-8''([^;]+)/.exec(res.headers.get('Content-Disposition') || '');
  var url = URL.createObjectURL(await res.blob());
  var a = el('a');
  a.href = url;
  a.download = name ? decodeURIComponent(name[1]) : 'file';
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(function () { URL.revokeObjectURL(url); }, 60000);
}

function vaultRow(r) {
  var row = el('div', 'asked-row');
  var text = el('span', 'locked-t');
  text.appendChild(el('span', 'entry-reason', labelOf(r, r.key)));
  var open = shown[r.id];
  function note(key, icon) {
    var n = el('span', 'summary-v muted state');
    if (icon) n.appendChild(svg(icon, 14));
    n.appendChild(el('span', '', t(key)));
    text.appendChild(n);
  }
  if (r.state === 'gone') note('v.gone');
  else if (r.state === 'encrypted') note('v.encrypted', 'lock');
  else if (r.type === 'file') {
    if (r.state === 'hidden') note('v.hidden');
    else text.appendChild(el('span', 'summary-v', r.filename || t('v.noValue')));
    if (r.size) text.appendChild(el('span', 'entry-reason', sizeOf(r.size)));
  } else if (r.state === 'hidden' && !open) note('v.hidden');
  else if (editing && editing.id === r.id) text.appendChild(editing.input);
  else {
    var value = open ? open.value : r.value;
    text.appendChild((r.type === 'url' && link(value)) || el('span', 'summary-v' + (value ? '' : ' muted'), display(r.type, value)));
  }
  row.appendChild(text);
  if (r.state === 'gone' || r.state === 'encrypted') return row;
  if (editing && editing.id === r.id) {
    row.appendChild(rowAction(r, 'v.save', function () { return save(r); }));
    row.appendChild(rowAction(r, 'v.cancel', function () { editing = null; fail(''); redraw(); }));
    return row;
  }
  if (r.type === 'file') {
    if (r.hasFile) row.appendChild(rowAction(r, 'v.download', function () { return download(r); }));
  } else if (open) {
    row.appendChild(rowAction(r, 'v.hide', function () { delete shown[r.id]; redraw(); }));
  } else if (r.state === 'hidden') {
    row.appendChild(rowAction(r, 'v.show', function () { return reveal(r); }));
  }
  if (r.type !== 'file') row.appendChild(rowAction(r, 'v.change', function () { return edit(r); }));
  return row;
}
function vaultGroup(name, rows) {
  var box = el('div', 'asked');
  var head = el('div', 'asked-h');
  head.appendChild(el('h2', 'section-t', name));
  box.appendChild(head);
  if (!rows.length) box.appendChild(el('p', 'asked-row entry-reason', t('v.empty')));
  rows.forEach(function (r) { box.appendChild(vaultRow(r)); });
  return box;
}

redraw = function () {
  var flow = $('flow');
  flow.textContent = '';
  if (locked) {
    heading(t('v.locked'), t('v.lockedLead'));
    flow.appendChild(button('big', t('v.unlock'), function () { location.reload(); }));
    return;
  }
  if (!session || !vault) { heading(t('v.title'), t('v.lead')); return; }
  var byLabel = function (a, b) { return labelOf(a, a.key).localeCompare(labelOf(b, b.key), lang); };
  if (!vault.records.length) {
    heading(t('v.none'), t('v.noneLead'));
  } else {
    heading(t('v.title'), vault.workspace ? t('v.in', vault.workspace) : '');
    var byId = {}, placed = {};
    vault.records.forEach(function (r) { byId[r.id] = r; });
    vault.sections.slice().sort(function (a, b) { return a.name.localeCompare(b.name, lang); }).forEach(function (s) {
      flow.appendChild(vaultGroup(s.name, s.records.map(function (id) { placed[id] = true; return byId[id]; })));
    });
    var rest = vault.records.filter(function (r) { return !placed[r.id]; }).sort(byLabel);
    if (rest.length) flow.appendChild(vaultGroup(vault.sections.length ? t('v.other') : t('v.title'), rest));
  }
  flow.appendChild(signedInLine());
  var get = el('a', 'text-btn', t('v.getApp'));
  get.href = '/app';
  flow.appendChild(get);
};

async function afterSignIn() {
  var lasts = (session.expiresIn || 900) * 1000;
  lockAt = Date.now() + lasts;
  setTimeout(lock, lasts);
  redraw();
  try { vault = await api('GET', '/api/web/vault'); } catch (e) { problem(e); }
  redraw();
}

show($('app-way'), false);
redraw();
startSignIn('', afterSignIn);
`
