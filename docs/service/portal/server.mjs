// BCWMS Servis — müşteri portalı ağ geçidi (örnek, yayımlanmadı).
//
// Müşteri kendisine verilen bağlantıyı açar:  GET /p/<token>
// Ağ geçidi Business Central'a servis hesabının belirteciyle bağlanır ve yalnız o token'ın
// müşterisine ait bilgiyi getirir. Business Central adresi ve belirteç tarayıcıya hiç gitmez.
//
// Bağımlılık yok: Node 18+ (yerleşik http ve fetch).
//
//   BC_BASE   …/api/dynops/warehouse/v2.0/companies(<şirket id>)/   (sondaki / dahil)
//   BC_TOKEN  Business Central erişim belirteci (Bearer)
//   SETUP_ID  serviceSetups kaydının id değeri
//   PORT      dinlenecek kapı (varsayılan 8787)
//
// Uçlar:
//   GET  /p/<token>               müşteri sayfası (servis kayıtları + yeni servis talebi formu)
//   GET  /api/<token>/orders      {"customerName":"","orders":[…]}
//   GET  /api/<token>/items       [{"no":"","description":"","serialNo":""}]
//   POST /api/<token>/requests    {"serviceItemNo","description","preferredDate","contactName","phoneNo"} → {"no":"SS…"}

import http from 'node:http';

const BC_BASE = (process.env.BC_BASE || '').replace(/\/?$/, '/');
const BC_TOKEN = process.env.BC_TOKEN || '';
const SETUP_ID = process.env.SETUP_ID || '';
const PORT = Number(process.env.PORT || 8787);

const TOKEN_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SETUP_RE = /^[0-9a-f-]{36}$/i;
const MAX_BODY = 8 * 1024;
// Business Central'ın bilinmeyen veya kapatılmış bağlantı için verdiği yanıtla aynı metin.
const INVALID_LINK = 'Portal bağlantısı geçersiz veya kapatılmış. Servis firmanızdan yeni bağlantı isteyin.';
const UNAVAILABLE = 'Şu anda işlem yapılamıyor. Lütfen biraz sonra yeniden deneyin.';

if (!/^https:\/\/.+\/companies\([0-9a-f-]{36}\)\/$/i.test(BC_BASE) || !BC_TOKEN || !SETUP_RE.test(SETUP_ID)) {
  console.error('BC_BASE (…/companies(<id>)/), BC_TOKEN ve SETUP_ID ortam değişkenleri gerekli.');
  process.exit(1);
}

class PortalError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

// ---- Business Central ----------------------------------------------------
async function bc(action, body) {
  let res;
  try {
    res = await fetch(`${BC_BASE}serviceSetups(${SETUP_ID})/Microsoft.NAV.${action}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${BC_TOKEN}`, 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(30000)
    });
  } catch {
    throw new PortalError(502, UNAVAILABLE);
  }
  const text = await res.text();
  let data = null;
  try { data = JSON.parse(text); } catch { /* yanıt JSON değil */ }
  if (res.ok && data && typeof data.value === 'string') {
    try { return JSON.parse(data.value); } catch { throw new PortalError(502, UNAVAILABLE); }
  }
  // Business Central'ın iş kuralı hataları (geçersiz bağlantı, geçmiş tarih…) müşteriye gösterilir;
  // yetki, bağlantı ve sunucu hataları gösterilmez.
  if (res.status === 400 && data && data.error && typeof data.error.message === 'string') {
    throw new PortalError(400, data.error.message.split('CorrelationId')[0].trim());
  }
  console.error(`Business Central ${action}: HTTP ${res.status}`);
  throw new PortalError(502, UNAVAILABLE);
}

const getOrders = (token) => bc('portalOrders', { token });
const getItems = (token) => bc('portalItems', { token });

