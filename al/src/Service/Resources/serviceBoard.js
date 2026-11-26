/* DynamicsOps BCWMS - Servis Yönetimi panosu (Business Central control add-in).
   Bağımlılık yok. Veri AL tarafındaki "DOPSWHS Service Board Data" codeunit'inden JSON olarak gelir. */
(function () {
  'use strict';

  var TEXT = {
    tr: {
      search: 'Müşteri, sipariş no veya açıklama ara',
      allTechs: 'Tüm teknisyenler',
      refresh: 'Yenile',
      kpiOpen: 'Açık iş', kpiWaiting: 'Başlanmadı', kpiLate: 'Geciken', kpiToday: 'Bugün yanıt',
      kpiToShip: 'Kayıt bekliyor', kpiToInvoice: 'Faturaya hazır',
      colWaiting: 'Bekliyor', colInProgress: 'Sahada', colOnHold: 'Beklemede', colDone: 'Tamamlandı',
      hintWaiting: 'İşe başlanacak', hintInProgress: 'Teknisyen çalışıyor',
      hintOnHold: 'Parça veya müşteri bekleniyor', hintDone: 'Kayıt ve fatura',
      empty: 'Bu sütunda iş yok',
      high: 'Yüksek', medium: 'Orta', low: 'Düşük',
      late: 'Gecikti', today: 'Bugün', response: 'Yanıt',
      notStarted: 'Henüz başlanmadı',
      toShip: 'Kayıt bekliyor', toInvoice: 'Faturaya hazır',
      technicians: 'Teknisyenler', jobs: 'açık iş', noJobs: 'Açık işi yok',
      noTechs: 'Henüz teknisyen yok. İlgili > Servis Teknisyenleri sayfasından ekleyin.',
      truncated: 'En yeni {0} sipariş gösteriliyor.', clear: 'Filtreleri temizle',
      loading: 'Servis işleri yükleniyor…', moreItems: '+{0} servis maddesi',
      noMatch: 'Filtreye uyan iş yok.',
      summaryTitle: 'Servis özeti (yazdırılabilir)', salesOrder: 'Satış sip.',
      viewBoard: 'Pano', viewCalendar: 'Takvim',
      assign: 'Ata', reassign: 'Yeniden ata', assignedTo: 'Atanan', planned: 'Planlı',
      dlgTitle: 'Teknisyen ata', serviceItem: 'Servis maddesi', technician: 'Teknisyen', date: 'Tarih', hours: 'Planlanan saat',
      cancel: 'Vazgeç', doAssign: 'Ata', assigning: 'Atanıyor…', pickTech: 'Bir teknisyen seçin.',
      badDate: 'Geçerli bir tarih seçin.', badHours: 'Planlanan saati sıfırdan büyük girin.',
      noReply: 'Business Central yanıt vermedi. Panoyu yenileyip atamayı kontrol edin.',
      fit: 'Uygun', missingSkills: 'Eksik beceri: {0}', loadingTechs: 'Teknisyenler getiriliyor…',
      unassign: 'Atamayı kaldır', unassigning: 'Kaldırılıyor…',
      noAssignRight: 'Atama yapmak için Servis Teknisyenleri sayfasında "Servis Yöneticisi" işaretli olmalısınız.',
      unassignedJobs: 'Atanmamış işler', noUnassigned: 'Atanmamış açık iş yok.',
      calTech: 'Teknisyen', calLate: 'Planı geçti', calLater: '7 günden sonrası için planlı {0} iş var.',
      days: ['Paz', 'Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt'],
      kpiSla: 'SLA riskte',
      slaLeft: '{0} kaldı', slaLate: '{0} gecikti', slaMet: 'Zamanında yanıtlandı', slaMetLate: 'Geç yanıtlandı',
      slaTitle: 'Hedef yanıt: {0}', unitDay: 'g', unitHour: 'sa', unitMin: 'dk',
      fieldTitle: 'Sahadaki teknisyenler', noField: 'Şu an işe başlamış teknisyen yok.',
      seenAgo: '{0} önce görüldü', seenNow: 'az önce görüldü', noPosition: 'konum yok', showMap: 'Haritada göster',
      location: 'Yer'
    },
    en: {
      search: 'Search customer, order no. or description',
      allTechs: 'All technicians',
      refresh: 'Refresh',
      kpiOpen: 'Open jobs', kpiWaiting: 'Not started', kpiLate: 'Overdue', kpiToday: 'Due today',
      kpiToShip: 'Awaiting posting', kpiToInvoice: 'Ready to invoice',
      colWaiting: 'Waiting', colInProgress: 'On site', colOnHold: 'On hold', colDone: 'Finished',
      hintWaiting: 'Work not started', hintInProgress: 'Technician working',
      hintOnHold: 'Waiting for parts or customer', hintDone: 'Posting and invoicing',
      empty: 'No jobs in this column',
      high: 'High', medium: 'Medium', low: 'Low',
      late: 'Overdue', today: 'Today', response: 'Response',
      notStarted: 'Not started yet',
      toShip: 'Awaiting posting', toInvoice: 'Ready to invoice',
      technicians: 'Technicians', jobs: 'open jobs', noJobs: 'No open job',
      noTechs: 'No technicians yet. Add them on Related > Service Technicians.',
      truncated: 'Showing the newest {0} orders.', clear: 'Clear filters',
      loading: 'Loading service jobs…', moreItems: '+{0} service items',
      noMatch: 'No jobs match the filter.',
      summaryTitle: 'Service summary (printable)', salesOrder: 'Sales order',
      viewBoard: 'Board', viewCalendar: 'Calendar',
      assign: 'Assign', reassign: 'Reassign', assignedTo: 'Assigned to', planned: 'Planned',
      dlgTitle: 'Assign technician', serviceItem: 'Service item', technician: 'Technician', date: 'Date', hours: 'Planned hours',
      cancel: 'Cancel', doAssign: 'Assign', assigning: 'Assigning…', pickTech: 'Select a technician.',
      badDate: 'Select a valid date.', badHours: 'Enter planned hours greater than zero.',
      noReply: 'Business Central did not answer. Refresh the board and check the assignment.',
      fit: 'Fits', missingSkills: 'Missing skill: {0}', loadingTechs: 'Loading technicians…',
      unassign: 'Remove assignment', unassigning: 'Removing…',
      noAssignRight: 'To assign jobs, mark yourself as "Dispatcher" on the Service Technicians page.',
      unassignedJobs: 'Unassigned jobs', noUnassigned: 'No unassigned open job.',
      calTech: 'Technician', calLate: 'Plan overdue', calLater: '{0} jobs are planned later than 7 days.',
      days: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
      kpiSla: 'SLA at risk',
      slaLeft: '{0} left', slaLate: '{0} late', slaMet: 'Answered in time', slaMetLate: 'Answered late',
      slaTitle: 'Response target: {0}', unitDay: 'd', unitHour: 'h', unitMin: 'min',
      fieldTitle: 'Technicians in the field', noField: 'No technician has started a job right now.',
      seenAgo: 'seen {0} ago', seenNow: 'seen just now', noPosition: 'no position', showMap: 'Show on map',
      location: 'Location'
    }
  };

  var COLUMNS = [
    { key: 'waiting', title: 'colWaiting', hint: 'hintWaiting', stages: ['waiting'] },
    { key: 'inprogress', title: 'colInProgress', hint: 'hintInProgress', stages: ['inprogress'] },
    { key: 'onhold', title: 'colOnHold', hint: 'hintOnHold', stages: ['onhold'] },
    { key: 'done', title: 'colDone', hint: 'hintDone', stages: ['toship', 'toinvoice'] }
  ];
  var KPIS = [
    { key: 'open', label: 'kpiOpen' },
    { key: 'waiting', label: 'kpiWaiting' },
    { key: 'late', label: 'kpiLate', tone: 'bad' },
    { key: 'today', label: 'kpiToday', tone: 'warn' },
    { key: 'toship', label: 'kpiToShip', tone: 'warn' },
    { key: 'toinvoice', label: 'kpiToInvoice', tone: 'good' },
    { key: 'sla', label: 'kpiSla', tone: 'bad', feature: 'sla' }
  ];
  var PRIORITY_RANK = { high: 0, medium: 1, low: 2 };
  var AVATAR_COLORS = ['#5b4bdb', '#0e7c86', '#2563eb', '#be185d', '#15803d', '#7c3aed', '#0369a1', '#9333ea'];

  var state = {
    locale: 'tr',
    data: null,
    q: '',
    tech: '',
    kpi: '',
    view: 'board',
    dialog: null,
    lastData: 0,
    refreshAt: 0
  };
  var els = {};
  var toastTimer = null;
  var assignTimer = null;
  var suggestTimer = null;

  function t(key) {
    var dict = TEXT[state.locale] || TEXT.en;
    return dict[key] != null ? dict[key] : (TEXT.en[key] != null ? TEXT.en[key] : key);
  }
  function fmt(text, value) { return String(text).replace('{0}', value); }
  function esc(value) {
    return String(value == null ? '' : value)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }
  function lower(value) {
    var s = String(value == null ? '' : value);
    try { return s.toLocaleLowerCase(state.locale === 'tr' ? 'tr-TR' : 'en-US'); } catch (e) { return s.toLowerCase(); }
  }
  function upper(value) {
    var s = String(value == null ? '' : value);
    try { return s.toLocaleUpperCase(state.locale === 'tr' ? 'tr-TR' : 'en-US'); } catch (e) { return s.toUpperCase(); }
  }
  function invoke(name, args) {
    try {
      Microsoft.Dynamics.NAV.InvokeExtensibilityMethod(name, args || []);
    } catch (e) {
      if (window.console) { console.error('ServiceBoard', name, e); }
    }
  }

  // ---- dates -------------------------------------------------------------
  function parts(iso) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || '');
    return m ? { y: m[1], m: m[2], d: m[3] } : null;
  }
  function shortDate(iso, today) {
    var p = parts(iso);
    if (!p) { return ''; }
    var tp = parts(today);
    var sameYear = tp && tp.y === p.y;
    if (state.locale === 'tr') { return p.d + '.' + p.m + (sameYear ? '' : '.' + p.y); }
    return p.m + '/' + p.d + (sameYear ? '' : '/' + p.y);
  }
  function whenText(order, today) {
    if (!order.responseDate) { return ''; }
    var day = order.responseDate === today ? t('today') : shortDate(order.responseDate, today);
    return day + (order.responseTime ? ' ' + order.responseTime : '');
  }

  function addDays(iso, n) {
    var p = parts(iso);
    if (!p) { return ''; }
    var d = new Date(Date.UTC(Number(p.y), Number(p.m) - 1, Number(p.d) + n));
    var mm = String(d.getUTCMonth() + 1), dd = String(d.getUTCDate());
    return d.getUTCFullYear() + '-' + (mm.length < 2 ? '0' + mm : mm) + '-' + (dd.length < 2 ? '0' + dd : dd);
  }
  function weekday(iso) {
    var p = parts(iso);
    if (!p) { return ''; }
    return t('days')[new Date(Date.UTC(Number(p.y), Number(p.m) - 1, Number(p.d))).getUTCDay()];
  }
  // 135 -> "2 sa 15 dk"; days only when it is more than two days.
  function spanText(minutes) {
    var m = Math.abs(Math.round(Number(minutes) || 0));
    if (m < 60) { return m + ' ' + t('unitMin'); }
    if (m < 2880) {
      var h = Math.floor(m / 60), r = m % 60;
      return h + ' ' + t('unitHour') + (r ? ' ' + r + ' ' + t('unitMin') : '');
    }
    return Math.floor(m / 1440) + ' ' + t('unitDay') + ' ' + Math.floor((m % 1440) / 60) + ' ' + t('unitHour');
  }
  function dueText(due, today) {
    var m = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})/.exec(due || '');
    if (!m) { return ''; }
    return (m[1] === today ? t('today') : shortDate(m[1], today)) + ' ' + m[2];
  }

  // ---- data helpers -----------------------------------------------------
  function feat(name) { return !!(state.data && state.data.features && state.data.features[name]); }
  function isStarted(order) {
    var items = order.items || [];
    for (var i = 0; i < items.length; i++) { if (items[i].started) { return true; } }
    return false;
  }
  function slaAlarm(order) {
    return !isDone(order) && order.sla && !order.sla.responded && (order.sla.state === 'Breached' || order.sla.state === 'AtRisk');
  }
  function findOrder(no) {
    var list = orders();
    for (var i = 0; i < list.length; i++) { if (list[i].no === no) { return list[i]; } }
    return null;
  }
  function orders() { return (state.data && state.data.orders) || []; }
  function technicians() { return (state.data && state.data.technicians) || []; }
  function isDone(order) { return order.stage === 'toship' || order.stage === 'toinvoice'; }
  function isDueToday(order) { return !isDone(order) && order.responseDate && order.responseDate === state.data.today; }
  function techByUser(user) {
    var list = technicians();
    for (var i = 0; i < list.length; i++) { if (list[i].user === user) { return list[i]; } }
    return null;
  }
  function matchesKpi(order, key) {
    switch (key) {
      case 'open': return !isDone(order);
      case 'waiting': return order.stage === 'waiting';
      case 'late': return !!order.overdue;
      case 'today': return isDueToday(order);
      case 'toship': return order.stage === 'toship';
      case 'toinvoice': return order.stage === 'toinvoice';
      case 'sla': return !!slaAlarm(order);
      default: return true;
    }
  }
  function matchesSearch(order) {
    if (!state.q) { return true; }
    var hay = [order.no, order.customerNo, order.name, order.city, order.description, order.locationPath, order.assignedName]
      .concat(order.technicians || [])
      .concat((order.items || []).map(function (i) { return i.serviceItemNo + ' ' + i.description; }))
      .join(' ');
    return lower(hay).indexOf(lower(state.q)) >= 0;
  }
  function matchesTech(order) {
    if (!state.tech) { return true; }
    var tech = techByUser(state.tech);
    if (!tech) { return true; }
    return (order.resourceNos || []).indexOf(tech.resourceNo) >= 0 || order.assignedResourceNo === tech.resourceNo;
  }
  function visibleOrders() {
    return orders().filter(function (o) {
      return matchesKpi(o, state.kpi) && matchesSearch(o) && matchesTech(o);
    });
  }
  function compareOrders(a, b) {
    if (a.stage !== b.stage) { return a.stage === 'toship' ? -1 : (b.stage === 'toship' ? 1 : 0); }
    if (!!a.overdue !== !!b.overdue) { return a.overdue ? -1 : 1; }
    var pa = PRIORITY_RANK[a.priority], pb = PRIORITY_RANK[b.priority];
    if (pa !== pb) { return pa - pb; }
    var ra = a.responseDate || '9999', rb = b.responseDate || '9999';
    if (ra !== rb) { return ra < rb ? -1 : 1; }
    return a.no < b.no ? 1 : (a.no > b.no ? -1 : 0);
  }
  function initials(name) {
    var words = String(name || '?').trim().split(/\s+/);
    var s = words[0] ? words[0].charAt(0) : '?';
    if (words.length > 1) { s += words[words.length - 1].charAt(0); }
    return upper(s);
  }
  function avatarColor(name) {
    var h = 0, s = String(name || '');
    for (var i = 0; i < s.length; i++) { h = (h * 31 + s.charCodeAt(i)) >>> 0; }
    return AVATAR_COLORS[h % AVATAR_COLORS.length];
  }
  function avatar(name, extraClass) {
    return '<span class="sb-avatar ' + (extraClass || '') + '" style="background:' + avatarColor(name) + '" title="' + esc(name) + '">' + esc(initials(name)) + '</span>';
  }

  // ---- rendering --------------------------------------------------------
  function render() {
    if (!els.root) { return; }
    if (!state.data) {
      els.main.innerHTML = '<div class="sb-loading"><span class="sb-spinner"></span>' + esc(t('loading')) + '</div>';
      return;
    }
    els.search.placeholder = t('search');
    if (!feat('assignment')) { state.view = 'board'; }
    renderViews();
    renderKpis();
    renderTechs();
    renderField();
    if (state.view === 'calendar') { renderCalendar(); } else { renderBoard(); }
    renderDialog();
  }

  function renderViews() {
    if (!feat('assignment')) { els.views.innerHTML = ''; els.views.style.display = 'none'; return; }
    els.views.style.display = '';
    els.views.innerHTML = ['board', 'calendar'].map(function (v) {
      var active = state.view === v;
      return '<button type="button" class="sb-view' + (active ? ' is-active' : '') + '" data-action="view" data-view="' + v + '" aria-pressed="' + active + '">' +
        esc(t(v === 'board' ? 'viewBoard' : 'viewCalendar')) + '</button>';
    }).join('');
  }

  function renderKpis() {
    var all = orders();
    els.kpis.innerHTML = KPIS.filter(function (k) { return !k.feature || feat(k.feature); }).map(function (k) {
      var count = all.filter(function (o) { return matchesKpi(o, k.key); }).length;
      var active = state.kpi === k.key;
      return '<button type="button" class="sb-kpi' + (k.tone ? ' tone-' + k.tone : '') + (active ? ' is-active' : '') +
        (count === 0 ? ' is-zero' : '') + '" data-action="kpi" data-key="' + k.key + '" aria-pressed="' + active + '">' +
        '<span class="sb-kpi-num">' + count + '</span><span class="sb-kpi-label">' + esc(t(k.label)) + '</span></button>';
    }).join('');
  }

  function renderTechs() {
    var list = technicians();
    if (!list.length) {
      els.techs.innerHTML = '<div class="sb-techs-empty">' + esc(t('noTechs')) + '</div>';
      return;
    }
    var maxJobs = 1;
    list.forEach(function (x) { if (x.activeJobs > maxJobs) { maxJobs = x.activeJobs; } });
    els.techs.innerHTML = '<span class="sb-techs-title">' + esc(t('technicians')) + '</span>' + list.map(function (x) {
      var active = state.tech === x.user;
      var load = Math.min(100, Math.round((x.activeJobs / maxJobs) * 100));
      return '<button type="button" class="sb-tech' + (active ? ' is-active' : '') + '" data-action="tech" data-user="' + esc(x.user) + '" aria-pressed="' + active + '">' +
        avatar(x.name) +
        '<span class="sb-tech-text"><b>' + esc(x.name) + '</b><small>' +
        esc(x.activeJobs > 0 ? x.activeJobs + ' ' + t('jobs') : t('noJobs')) + '</small>' +
        '<span class="sb-load"><span style="width:' + load + '%"></span></span></span></button>';
    }).join('');
  }

  // Who is in the field: the technicians who started a job, and when their terminal was last seen.
  function renderField() {
    if (!feat('tracking')) { els.field.innerHTML = ''; els.field.style.display = 'none'; return; }
    els.field.style.display = '';
    var list = technicians().filter(function (x) { return x.jobNo; });
    var html = '<span class="sb-techs-title">' + esc(t('fieldTitle')) + '</span>';
    if (!list.length) {
      html += '<span class="sb-techs-empty">' + esc(t('noField')) + '</span>';
    } else {
      html += list.map(function (x) {
        var seen = x.lastSeen
          ? (x.lastSeenMinutes > 0 ? fmt(t('seenAgo'), spanText(x.lastSeenMinutes)) : t('seenNow'))
          : t('noPosition');
        var stale = !x.lastSeen || x.lastSeenMinutes > 60;
        return '<span class="sb-field-chip' + (stale ? ' is-stale' : '') + '">' + avatar(x.name, 'sm') +
          '<span class="sb-field-text"><b>' + esc(x.name) + '</b>' +
          '<button type="button" class="sb-link" data-action="open" data-no="' + esc(x.jobNo) + '">' + esc(x.jobNo) + '</button>' +
          (x.jobCustomer ? '<span class="sb-field-cust">' + esc(x.jobCustomer) + '</span>' : '') +
          '<small>' + esc(seen) + '</small></span>' +
          (x.lastSeen ? '<button type="button" class="sb-icon" data-action="map" data-lat="' + esc(x.lat) + '" data-lon="' + esc(x.lon) + '" title="' + esc(t('showMap')) + '" aria-label="' + esc(t('showMap')) + '">' +
            '<svg viewBox="0 0 20 20" aria-hidden="true"><path d="M10 18s5.5-5 5.5-9.5a5.5 5.5 0 0 0-11 0C4.5 13 10 18 10 18z"/><circle cx="10" cy="8.5" r="2"/></svg></button>' : '') +
          '</span>';
      }).join('');
    }
    els.field.innerHTML = html;
  }

  function filterBarHtml(list) {
    var html = '';
    if (state.q || state.tech || state.kpi) {
      html += '<div class="sb-filterbar"><span>' + list.length + ' / ' + orders().length + '</span>' +
        '<button type="button" class="sb-link" data-action="clear">' + esc(t('clear')) + '</button></div>';
    }
    if (state.data.truncated) {
      html += '<div class="sb-note">' + esc(fmt(t('truncated'), orders().length)) + '</div>';
    }
    if (feat('assignment') && !feat('canAssign')) {
      html += '<div class="sb-note">' + esc(t('noAssignRight')) + '</div>';
    }
    return html;
  }

  // Planning view: the next seven days per technician, and the open jobs nobody is planned for.
  function renderCalendar() {
    var today = state.data.today;
    var list = visibleOrders().filter(function (o) { return !isDone(o); });
    var days = [];
    for (var i = 0; i < 7; i++) { days.push(addDays(today, i)); }
    var lastDay = days[6];
    var later = 0;
    var cells = {};
    var unassigned = [];
    function put(resourceNo, day, o) {
      var key = resourceNo + '|' + day;
      (cells[key] = cells[key] || []).push(o);
    }
    list.forEach(function (o) {
      if (!o.assignedResourceNo) {
        // Not planned: a job somebody already works on stands under him today; the rest waits for a technician.
        var working = o.resourceNos || [];
        if (!working.length) { unassigned.push(o); return; }
        working.forEach(function (r) { put(r, today, o); });
        return;
      }
      var day = o.assignedDate || today;
      if (day > lastDay) { later += 1; return; }
      // A plan whose day has passed stays visible under today until the job is started or moved.
      if (day < today) { day = today; }
      put(o.assignedResourceNo, day, o);
    });
    var html = filterBarHtml(visibleOrders());
    html += '<div class="sb-cal-wrap"><div class="sb-cal"><table class="sb-cal-grid"><thead><tr><th class="sb-cal-tech">' + esc(t('calTech')) + '</th>' +
      days.map(function (d) {
        return '<th class="' + (d === today ? 'is-today' : '') + '"><b>' + esc(d === today ? t('today') : weekday(d)) + '</b><small>' + esc(shortDate(d, today)) + '</small></th>';
      }).join('') + '</tr></thead><tbody>';
    var techs = technicians();
    if (!techs.length) {
      html += '<tr><td colspan="8" class="sb-cal-none">' + esc(t('noTechs')) + '</td></tr>';
    }
    techs.forEach(function (x) {
      if (state.tech && state.tech !== x.user) { return; }
      html += '<tr><th class="sb-cal-tech" scope="row"><span class="sb-cal-name">' + avatar(x.name, 'sm') + '<span>' + esc(x.name) +
        (x.skills ? '<small>' + esc(x.skills) + '</small>' : '') + '</span></span></th>';
      days.forEach(function (d) {
        var jobs = (cells[x.resourceNo + '|' + d] || []).sort(compareOrders);
        html += '<td class="' + (d === today ? 'is-today' : '') + '">' + jobs.map(function (o) { return chipHtml(o, today); }).join('') + '</td>';
      });
      html += '</tr>';
    });
    html += '</tbody></table>';
    if (later > 0) { html += '<div class="sb-cal-later">' + esc(fmt(t('calLater'), later)) + '</div>'; }
    html += '</div>';
    unassigned.sort(compareOrders);
    html += '<aside class="sb-cal-side"><header class="sb-col-head"><span class="sb-dot"></span><span class="sb-col-title">' + esc(t('unassignedJobs')) +
      '</span><span class="sb-count">' + unassigned.length + '</span></header><div class="sb-col-body">' +
      (unassigned.length ? unassigned.map(cardHtml).join('') : '<div class="sb-empty">' + esc(t('noUnassigned')) + '</div>') +
      '</div></aside></div>';
    var scroll = saveScroll();
    els.main.innerHTML = html;
    restoreScroll(scroll);
  }

  function chipHtml(o, today) {
    var late = o.assignedDate && o.assignedDate < today && !isStarted(o);
    var first = (o.items || [])[0];
    return '<div class="sb-chip pr-' + esc(o.priority) + (late ? ' is-late' : '') + (isStarted(o) ? ' is-started' : '') + '" data-action="open" data-no="' + esc(o.no) + '" tabindex="0" title="' +
      esc([o.no, o.name, o.description, first ? first.description : '', o.locationPath].filter(Boolean).join(' · ')) + '">' +
      '<span class="sb-chip-no">' + esc(o.no) + '</span>' + slaPillHtml(o) +
      '<span class="sb-chip-cust">' + esc(o.name || o.customerNo) + '</span>' +
      (late ? '<span class="sb-chip-late">' + esc(t('calLate')) + ' · ' + esc(shortDate(o.assignedDate, today)) + '</span>' : '') +
      (canAssignOrder(o) ? '<button type="button" class="sb-chip-btn" data-action="assign" data-no="' + esc(o.no) + '">' + esc(t('reassign')) + '</button>' : '') +
      '</div>';
  }

  // A job is planned before work starts; a job put on hold can be handed to someone else.
  function canAssignOrder(o) {
    return feat('assignment') && feat('canAssign') && !isDone(o) && (o.items || []).length > 0 &&
      (!isStarted(o) || o.stage === 'onhold');
  }

  // Time left until the response target; once the technician has started the clock has stopped.
  function slaPillHtml(o) {
    var sla = o.sla;
    if (!sla || !sla.state || isDone(o)) { return ''; }
    var cls, text;
    if (sla.responded) {
      cls = sla.state === 'Breached' ? 'bad' : 'ok';
      text = sla.state === 'Breached' ? t('slaMetLate') : t('slaMet');
    } else if (sla.state === 'Breached') {
      cls = 'bad'; text = fmt(t('slaLate'), spanText(sla.remaining));
    } else {
      cls = sla.state === 'AtRisk' ? 'risk' : 'ok';
      text = fmt(t('slaLeft'), spanText(sla.remaining));
    }
    return '<span class="sb-pill sla sla-' + cls + '" title="' + esc(fmt(t('slaTitle'), dueText(sla.due, state.data.today))) + '">SLA · ' + esc(text) + '</span>';
  }

  function renderBoard() {
    var list = visibleOrders();
    var filtered = !!(state.q || state.tech || state.kpi);
    var html = filterBarHtml(list);
    html += '<div class="sb-columns">' + COLUMNS.map(function (col) {
      var cards = list.filter(function (o) { return col.stages.indexOf(o.stage) >= 0; }).sort(compareOrders);
      return '<section class="sb-col col-' + col.key + '">' +
        '<header class="sb-col-head"><span class="sb-dot"></span><span class="sb-col-title">' + esc(t(col.title)) + '</span>' +
        '<span class="sb-count">' + cards.length + '</span><small>' + esc(t(col.hint)) + '</small></header>' +
        '<div class="sb-col-body">' +
        (cards.length ? cards.map(cardHtml).join('') : '<div class="sb-empty">' + esc(filtered ? t('noMatch') : t('empty')) + '</div>') +
        '</div></section>';
    }).join('') + '</div>';
    var scroll = saveScroll();
    els.main.innerHTML = html;
    restoreScroll(scroll);
  }

  function cardHtml(o) {
    var today = state.data.today;
    var items = o.items || [];
    var first = items[0];
    var techs = o.technicians || [];
    var when = whenText(o, today);
    // With an SLA the time left (or the delay) replaces the plain "late" mark.
    var sla = slaPillHtml(o);
    var html = '<article class="sb-card pr-' + esc(o.priority) + (o.overdue ? ' is-late' : '') + '" data-action="open" data-no="' + esc(o.no) + '" tabindex="0">';
    html += '<div class="sb-card-top"><span class="sb-no">' + esc(o.no) + '</span>' +
      '<span class="sb-pill pr">' + esc(t(o.priority)) + '</span>' +
      (!sla && o.overdue ? '<span class="sb-pill late">' + esc(t('late')) + '</span>' : '') +
      '<button type="button" class="sb-icon" data-action="summary" data-no="' + esc(o.no) + '" title="' + esc(t('summaryTitle')) + '" aria-label="' + esc(t('summaryTitle')) + '">' +
      '<svg viewBox="0 0 20 20" aria-hidden="true"><path d="M6 2.5h5.5L15 6v11.5H6z"/><path d="M11.5 2.5V6H15"/><path d="M8.5 10h4M8.5 13h4"/></svg></button></div>';
    if (sla) { html += '<div class="sb-sla-row">' + sla + '</div>'; }
    html += '<div class="sb-cust">' + esc(o.name || o.customerNo) + '</div>';
    if (o.description) { html += '<div class="sb-desc">' + esc(o.description) + '</div>'; }
    // No service item picked: the item line only repeats the order description.
    if (first && (first.serviceItemNo || first.description !== o.description)) {
      html += '<div class="sb-item">' + esc([first.serviceItemNo, first.description].filter(Boolean).join(' · ')) +
        (items.length > 1 ? ' <span class="sb-more">' + esc(fmt(t('moreItems'), items.length - 1)) + '</span>' : '') + '</div>';
    }
    if (o.locationPath) {
      html += '<div class="sb-loc" title="' + esc(t('location')) + '"><svg viewBox="0 0 20 20" aria-hidden="true"><path d="M10 18s5.5-5 5.5-9.5a5.5 5.5 0 0 0-11 0C4.5 13 10 18 10 18z"/><circle cx="10" cy="8.5" r="2"/></svg><span>' + esc(o.locationPath) + '</span></div>';
    }
    var tags = '';
    if (o.city) { tags += '<span class="sb-tag city">' + esc(o.city) + '</span>'; }
    if (o.salesOrderNo) { tags += '<span class="sb-tag sales">' + esc(t('salesOrder')) + ' ' + esc(o.salesOrderNo) + '</span>'; }
    if (first && first.repairStatus && !isDone(o)) {
      tags += '<span class="sb-tag status" title="' + esc(first.repairStatus) + '">' + esc(first.repairStatusText || first.repairStatus) + '</span>';
    }
    if (o.stage === 'toship') { tags += '<span class="sb-tag toship">' + esc(t('toShip')) + '</span>'; }
    if (o.stage === 'toinvoice') { tags += '<span class="sb-tag toinvoice">' + esc(t('toInvoice')) + '</span>'; }
    if (tags) { html += '<div class="sb-tags">' + tags + '</div>'; }

    // Who is on the job: the planned technician until work starts, then whoever works or worked on it.
    html += '<div class="sb-card-foot"><div class="sb-who">';
    if (o.assignedResourceNo && !isStarted(o) && !isDone(o)) {
      // Planned for a technician who has not started yet: who and for which day.
      html += avatar(o.assignedName, 'sm') + '<span class="sb-who-names">' + esc(o.assignedName) +
        (o.assignedDate ? ' <span class="sb-plan">· ' + esc(t('planned')) + ' ' + esc(o.assignedDate === today ? lower(t('today')) : shortDate(o.assignedDate, today)) + '</span>' : '') + '</span>';
    } else if (techs.length) {
      html += techs.slice(0, 3).map(function (n) { return avatar(n, 'sm'); }).join('');
      html += '<span class="sb-who-names">' + esc(techs.join(', ')) + '</span>';
    } else if (o.stage === 'waiting') {
      html += '<span class="sb-muted">' + esc(t('notStarted')) + '</span>';
    }
    html += '</div>';
    if (when && !isDone(o)) {
      html += '<span class="sb-when' + (o.overdue ? ' late' : (o.responseDate === today ? ' today' : '')) + '" title="' + esc(t('response')) + '">' + esc(when) + '</span>';
    }
    html += '</div>';
    if (canAssignOrder(o)) {
      html += '<button type="button" class="sb-btn ' + (o.assignedResourceNo ? 'ghost' : 'primary') + ' sb-card-btn" data-action="assign" data-no="' + esc(o.no) + '">' +
        esc(t(o.assignedResourceNo ? 'reassign' : 'assign')) + '</button>';
    }
    html += '</article>';
    return html;
  }

  function saveScroll() {
    var cols = els.main.querySelectorAll('.sb-col-body');
    var out = { x: 0, cols: [] };
    var wrap = els.main.querySelector('.sb-columns, .sb-cal');
    if (wrap) { out.x = wrap.scrollLeft; }
    for (var i = 0; i < cols.length; i++) { out.cols.push(cols[i].scrollTop); }
    return out;
  }
  function restoreScroll(s) {
    var wrap = els.main.querySelector('.sb-columns, .sb-cal');
    if (wrap) { wrap.scrollLeft = s.x; }
    var cols = els.main.querySelectorAll('.sb-col-body');
    for (var i = 0; i < cols.length && i < s.cols.length; i++) { cols[i].scrollTop = s.cols[i]; }
  }

  // ---- assign dialog ----------------------------------------------------
  function openDialog(no) {
    var o = findOrder(no);
    if (!o || !canAssignOrder(o)) { return; }
    var items = o.items || [];
    var today = state.data.today;
    state.dialog = {
      no: o.no,
      itemLine: items.length ? items[0].lineNo : 0,
      resourceNo: o.assignedResourceNo || '',
      date: o.assignedDate && o.assignedDate >= today ? o.assignedDate : today,
      hours: '1',
      techs: null,
      busy: false, pending: false, mode: '',
      error: ''
    };
    renderDialog();
    askSuggestions();
  }
  function closeDialog() {
    state.dialog = null;
    if (suggestTimer) { clearTimeout(suggestTimer); suggestTimer = null; }
    renderDialog();
  }
  // The technicians come from Business Central (skills checked there); the board list is the fallback.
  function askSuggestions() {
    var d = state.dialog;
    if (!d) { return; }
    d.techs = null;
    if (suggestTimer) { clearTimeout(suggestTimer); }
    suggestTimer = setTimeout(function () {
      if (state.dialog && !state.dialog.techs) { state.dialog.techs = fallbackTechs(); renderDialog(); }
    }, 15000);
    invoke('RequestSuggestions', [d.no, Number(d.itemLine) || 0]);
  }
  function fallbackTechs() {
    return technicians().map(function (x) {
      return { resourceNo: x.resourceNo, name: x.name, skillMatch: true, missingSkills: '', openJobs: x.activeJobs };
    });
  }
  function renderDialog() {
    var d = state.dialog;
    if (!d) {
      els.dialog.className = 'sb-dialog-wrap';
      els.dialog.innerHTML = '';
      return;
    }
    var o = findOrder(d.no);
    if (!o) { closeDialog(); return; }
    var items = o.items || [];
    var skillsOn = feat('skills');
    var html = '<div class="sb-dialog" role="dialog" aria-modal="true" aria-labelledby="sb-dlg-title">';
    html += '<h2 id="sb-dlg-title">' + esc(t('dlgTitle')) + '</h2>';
    html += '<p class="sb-dlg-sub"><b>' + esc(o.no) + '</b> · ' + esc(o.name) + (o.description ? '<br>' + esc(o.description) : '') +
      (o.locationPath ? '<br>' + esc(o.locationPath) : '') + '</p>';
    if (items.length > 1) {
      html += '<label class="sb-field"><span>' + esc(t('serviceItem')) + '</span><select data-field="itemLine"' + (d.busy ? ' disabled' : '') + '>' +
        items.map(function (i) {
          return '<option value="' + i.lineNo + '"' + (i.lineNo === d.itemLine ? ' selected' : '') + '>' +
            esc([i.serviceItemNo, i.description].filter(Boolean).join(' · ') || i.lineNo) + '</option>';
        }).join('') + '</select></label>';
    }
    html += '<div class="sb-field"><span>' + esc(t('technician')) + '</span>';
    if (!d.techs) {
      html += '<div class="sb-static"><span class="sb-spinner"></span> ' + esc(t('loadingTechs')) + '</div>';
    } else if (!d.techs.length) {
      html += '<div class="sb-static">' + esc(t('noTechs')) + '</div>';
    } else {
      html += '<div class="sb-pick">' + d.techs.map(function (x) {
        var sel = d.resourceNo === x.resourceNo;
        var sub = (x.openJobs > 0 ? x.openJobs + ' ' + t('jobs') : t('noJobs')) +
          (x.missingSkills ? ' · ' + fmt(t('missingSkills'), x.missingSkills) : '');
        return '<button type="button" class="sb-pick-row' + (sel ? ' is-selected' : '') + (x.skillMatch ? '' : ' is-unfit') + '" data-action="pick" data-res="' + esc(x.resourceNo) + '"' +
          (d.busy ? ' disabled' : '') + ' aria-pressed="' + sel + '">' + avatar(x.name) +
          '<span><b>' + esc(x.name) + (skillsOn && x.skillMatch ? ' <em class="sb-fit">' + esc(t('fit')) + '</em>' : '') + '</b><small>' + esc(sub) + '</small></span>' +
          '<span class="sb-check" aria-hidden="true"></span></button>';
      }).join('') + '</div>';
    }
    html += '</div>';
    html += '<div class="sb-row2">' +
      '<label class="sb-field"><span>' + esc(t('date')) + '</span><input type="date" data-field="date" value="' + esc(d.date) + '"' + (d.busy ? ' disabled' : '') + '></label>' +
      '<label class="sb-field"><span>' + esc(t('hours')) + '</span><input type="number" min="0.25" step="0.25" inputmode="decimal" data-field="hours" value="' + esc(d.hours) + '"' + (d.busy ? ' disabled' : '') + '></label>' +
      '</div>';
    if (d.error) { html += '<div class="sb-error" role="alert">' + esc(d.error) + '</div>'; }
    html += '<div class="sb-dlg-actions">';
    if (o.assignedResourceNo && !isStarted(o)) {
      html += '<button type="button" class="sb-btn ghost sb-danger" data-action="unassign"' + (d.busy ? ' disabled' : '') + '>' +
        esc(d.busy && d.mode === 'unassign' ? t('unassigning') : t('unassign')) + '</button>';
    }
    html += '<span class="sb-grow"></span><button type="button" class="sb-btn ghost" data-action="cancel"' + (d.busy ? ' disabled' : '') + '>' + esc(t('cancel')) + '</button>' +
      '<button type="button" class="sb-btn primary" data-action="confirm"' + (d.busy || !d.techs || !d.techs.length ? ' disabled' : '') + '>' +
      esc(d.busy && d.mode === 'assign' ? t('assigning') : t('doAssign')) + '</button></div>';
    html += '</div>';
    els.dialog.className = 'sb-dialog-wrap is-open';
    els.dialog.innerHTML = html;
  }
  function startPending(mode) {
    var d = state.dialog;
    d.busy = true; d.pending = true; d.mode = mode; d.error = '';
    renderDialog();
    if (assignTimer) { clearTimeout(assignTimer); }
    assignTimer = setTimeout(function () {
      if (state.dialog && state.dialog.pending) {
        state.dialog.pending = false;
        state.dialog.busy = false;
        state.dialog.error = t('noReply');
        renderDialog();
      }
    }, 30000);
  }
  function confirmDialog() {
    var d = state.dialog;
    if (!d || d.busy) { return; }
    var hours = parseFloat(String(d.hours).replace(',', '.'));
    if (!d.resourceNo) { d.error = t('pickTech'); renderDialog(); return; }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(d.date || '')) { d.error = t('badDate'); renderDialog(); return; }
    if (!(hours > 0)) { d.error = t('badHours'); renderDialog(); return; }
    startPending('assign');
    invoke('AssignTechnician', [d.no, Number(d.itemLine) || 0, d.resourceNo, d.date, String(hours)]);
  }
  function unassignDialog() {
    var d = state.dialog;
    if (!d || d.busy) { return; }
    startPending('unassign');
    invoke('UnassignTechnician', [d.no, Number(d.itemLine) || 0]);
  }
  function onDialogInput(ev) {
    var field = ev.target.getAttribute ? ev.target.getAttribute('data-field') : null;
    if (!field || !state.dialog) { return; }
    if (field === 'itemLine') {
      state.dialog.itemLine = Number(ev.target.value);
      askSuggestions();
      renderDialog();
      return;
    }
    state.dialog[field] = ev.target.value;
    if (state.dialog.error) { state.dialog.error = ''; }
  }

  // One refresh at a time: focus, timer and button clicks must not queue several server rebuilds.
  function requestRefresh() {
    if (state.refreshAt && Date.now() - state.refreshAt < 20000) { return; }
    state.refreshAt = Date.now();
    invoke('RequestRefresh', []);
  }

  // ---- toast ------------------------------------------------------------
  function toast(text, isError) {
    els.toast.textContent = text;
    els.toast.className = 'sb-toast is-open' + (isError ? ' is-error' : '');
    if (toastTimer) { clearTimeout(toastTimer); }
    toastTimer = setTimeout(function () { els.toast.className = 'sb-toast'; }, isError ? 7000 : 3500);
  }

  // ---- events -----------------------------------------------------------
  function onClick(ev) {
    var el = ev.target.closest ? ev.target.closest('[data-action]') : null;
    if (!el || !els.root.contains(el)) { return; }
    var action = el.getAttribute('data-action');
    switch (action) {
      case 'kpi':
        state.kpi = state.kpi === el.getAttribute('data-key') ? '' : el.getAttribute('data-key');
        render();
        break;
      case 'tech':
        state.tech = state.tech === el.getAttribute('data-user') ? '' : el.getAttribute('data-user');
        els.techSelect.value = state.tech;
        render();
        break;
      case 'clear':
        state.q = ''; state.tech = ''; state.kpi = '';
        els.search.value = ''; els.techSelect.value = '';
        render();
        break;
      case 'refresh':
        requestRefresh();
        break;
      case 'view':
        state.view = el.getAttribute('data-view') === 'calendar' ? 'calendar' : 'board';
        render();
        break;
      case 'assign':
        ev.stopPropagation();
        openDialog(el.getAttribute('data-no'));
        break;
      case 'pick':
        if (state.dialog && !state.dialog.busy) { state.dialog.resourceNo = el.getAttribute('data-res'); state.dialog.error = ''; renderDialog(); }
        break;
      case 'confirm':
        confirmDialog();
        break;
      case 'unassign':
        unassignDialog();
        break;
      case 'cancel':
        if (state.dialog && !state.dialog.busy) { closeDialog(); }
        break;
      case 'backdrop':
        if (ev.target === el && state.dialog && !state.dialog.busy) { closeDialog(); }
        break;
      case 'map':
        ev.stopPropagation();
        invoke('OpenMap', [el.getAttribute('data-lat'), el.getAttribute('data-lon')]);
        break;
      case 'open':
        ev.stopPropagation();
        invoke('OpenOrder', [el.getAttribute('data-no')]);
        break;
      case 'summary':
        ev.stopPropagation();
        invoke('OpenSummary', [el.getAttribute('data-no')]);
        break;
    }
  }
  function onKey(ev) {
    if (ev.key === 'Escape' && state.dialog && !state.dialog.busy) { closeDialog(); return; }
    if ((ev.key === 'Enter' || ev.key === ' ') && ev.target.classList &&
        (ev.target.classList.contains('sb-card') || ev.target.classList.contains('sb-chip'))) {
      ev.preventDefault();
      invoke('OpenOrder', [ev.target.getAttribute('data-no')]);
    }
  }

  function buildTechOptions() {
    var html = '<option value="">' + esc(t('allTechs')) + '</option>';
    html += technicians().map(function (x) {
      return '<option value="' + esc(x.user) + '"' + (state.tech === x.user ? ' selected' : '') + '>' + esc(x.name) + '</option>';
    }).join('');
    els.techSelect.innerHTML = html;
  }

  function init() {
    if (els.root) { return; }
    var host = document.getElementById('controlAddIn') || document.body;
    host.innerHTML =
      '<div class="sb">' +
      '<div class="sb-top">' +
      '<div class="sb-kpis" role="group"></div>' +
      '<div class="sb-tools">' +
      '<div class="sb-views" role="group"></div>' +
      '<label class="sb-search"><svg viewBox="0 0 20 20" aria-hidden="true"><circle cx="8.5" cy="8.5" r="5.5"/><path d="M13 13l4 4"/></svg><input type="search" autocomplete="off"></label>' +
      '<select class="sb-select"></select>' +
      '</div></div>' +
      '<div class="sb-techs"></div>' +
      '<div class="sb-techs sb-fieldstrip"></div>' +
      '<div class="sb-main"></div>' +
      '<div class="sb-dialog-wrap" data-action="backdrop"></div>' +
      '<div class="sb-toast" role="status" aria-live="polite"></div>' +
      '</div>';
    els.root = host.querySelector('.sb');
    els.kpis = host.querySelector('.sb-kpis');
    els.techs = host.querySelector('.sb-techs');
    els.field = host.querySelector('.sb-fieldstrip');
    els.views = host.querySelector('.sb-views');
    els.dialog = host.querySelector('.sb-dialog-wrap');
    els.main = host.querySelector('.sb-main');
    els.toast = host.querySelector('.sb-toast');
    els.search = host.querySelector('.sb-search input');
    els.techSelect = host.querySelector('.sb-select');

    els.root.addEventListener('click', onClick);
    els.root.addEventListener('keydown', onKey);
    els.dialog.addEventListener('input', onDialogInput);
    els.dialog.addEventListener('change', onDialogInput);
    els.search.addEventListener('input', function () {
      state.q = els.search.value.trim();
      if (state.view === 'calendar') { renderCalendar(); } else { renderBoard(); }
    });
    els.techSelect.addEventListener('change', function () { state.tech = els.techSelect.value; render(); });

    // Keep the board current while it stays open (new orders, technician progress from the terminal).
    setInterval(function () {
      if (document.visibilityState === 'visible' && !state.dialog && Date.now() - state.lastData > 55000) {
        requestRefresh();
      }
    }, 60000);
    window.addEventListener('focus', function () {
      if (!state.dialog && state.lastData && Date.now() - state.lastData > 15000) { requestRefresh(); }
    });
    buildTechOptions();
    render();
  }

  // ---- AL procedures -----------------------------------------------------
  window.SetLocale = function (code) {
    var c = String(code || '');
    state.locale = (c.replace(/\D/g, '') === '1055' || /^tr/i.test(c)) ? 'tr' : 'en';
    if (els.root) { buildTechOptions(); render(); }
  };
  window.SetData = function (json) {
    var parsed;
    try { parsed = JSON.parse(json); } catch (e) { parsed = { orders: [], technicians: [], today: '' }; }
    state.data = parsed;
    state.lastData = Date.now();
    state.refreshAt = 0;
    if (state.tech && !techByUser(state.tech)) { state.tech = ''; }
    if (els.root) { buildTechOptions(); render(); }
  };
  window.ShowMessage = function (text, isError) {
    // An error while the dialog waits for Business Central belongs in the dialog.
    if (state.dialog && isError) {
      if (assignTimer) { clearTimeout(assignTimer); assignTimer = null; }
      if (!state.dialog.techs) { state.dialog.techs = fallbackTechs(); }
      state.dialog.busy = false;
      state.dialog.pending = false;
      state.dialog.error = text;
      renderDialog();
      return;
    }
    toast(text, !!isError);
  };
  // Technicians for the open assign dialog, best fit first (codeunit "DOPSWHS Service Planning").
  window.SetSuggestions = function (orderNo, json) {
    var d = state.dialog, list;
    if (!d || d.no !== orderNo) { return; }
    try { list = JSON.parse(json); } catch (e) { list = null; }
    if (suggestTimer) { clearTimeout(suggestTimer); suggestTimer = null; }
    d.techs = Array.isArray(list) ? list : fallbackTechs();
    renderDialog();
  };
  // Called by AL only after the assignment was really saved (errors arrive through ShowMessage).
  window.AssignDone = function (text) {
    if (assignTimer) { clearTimeout(assignTimer); assignTimer = null; }
    if (state.dialog) { closeDialog(); }
    toast(text, false);
  };

  window.DOPSWHSServiceBoard = { init: init };
})();
