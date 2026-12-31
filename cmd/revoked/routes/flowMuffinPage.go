package routes

// muffinPageScript is GET /muffin: it connects the account in Muffin. Like the
// vault page it runs on a web session, which cannot change the account.
const muffinPageScript = `
var connected = null;
var code = null;

async function muffin(method, use) {
  fail('');
  try { use(await api(method, '/api/web/muffin')); }
  catch (e) {
    if (e && e.status === 401) { location.reload(); return; }
    fail((e && e.message) || t('err.generic'));
  }
  redraw();
}
function load() { return muffin('GET', function (r) { connected = r.connected; }); }
function connect() {
  return muffin('POST', function (r) { code = r; location.assign(r.link); });
}
function disconnect() { return muffin('DELETE', function () { connected = false; }); }

redraw = function () {
  var flow = $('flow');
  flow.textContent = '';
  if (!session) { heading(t('m.title'), t('m.lead')); return; }
  if (code) {
    heading(t('m.title'), t('m.codeLead'));
    flow.appendChild(summaryList([{ label: t('m.code'), value: code.code }]));
    var go = button('big', t('m.go'), function () { location.assign(code.link); });
    flow.appendChild(go);
  } else if (connected === null) {
    heading(t('m.title'), t('m.lead'));
    if (!$('error').hidden) flow.appendChild(button('big', t('m.retry'), load));
  } else if (connected) {
    heading(t('m.connected'), t('m.connectedLead'));
    var off = button('big', t('m.off'), function () { if (confirm(t('m.offAsk'))) stop(); });
    var stop = busyWhile(off, disconnect);
    flow.appendChild(off);
  } else {
    heading(t('m.title'), t('m.lead'));
    flow.appendChild(summaryList([
      { label: t('m.gives'), value: t('m.givesWhat') },
      { label: t('m.never'), value: t('m.neverWhat') }
    ]));
    var on = button('big', t('m.connect'), function () { start(); });
    var start = busyWhile(on, connect);
    flow.appendChild(on);
  }
  flow.appendChild(signedInLine());
};

show($('app-way'), false);
redraw();
startSignIn('', async function () { redraw(); await load(); });
`