function createRequest(token, input) {
  const text = (v, max) => String(v == null ? '' : v).trim().slice(0, max);
  const description = text(input.description, 1000);
  const preferredDate = text(input.preferredDate, 10);
  if (!description) { throw new PortalError(400, 'Lütfen sorunu kısaca yazın.'); }
  if (preferredDate && !/^\d{4}-\d{2}-\d{2}$/.test(preferredDate)) { throw new PortalError(400, 'Tercih edilen tarih geçersiz.'); }
  return bc('portalCreateRequest', {
    token,
    serviceItemNo: text(input.serviceItemNo, 20),
    description,
    preferredDate: preferredDate || '0001-01-01',
    contactName: text(input.contactName, 100),
    phoneNo: text(input.phoneNo, 30)
  });
}

// ---- küçük yardımcılar ---------------------------------------------------
const esc = (v) => String(v == null ? '' : v)
  .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');

function trDate(iso) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || '');
  return m ? `${m[3]}.${m[2]}.${m[1]}` : '';
}

function today() {
  // Türkiye saatiyle bugünün tarihi (form için en erken gün).
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Istanbul' }).format(new Date());
}

// Aynı adresten dakikada en çok 60 istek (bellekte; tek süreç için yeterli).
const hits = new Map();
function allowed(ip) {
  const now = Date.now();
  const entry = hits.get(ip);
  if (!entry || now - entry.start > 60000) { hits.set(ip, { start: now, count: 1 }); return true; }
  entry.count += 1;
  return entry.count <= 60;
}
setInterval(() => {
  const now = Date.now();
  for (const [ip, entry] of hits) { if (now - entry.start > 60000) { hits.delete(ip); } }
}, 60000).unref();

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > MAX_BODY) { reject(new PortalError(413, 'Gönderilen metin çok uzun.')); req.destroy(); return; }
      chunks.push(chunk);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', () => reject(new PortalError(400, UNAVAILABLE)));
  });
}

const SECURITY_HEADERS = {
  'Cache-Control': 'no-store',
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'X-Robots-Tag': 'noindex, nofollow',
  'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'"
};

function send(res, status, type, body, extra) {
  res.writeHead(status, { 'Content-Type': type, ...SECURITY_HEADERS, ...(extra || {}) });
  res.end(body);
}
const sendJson = (res, status, value) => send(res, status, 'application/json; charset=utf-8', JSON.stringify(value));
const sendHtml = (res, status, html) => send(res, status, 'text/html; charset=utf-8', html);

// ---- sayfa ---------------------------------------------------------------
const STYLE = `
*{box-sizing:border-box}
body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif;font-size:16px;line-height:1.45;color:#1d2433;background:#f4f5f7}
main{max-width:720px;margin:0 auto;padding:16px 16px 40px}
header{padding:20px 0 8px}
h1{margin:0;font-size:22px}
h2{margin:28px 0 10px;font-size:18px}
.sub{margin:4px 0 0;color:#5b6476}
.card{background:#fff;border:1px solid #e3e6eb;border-radius:12px;padding:14px 16px;margin-bottom:10px}
.row{display:flex;justify-content:space-between;align-items:flex-start;gap:10px}
.no{font-weight:700;color:#4b3bc7}
.desc{margin:6px 0 8px}
.meta{margin:0;color:#5b6476;font-size:14px}
.badge{flex:none;font-size:13px;font-weight:600;padding:3px 10px;border-radius:999px;background:#eef0f4;color:#3c4454;white-space:nowrap}
.badge.s-sahada{background:#eeebfd;color:#3f31b0}
.badge.s-beklemede{background:#fff1d6;color:#8a5600}
.badge.s-tamamlandi{background:#e3f4e8;color:#1f6b38}
.empty{color:#5b6476}
label{display:block;margin:14px 0 6px;font-weight:600;font-size:15px}
label small{font-weight:400;color:#5b6476}
input,select,textarea{width:100%;padding:12px;font:inherit;color:inherit;background:#fff;border:1px solid #cfd4dc;border-radius:10px}
textarea{min-height:110px;resize:vertical}
input:focus,select:focus,textarea:focus{outline:2px solid #5b4bdb;outline-offset:1px;border-color:#5b4bdb}
button{margin-top:18px;width:100%;padding:14px;font:inherit;font-weight:700;color:#fff;background:#5b4bdb;border:0;border-radius:10px;cursor:pointer}
button:hover{background:#4b3bc7}
.msg{padding:12px 14px;border-radius:10px;margin:14px 0}
.msg.ok{background:#e3f4e8;color:#1f6b38}
.msg.err{background:#fde7e8;color:#a4262c}
footer{margin-top:28px;color:#7b8494;font-size:13px;text-align:center}
`;

