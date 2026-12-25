// Runs inside every page of the RBCS website, in the app's own script world. It hides the website's own bars (the app
// shows Apple's instead), tells the app what the menus hold, and carries out what the person taps in them.
(() => {
  'use strict';
  const root = document.documentElement;
  const send = message => window.webkit?.messageHandlers?.rbcs?.postMessage(message);
  const hide = ['.sidebar', '.drawer-backdrop', '.phone-navigation', '.workspace-footer', '.skip-link', '.season-line'];
  const css = `@media screen {
    ${hide.map(s => `html.rb-app body ${s}`).join(',')} { display: none !important }
    html.rb-app body header.topbar { position: static !important; height: 0 !important; min-height: 0 !important; max-height: none !important;
      padding: 0 !important; margin: 0 !important; border: 0 !important; box-shadow: none !important; background: none !important;
      -webkit-backdrop-filter: none !important; backdrop-filter: none !important; overflow: visible !important }
    html.rb-app body header.topbar > :not(dialog) { display: none !important }
    html.rb-app body header.topbar::before, html.rb-app body header.topbar::after { display: none !important }
    html.rb-app body .workspace { margin-left: 0 !important }
    html.rb-app body.ui-refresh { --phone-nav-height: 0px !important; --sidebar-width: 0px !important }
  }`;
  // A constructed sheet is allowed by the site's "styles only from this site" rule; an injected <style> is not.
  try { const sheet = new CSSStyleSheet(); sheet.replaceSync(css); document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]; } catch {}
  try { const look = new CSSStyleSheet(); look.replaceSync(window.rbcsLook || ''); document.adoptedStyleSheets = [...document.adoptedStyleSheets, look]; } catch {}
  root.classList.add('rb-app');

  const one = (s, from = document) => from.querySelector(s);
  const all = (s, from = document) => [...from.querySelectorAll(s)];
  const text = node => (node?.textContent || '').replace(/\s+/g, ' ').trim();
  const short = href => { const u = new URL(href, location.origin); return u.pathname + u.search + u.hash; };
  const symbols = {
    '/': 'house', '/dashboard': 'square.grid.2x2', '/work': 'checklist', '/inbox': 'tray', '/storekeeper': 'shippingbox', '/customers': 'person.2',
    '/daily-report': 'doc.text', '/gate': 'door.garage.open', '/inward': 'square.and.arrow.down', '/putaway': 'square.stack.3d.up',
    '/outward': 'truck.box', '/gate-passes': 'ticket', '/lots': 'archivebox', '/storage': 'map', '/rotations': 'arrow.triangle.2.circlepath',
    '/counts': 'number', '/adjustments': 'slider.horizontal.3', '/closing': 'lock', '/movements': 'list.bullet.rectangle',
    '/accounts-desk': 'tray.full', '/invoices': 'doc.plaintext', '/payments': 'banknote', '/receivables': 'hourglass', '/cheques': 'signature',
    '/expenses': 'cart', '/money-accounts': 'building.columns', '/employees': 'person.3', '/attendance': 'calendar.badge.clock', '/payroll': 'dollarsign.circle',
    '/staff-tasks': 'checkmark.circle', '/fuel': 'fuelpump', '/work-orders': 'wrench.and.screwdriver', '/chamber-readings': 'thermometer.medium',
    '/incidents': 'exclamationmark.triangle', '/suppliers': 'shippingbox.circle', '/report-centre': 'chart.bar', '/analysis': 'chart.line.uptrend.xyaxis',
    '/calendar': 'calendar', '/search': 'magnifyingglass', '/audit': 'clock.arrow.circlepath', '/admin': 'gearshape'
  };
  const areas = { home: 'house', gate: 'door.garage.open', delivery: 'truck.box', stock: 'shippingbox', billing: 'doc.plaintext', finance: 'building.columns',
    people: 'person.3', energy: 'bolt', assets: 'wrench.and.screwdriver', quality: 'thermometer.medium', purchasing: 'cart', reports: 'chart.bar', admin: 'gearshape' };
  const symbol = (path, area) => symbols[path.split(/[?#]/)[0]] || areas[area] || 'circle';

  function options(name) {
    return all(`#context-panel button[name="${name}"]`).map(b => ({
      id: b.value, title: text(one('strong', b)), detail: [text(one('.ctx-option-code', b)), text(one('small', b)), text(one('.ctx-state', b))].filter(Boolean).join(' · '),
      current: b.classList.contains('is-current')
    }));
  }

  // What lies behind the page, so the app can carry it on under its glass bars.
  function ground() {
    for (const node of [document.body, root]) {
      const m = getComputedStyle(node).backgroundColor.match(/^rgba?\((\d+), (\d+), (\d+)(?:, ([\d.]+))?\)$/);
      if (m && (m[4] === undefined || +m[4] > 0.9)) return [+m[1], +m[2], +m[3]];
    }
    return null;
  }

  function read() {
    const nav = one('#sidebar-navigation'), phone = one('.phone-navigation');
    const base = { type: 'page', lang: root.lang === 'en' ? 'en' : 'bn', dark: root.dataset.theme === 'dark', ground: ground(), path: location.pathname, title: text(one('main h1')) || document.title };
    if (!nav || !phone || root.hasAttribute('data-print-view')) return { ...base, menus: null };
    const groups = all('.nav-group', nav).map(g => ({
      title: text(one('summary span', g)), items: all('a.nav-link', g).map(a => ({ path: short(a.href), title: text(one('span', a)) || text(a), symbol: symbol(short(a.href), g.dataset.area) }))
    })).filter(g => g.items.length);
    const label = s => text(all(`${s} > span`, phone).pop());
    const bar = all('a[href]', phone).map(a => ({ path: short(a.href), title: text([...a.children].pop()), symbol: symbol(short(a.href)) }));
    const badge = one('[data-inbox-count]');
    const known = new Set([...groups.flatMap(g => g.items), ...bar].map(i => i.path.split(/[?#]/)[0]));
    const active = one('a.nav-link.is-active', nav), current = one('a[aria-current]', phone);
    const theme = one('.account-popover [data-theme-choice][aria-pressed="true"]');
    return { ...base, menus: {
      bar, groups, scan: one('[data-scan-camera]') ? label('[data-scan-camera]') : null, menu: label('[data-drawer-toggle]'),
      inbox: badge && !badge.hidden ? text(badge) : null,
      open: active ? short(active.href) : null, openBar: current ? short(current.href) : null,
      back: !known.has(location.pathname) && history.length > 1,
      unit: text(one('.topbar .ctx-unit')), season: text(one('.topbar .ctx-chip-name')), units: options('unit_id'), seasons: options('season_id'),
      name: text(one('.account-popover > strong')),
      account: all('.account-popover > a[href]').map(a => ({ path: short(a.href), title: text(a), symbol: a.pathname === '/profile' ? 'person.crop.circle' : 'checkmark.seal' })),
      signOut: text(one('form[action$="/logout"] button')),
      themes: all('.account-popover [data-theme-choice]').map(b => ({ id: b.dataset.themeChoice, title: text(b).replace(/^[☀☾◐]\s*/, '') })), theme: theme?.dataset.themeChoice || 'system',
      scope: one('#live-status')?.dataset.scope || null
    } };
  }

  let last = '', timer = 0, open = false;
  function post(force) {
    const page = read(), key = JSON.stringify(page);
    if (!page.menus) root.classList.remove('rb-app'); // a page without a menu keeps whatever bars it has
    else {
      root.classList.add('rb-app');
      // Should the sheet ever be refused, the same is done element by element.
      const dock = one('.phone-navigation');
      if (getComputedStyle(dock).display !== 'none') for (const s of [...hide, 'header.topbar > :not(dialog)']) all(s).forEach(n => n.style.setProperty('display', 'none', 'important'));
    }
    if (force || key !== last) { last = key; send(page); }
  }
  const soon = () => { clearTimeout(timer); timer = setTimeout(post, 60); };
  const dialogs = () => { const now = !!one('dialog[open]'); if (now !== open) { open = now; send({ type: 'modal', open }); } };

  function start() {
    post(true);
    for (const name of ['cs:navigated', 'cs:live-updated']) document.addEventListener(name, soon);
    new MutationObserver(soon).observe(root, { attributes: true, attributeFilter: ['data-theme'] });
    new MutationObserver(dialogs).observe(document.body, { subtree: true, attributes: true, attributeFilter: ['open'] });
    all('[data-inbox-count]').slice(0, 1).forEach(n => new MutationObserver(soon).observe(n, { childList: true, characterData: true, subtree: true, attributes: true }));
  }
  // A new page comes in softly instead of jumping. Only fading: moving it would shift the bars that stand still.
  document.addEventListener('cs:navigated', () => {
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches) (one('#live-content') || one('main'))?.animate([{ opacity: 0.35 }, { opacity: 1 }], { duration: 180, easing: 'ease-out' });
  });
  document.readyState === 'loading' ? document.addEventListener('DOMContentLoaded', start) : start();
  addEventListener('pageshow', e => { if (e.persisted) post(true); });

  // What the app's menus ask for. The website's own links and buttons are pressed, so its unsaved-form question, its fast
  // page opening and its security tokens all stay in force.
  window.rbcs = {
    go(path) {
      const to = new URL(path, location.origin);
      if (to.origin !== location.origin) return;
      if (to.pathname === location.pathname && to.search === location.search && !to.hash) return void scrollTo({ top: 0, behavior: 'smooth' });
      const link = all('#sidebar-navigation a[href], .phone-navigation a[href], .account-popover a[href]').find(a => a.href === to.href);
      link ? link.click() : location.assign(to.href);
    },
    fresh() { dispatchEvent(new Event('online')); }, // the website then looks for changes at once
    top() { scrollTo({ top: 0, behavior: 'smooth' }); },
    back() { history.back(); },
    scan() { (one('[data-scan-camera]') || one('[data-scan-open]'))?.click(); },
    choose(name, value) { all(`#context-panel button[name="${name}"]`).find(b => b.value === value)?.click(); },
    theme(value) { all('[data-theme-choice]').find(b => b.dataset.themeChoice === value)?.click(); },
    language(value) { all('.language-switcher button').find(b => b.value === value)?.click(); },
    signOut() { one('form[action$="/logout"] button')?.click(); }
  };
})();