function layout(title, body) {
  return `<!doctype html>
<html lang="tr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>${esc(title)}</title>
<style>${STYLE}</style>
</head>
<body><main>${body}</main></body>
</html>`;
}

function statusClass(status) {
  const map = { Sahada: 's-sahada', Beklemede: 's-beklemede', 'Tamamlandı': 's-tamamlandi' };
  return map[status] || 's-bekliyor';
}

function orderCard(order) {
  const meta = [];
  if (order.orderDate) { meta.push(`Açılış: ${esc(trDate(order.orderDate))}`); }
  if (order.equipment) { meta.push(`Ekipman: ${esc(order.equipment)}`); }
  if (order.technician) { meta.push(`Teknisyen: ${esc(order.technician)}`); }
  return `<article class="card">
<div class="row"><span class="no">${esc(order.no)}</span><span class="badge ${statusClass(order.status)}">${esc(order.status)}</span></div>
<p class="desc">${esc(order.description || 'Servis kaydı')}</p>
<p class="meta">${meta.join(' · ')}</p>
</article>`;
}

// notice: { ok: yeni kayıt no } veya { error: hata metni }; form: hata sonrası müşterinin yazdıkları.
function page(token, data, items, notice, form) {
  const typed = form || {};
  const orders = Array.isArray(data.orders) ? data.orders : [];
  const options = (Array.isArray(items) ? items : []).map((item) =>
    `<option value="${esc(item.no)}"${item.no === typed.serviceItemNo ? ' selected' : ''}>${esc(item.description || item.no)}${item.serialNo ? ` (${esc(item.serialNo)})` : ''}</option>`).join('');
  let message = '';
  if (notice.ok) { message = `<div class="msg ok" role="status">Talebiniz alındı. Servis kayıt numaranız: <b>${esc(notice.ok)}</b></div>`; }
  if (notice.error) { message = `<div class="msg err" role="alert">${esc(notice.error)}</div>`; }
  return layout('Servis Portalı', `
<header>
<h1>Servis Portalı</h1>
<p class="sub">${esc(data.customerName || '')}</p>
</header>
${message}
<h2>Servis kayıtlarınız</h2>
${orders.length ? orders.map(orderCard).join('\n') : '<p class="empty">Henüz servis kaydınız yok.</p>'}
<h2 id="talep">Yeni servis talebi</h2>
<form class="card" method="post" action="/api/${esc(token)}/requests" accept-charset="utf-8">
<label for="item">Ekipman <small>(isteğe bağlı)</small></label>
<select id="item" name="serviceItemNo"><option value="">Seçiniz</option>${options}</select>
<label for="description">Sorun nedir?</label>
<textarea id="description" name="description" maxlength="1000" required placeholder="Örnek: Bant kayıyor, tamburdan ses geliyor.">${esc(typed.description || '')}</textarea>
<label for="date">Tercih ettiğiniz tarih <small>(isteğe bağlı)</small></label>
<input id="date" name="preferredDate" type="date" min="${today()}" value="${esc(typed.preferredDate || '')}">
<label for="contact">İlgili kişi</label>
<input id="contact" name="contactName" maxlength="100" autocomplete="name" value="${esc(typed.contactName || '')}">
<label for="phone">Telefon</label>
<input id="phone" name="phoneNo" type="tel" maxlength="30" autocomplete="tel" value="${esc(typed.phoneNo || '')}">
<button type="submit">Talebi gönder</button>
</form>
<footer>Bu sayfa size özeldir; bağlantıyı başkalarıyla paylaşmayın.</footer>`);
}

function errorPage(message) {
  return layout('Servis Portalı', `<header><h1>Servis Portalı</h1></header><div class="msg err" role="alert">${esc(message)}</div>`);
}

// ---- istekler ------------------------------------------------------------
async function handle(req, res) {
  const url = new URL(req.url, 'http://localhost');
  const ip = req.socket.remoteAddress || '';
  if (!allowed(ip)) { throw new PortalError(429, 'Çok fazla istek gönderildi. Lütfen bir dakika sonra yeniden deneyin.'); }

  const pageMatch = /^\/p\/([^/]+)\/?$/.exec(url.pathname);
  const apiMatch = /^\/api\/([^/]+)\/(orders|items|requests)\/?$/.exec(url.pathname);
  const token = (pageMatch || apiMatch || [])[1] || '';
  if (!pageMatch && !apiMatch) { throw new PortalError(404, 'Sayfa bulunamadı.'); }
  // Biçimi tutmayan token için Business Central'a hiç gidilmez; yanıt bilinmeyen token ile aynıdır.
  if (!TOKEN_RE.test(token)) { throw new PortalError(400, INVALID_LINK); }

  if (pageMatch) {
    if (req.method !== 'GET') { throw new PortalError(405, 'Bu işlem desteklenmiyor.'); }
    const [data, items] = await Promise.all([getOrders(token), getItems(token)]);
    // ?ok=<kayıt no>: form gönderildikten sonraki yönlendirme. Yalnız kayıt numarasına benzeyen değer gösterilir.
    const ok = url.searchParams.get('ok') || '';
    sendHtml(res, 200, page(token, data, items, { ok: /^[A-Za-z0-9.\-/]{1,20}$/.test(ok) ? ok : '' }));
    return;
  }

  const resource = apiMatch[2];
  if (resource === 'orders' && req.method === 'GET') { sendJson(res, 200, await getOrders(token)); return; }
  if (resource === 'items' && req.method === 'GET') { sendJson(res, 200, await getItems(token)); return; }
  if (resource === 'requests' && req.method === 'POST') {
    const raw = await readBody(req);
    const isForm = (req.headers['content-type'] || '').includes('application/x-www-form-urlencoded');
    let input;
    if (isForm) {
      input = Object.fromEntries(new URLSearchParams(raw));
    } else {
      try { input = JSON.parse(raw || '{}'); } catch { throw new PortalError(400, 'Gönderilen bilgi okunamadı.'); }
    }
    if (!isForm) { sendJson(res, 201, await createRequest(token, input || {})); return; }
    // Sayfadaki form. Başarılıysa sayfaya yönlendirilir (yenileme talebi yeniden göndermez);
    // hata varsa aynı sayfa, hata ve müşterinin yazdıklarıyla yeniden gösterilir.
    let created;
    try {
      created = await createRequest(token, input);
    } catch (err) {
      if (!(err instanceof PortalError) || err.status !== 400) { throw err; }
      const [data, items] = await Promise.all([getOrders(token), getItems(token)]);
      sendHtml(res, 400, page(token, data, items, { error: err.message }, input));
      return;
    }
    send(res, 303, 'text/plain; charset=utf-8', '', { Location: `/p/${token}?ok=${encodeURIComponent(created.no || '')}` });
    return;
  }
  throw new PortalError(405, 'Bu işlem desteklenmiyor.');
}

const server = http.createServer((req, res) => {
  handle(req, res).catch((err) => {
    const known = err instanceof PortalError;
    if (!known) { console.error('Beklenmeyen hata:', err && err.message); }
    const status = known ? err.status : 500;
    const message = known ? err.message : UNAVAILABLE;
    if (res.headersSent) { res.end(); return; }
    const wantsJson = (req.url || '').startsWith('/api/') && !(req.headers['content-type'] || '').includes('application/x-www-form-urlencoded');
    if (wantsJson) { sendJson(res, status, { error: message }); } else { sendHtml(res, status, errorPage(message)); }
  });
});

server.listen(PORT, () => {
  // Token günlüklere yazılmaz.
  console.log(`Servis portalı ağ geçidi http://localhost:${PORT}/p/<token> adresinde çalışıyor.`);
});
