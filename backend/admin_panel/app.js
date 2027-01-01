(() => {
  const t = (key) => window.AdminI18n.get(key);
  const app = document.getElementById('app');
  const confirmDialog = document.getElementById('confirm-dialog');
  const imageDialog = document.getElementById('image-dialog');
  const imageDialogImage = imageDialog.querySelector('img');
  const demo = new URLSearchParams(window.location.search).get('demo') === '1';
  const statusKeys = { pending: 'pending', approved: 'approved', rejected: 'rejected' };
  const state = {
    token: sessionStorage.getItem('intertaxi_admin_token') || '',
    authDisabled: false,
    screen: 'dashboard',
    list: [],
    reports: [],
    detail: null,
    counts: { pending: 0, approved: 0, rejected: 0 },
    page: 1,
    pages: 1,
    total: 0,
    status: '',
    search: '',
    loading: false,
    error: '',
    actionError: '',
    pendingAction: null,
    imageUrl: '',
    objectUrls: [],
    reason: '',
    showReason: false,
    loginBusy: false,
    loginError: '',
  };

  const mockItems = [
    { id: 'demo-1001', driver_id: 'ronanda-1034', document_type: 'passport', status: 'pending', created_at: '2026-11-20T09:35:00Z' },
    { id: 'demo-1002', driver_id: 'ronanda-2187', document_type: 'driving_license', status: 'pending', created_at: '2026-11-20T08:12:00Z' },
    { id: 'demo-1003', driver_id: 'ronanda-4412', document_type: 'passport', status: 'approved', created_at: '2026-11-19T15:45:00Z' },
    { id: 'demo-1004', driver_id: 'ronanda-9021', document_type: 'driving_license', status: 'rejected', created_at: '2026-11-18T11:02:00Z' },
    { id: 'demo-1005', driver_id: 'ronanda-1570', document_type: 'passport', status: 'pending', created_at: '2026-11-17T17:23:00Z' },
  ];
  state.counts = { pending: 3, approved: 1, rejected: 1 };
  if (!demo && state.token) state.screen = 'dashboard';

  function node(tag, className, text) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text !== undefined) element.textContent = text;
    return element;
  }

  function button(label, action, className = 'button') {
    const element = node('button', className, label);
    element.type = 'button';
    element.dataset.action = action;
    return element;
  }

  function statusPill(status) {
    const key = statusKeys[status] || 'pending';
    return node('span', `status ${status}`, t(key));
  }

  function formattedDate(value) {
    if (!value) return t('notAvailable');
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return t('notAvailable');
    return new Intl.DateTimeFormat('tg-TJ', { dateStyle: 'medium', timeStyle: 'short' }).format(date);
  }

  function documentName(type) {
    if (type === 'passport') return t('documentPassport');
    if (type === 'driving_license') return t('documentLicense');
    return t('unknownDocument');
  }

  function errorText(code) {
    if (code === 'ALREADY_REVIEWED') return t('alreadyReviewed');
    if (code === 'INVALID_CREDENTIALS' || code === 'ADMIN_AUTH_REQUIRED') return t('loginError');
    if (code === 'RATE_LIMITED') return t('loginLimited');
    if (code === 'AUTH_EXPIRED') return t('authExpired');
    return t('loadError');
  }

  async function api(path, options = {}) {
    if (demo) throw new Error('DEMO_NETWORK_DISABLED');
    const headers = new Headers(options.headers || {});
    if (state.token) headers.set('Authorization', `Bearer ${state.token}`);
    if (options.body && !(options.body instanceof FormData)) headers.set('Content-Type', 'application/json');
    const response = await fetch(path, { ...options, headers, cache: 'no-store' });
    const body = await response.json().catch(() => null);
    if (response.status === 401 && path !== '/api/admin/login') {
      clearSession();
      state.screen = 'login';
      state.loginError = t('authExpired');
      render();
    }
    if (!response.ok) {
      const error = body && body.error;
      const code = error && typeof error === 'object' ? error.code : '';
      const failure = new Error(code || 'REQUEST_FAILED');
      failure.code = code;
      failure.status = response.status;
      throw failure;
    }
    if (!body || typeof body !== 'object') throw new Error('INVALID_RESPONSE');
    return body;
  }

  function clearSession() {
    state.token = '';
    sessionStorage.removeItem('intertaxi_admin_token');
  }

  function mockList() {
    let items = mockItems.slice();
    if (state.status) items = items.filter((item) => item.status === state.status);
    if (state.search.trim()) {
      const query = state.search.trim().toLowerCase();
      items = items.filter((item) => item.driver_id.toLowerCase().includes(query));
    }
    return items;
  }

  async function loadList(showLoading = true) {
    state.error = '';
    if (showLoading) {
      state.loading = true;
      renderDashboard();
    }
    try {
      if (demo) {
        const items = mockList();
        state.total = items.length;
        state.pages = Math.max(1, Math.ceil(items.length / 5));
        state.page = Math.min(state.page, state.pages);
        state.list = items.slice((state.page - 1) * 5, state.page * 5);
      } else {
        const params = new URLSearchParams({ page: String(state.page), per_page: '10' });
        if (state.status) params.set('status', state.status);
        if (state.search.trim()) params.set('search', state.search.trim());
        const data = await api(`/api/admin/verifications?${params.toString()}`);
        state.list = Array.isArray(data.items) ? data.items : [];
        state.counts = data.counts || state.counts;
        state.page = Number(data.page) || 1;
        state.pages = Math.max(1, Number(data.pages) || 1);
        state.total = Number(data.total) || 0;
        const complaints = await api('/api/admin/reports');
        state.reports = Array.isArray(complaints.reports) ? complaints.reports : [];
      }
    } catch (error) {
      state.error = error.code === 'ALREADY_REVIEWED' ? t('alreadyReviewed') : t('loadError');
      if (error.status === 401) return;
    } finally {
      state.loading = false;
      renderDashboard();
    }
  }

  function shell() {
    const wrapper = node('div', 'shell');
    const topbar = node('header', 'topbar');
    const brand = node('a', 'brand');
    brand.href = demo ? '/admin/?demo=1' : '/admin/';
    const mark = node('span', 'brand-mark', 'I');
    const name = node('span', 'brand-name', t('brand'));
    brand.append(mark, name);
    topbar.append(brand);
    const end = node('div', 'topbar-end');
    if (demo) end.append(node('span', 'demo-pill', t('demoBadge')));
    if (demo || state.token) end.append(button(t('signOut'), 'logout', 'button text'));
    topbar.append(end);
    wrapper.append(topbar);
    return wrapper;
  }

  function renderLogin() {
    const wrapper = shell();
    const main = node('main', 'login-wrap');
    const card = node('section', 'card login-card');
    card.append(node('h1', '', t('loginTitle')));
    card.append(node('p', 'subtitle', t('loginIntro')));
    if (demo) card.append(node('div', 'notice', t('demoInfo')));
    const form = node('form');
    form.dataset.form = 'login';
    if (state.loginError) form.append(node('div', 'alert', state.loginError));
    const usernameGroup = node('div', 'field');
    const usernameLabel = node('label', '', t('username'));
    usernameLabel.htmlFor = 'login-username';
    const username = node('input', 'input');
    username.id = 'login-username'; username.name = 'username'; username.autocomplete = 'username'; username.required = true; username.placeholder = t('usernamePlaceholder');
    usernameGroup.append(usernameLabel, username);
    const passwordGroup = node('div', 'field');
    const passwordLabel = node('label', '', t('password'));
    passwordLabel.htmlFor = 'login-password';
    const password = node('input', 'input');
    password.id = 'login-password'; password.name = 'password'; password.type = 'password'; password.autocomplete = 'current-password'; password.required = true; password.placeholder = t('passwordPlaceholder');
    passwordGroup.append(passwordLabel, password);
    const submit = node('button', 'button wide', state.loginBusy ? t('loginLoading') : t('login'));
    submit.type = 'submit'; submit.disabled = state.loginBusy;
    form.append(usernameGroup, passwordGroup, submit);
    card.append(form); main.append(card); wrapper.append(main);
    app.replaceChildren(wrapper);
  }

  function renderDashboard() {
    if (!demo && !state.token && !state.authDisabled) { state.screen = 'login'; renderLogin(); return; }
    const wrapper = shell();
    const main = node('main', 'page');
    const heading = node('div', 'page-heading');
    const titleBlock = node('div');
    titleBlock.append(node('h1', '', t('dashboard')), node('p', 'subtitle', t('dashboardIntro')));
    heading.append(titleBlock);
    main.append(heading);
    if (demo) main.append(node('div', 'notice', t('demoInfo')));
    const stats = node('section', 'stats');
    for (const key of ['pending', 'approved', 'rejected']) {
      const card = node('article', 'card stat');
      card.append(node('span', 'stat-label', t(key)), node('strong', 'stat-value', String(Number(state.counts[key]) || 0)));
      stats.append(card);
    }
    main.append(stats);
    const tableCard = node('section', 'card');
    const toolbar = node('div', 'toolbar');
    const search = node('input', 'input');
    search.type = 'search'; search.placeholder = t('searchPlaceholder'); search.setAttribute('aria-label', t('search')); search.value = state.search; search.dataset.search = 'true';
    const filter = node('select', 'input');
    filter.setAttribute('aria-label', t('status')); filter.dataset.filter = 'true';
    const options = [['', t('allStatuses')], ['pending', t('pending')], ['approved', t('approved')], ['rejected', t('rejected')]];
    for (const [value, label] of options) {
      const option = node('option', '', label); option.value = value; if (state.status === value) option.selected = true; filter.append(option);
    }
    toolbar.append(search, filter); tableCard.append(toolbar);
    if (state.loading && !state.list.length) {
      tableCard.append(stateView('loading', t('loading')));
    } else if (state.error) {
      const errorState = stateView('error', state.error);
      errorState.append(button(t('retry'), 'retry', 'button secondary'));
      tableCard.append(errorState);
    } else if (!state.list.length) {
      const empty = stateView('empty', t('empty'));
      empty.append(node('span', '', t('emptyHint'))); tableCard.append(empty);
    } else {
      const scroll = node('div', 'table-scroll');
      const table = node('table');
      const head = node('thead'); const headerRow = node('tr');
      for (const key of ['driver', 'documentType', 'status', 'submitted', '']) headerRow.append(node('th', '', key ? t(key) : ''));
      head.append(headerRow); table.append(head);
      const body = node('tbody');
      for (const item of state.list) {
        const row = node('tr');
        row.append(node('td', 'driver-id', item.driver_id || t('notAvailable')));
        row.append(node('td', '', documentName(item.document_type)));
        const statusCell = node('td'); statusCell.append(statusPill(item.status)); row.append(statusCell);
        row.append(node('td', '', formattedDate(item.created_at)));
        const actionCell = node('td');
        const open = button(t('openDetails'), 'open-detail', 'row-action'); open.dataset.id = item.id;
        actionCell.append(open); row.append(actionCell); body.append(row);
      }
      table.append(body); scroll.append(table); tableCard.append(scroll);
      const footer = node('footer', 'table-footer');
      footer.append(node('span', '', `${state.total} ${t('count')}`));
      const pagination = node('div', 'pagination');
      const previous = button(t('previous'), 'previous', 'button secondary'); previous.disabled = state.page <= 1;
      const pageLabel = node('span', '', `${t('page')} ${state.page} ${t('of')} ${state.pages}`);
      const next = button(t('next'), 'next', 'button secondary'); next.disabled = state.page >= state.pages;
      pagination.append(previous, pageLabel, next); footer.append(pagination); tableCard.append(footer);
    }
    main.append(tableCard, reportsCard()); wrapper.append(main); app.replaceChildren(wrapper);
  }

  function reportsCard() {
    const card = node('section', 'card');
    const title = node('div', 'toolbar');
    title.append(node('h2', '', t('reports')));
    card.append(title);
    if (!state.reports.length) {
      card.append(stateView('empty', t('noReports')));
      return card;
    }
    const scroll = node('div', 'table-scroll');
    const table = node('table');
    const head = node('thead'); const headerRow = node('tr');
    for (const key of ['reportedUser', 'reportReason', 'reporter', 'submitted']) headerRow.append(node('th', '', t(key)));
    head.append(headerRow); table.append(head);
    const body = node('tbody');
    const who = (person, uid) => [person?.name, person?.phone].filter(Boolean).join(' · ') || uid;
    for (const item of state.reports) {
      const row = node('tr');
      row.append(node('td', 'driver-id', who(item.reported, item.reported_uid)));
      const reason = t(`reason_${item.reason}`);
      row.append(node('td', '', item.note ? `${reason}: ${item.note}` : reason));
      row.append(node('td', '', who(item.reporter, item.reporter_uid)));
      row.append(node('td', '', formattedDate(item.created_at)));
      body.append(row);
    }
    table.append(body); scroll.append(table); card.append(scroll);
    return card;
  }

  function stateView(kind, message) {
    const view = node('div', 'state');
    if (kind === 'loading') view.append(node('span', 'spinner'));
    view.append(node('span', '', message));
    return view;
  }

  async function detailData(id) {
    if (demo) {
      const item = mockItems.find((entry) => entry.id === id);
      return item ? { ...item, document_image_url: '', selfie_image_url: '' } : null;
    }
    const data = await api(`/api/admin/verifications/${encodeURIComponent(id)}`);
    return data.verification || null;
  }

  async function openDetail(id) {
    releaseImageUrls();
    state.screen = 'detail'; state.detail = null; state.error = ''; state.actionError = ''; state.imageUrl = ''; state.reason = ''; state.showReason = false;
    renderDetail();
    try {
      state.detail = await detailData(id);
      if (!state.detail) throw new Error('NOT_FOUND');
      renderDetail();
      loadDetailImages(state.detail);
    } catch (error) {
      state.error = error.code === 'ALREADY_REVIEWED' ? t('alreadyReviewed') : t('loadError');
      renderDetail();
    }
  }

  function renderDetail() {
    if (!demo && !state.token && !state.authDisabled) { state.screen = 'login'; renderLogin(); return; }
    const wrapper = shell(); const main = node('main', 'page');
    const back = button(`‹  ${t('backToList')}`, 'back', 'button text');
    main.append(back);
    const heading = node('div', 'page-heading'); heading.style.marginTop = '20px';
    const titleBlock = node('div'); titleBlock.append(node('h1', '', t('details')));
    if (state.detail) titleBlock.append(node('p', 'subtitle', `${t('driverId')}: ${state.detail.driver_id || t('notAvailable')}`));
    heading.append(titleBlock);
    if (state.detail) heading.append(statusPill(state.detail.status));
    main.append(heading);
    if (demo) main.append(node('div', 'notice', t('demoInfo')));
    if (state.error) {
      const errorState = stateView('error', state.error); errorState.append(button(t('backToList'), 'back', 'button secondary')); main.append(errorState);
    } else if (!state.detail) {
      main.append(stateView('loading', t('loadingDetails')));
    } else {
      const card = node('section', 'card details-card');
      if (state.actionError) card.append(node('div', 'alert', state.actionError));
      const meta = node('div', 'detail-meta');
      meta.append(metaItem(t('driverId'), state.detail.driver_id || t('notAvailable')));
      meta.append(metaItem(t('driverName'), state.detail.driver_name || t('notAvailable')));
      meta.append(metaItem(t('driverPhone'), state.detail.driver_phone || t('notAvailable')));
      meta.append(metaItem(t('documentType'), documentName(state.detail.document_type)));
      meta.append(metaItem(t('submitted'), formattedDate(state.detail.created_at)));
      card.append(meta);
      const photos = node('div', 'photos');
      photos.append(photoCard(t('documentPhoto'), 'document', state.detail));
      photos.append(photoCard(t('selfiePhoto'), 'selfie', state.detail));
      card.append(photos);
      if (state.detail.status === 'pending') {
        const actionBar = node('div', 'action-bar');
        actionBar.append(button(t('reject'), 'start-reject', 'button danger'), button(t('approve'), 'start-approve', 'button'));
        card.append(actionBar);
        if (state.showReason) card.append(reasonForm());
      }
      const dangerBar = node('div', 'action-bar');
      dangerBar.append(button(t('deleteDriver'), 'start-delete', 'button danger'));
      card.append(dangerBar);
      main.append(card);
    }
    wrapper.append(main); app.replaceChildren(wrapper);
  }

  function metaItem(label, value) {
    const item = node('div'); item.append(node('span', 'meta-label', label), node('span', 'meta-value', value)); return item;
  }

  function photoCard(label, kind, item) {
    const card = node('section', 'photo-card');
    const head = node('div', 'photo-head'); head.append(node('span', '', label));
    const zoom = button(t('enlargeImage'), `zoom-${kind}`, 'button text');
    head.append(zoom); card.append(head);
    const preview = node('div', 'photo-preview'); preview.dataset.photo = kind;
    preview.append(node('span', 'photo-placeholder', t('loadingImage')));
    preview.dataset.id = item.id;
    card.append(preview);
    return card;
  }

  function demoImage(kind, item) {
    const fill = kind === 'document' ? '#e8d8b8' : '#d7ebe6';
    const label = kind === 'document' ? t('documentPhoto') : t('selfiePhoto');
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="720" height="460" viewBox="0 0 720 460"><rect width="720" height="460" fill="#eff3f4"/><rect x="94" y="52" width="532" height="356" rx="24" fill="${fill}"/><circle cx="360" cy="176" r="65" fill="#c48d6b"/><path d="M220 360c18-91 85-135 140-135s122 44 140 135" fill="#678a85"/><text x="360" y="390" text-anchor="middle" font-family="Arial" font-size="22" fill="#62717a">${label} · ${item.id}</text></svg>`;
    return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
  }

  async function loadDetailImages(item) {
    const previews = app.querySelectorAll('.photo-preview');
    for (const preview of previews) {
      const kind = preview.dataset.photo;
      let source;
      try {
        if (demo) source = demoImage(kind, item);
        else {
          const response = await fetch(`/api/admin/verifications/${encodeURIComponent(item.id)}/images/${kind}`, {
            headers: { Authorization: `Bearer ${state.token}` }, cache: 'no-store',
          });
          if (!response.ok) throw new Error('IMAGE_UNAVAILABLE');
          source = URL.createObjectURL(await response.blob());
          state.objectUrls.push(source);
        }
      } catch (_) {
        if (state.detail && state.detail.id === item.id) preview.replaceChildren(node('span', 'photo-placeholder', t('cannotLoadImage')));
        continue;
      }
      if (!state.detail || state.detail.id !== item.id) { if (!demo) URL.revokeObjectURL(source); continue; }
      const image = node('img'); image.src = source; image.alt = kind === 'document' ? t('documentPhoto') : t('selfiePhoto');
      preview.replaceChildren(image);
      preview.onclick = () => showImage(source, image.alt);
    }
  }

  function showImage(src, alt) {
    state.imageUrl = src;
    imageDialogImage.src = src;
    imageDialogImage.alt = alt;
    imageDialog.querySelector('[data-action="close-image"]').setAttribute('aria-label', t('closeImage'));
    imageDialog.querySelector('[data-action="fullscreen-image"]').textContent = t('fullscreen');
    if (!imageDialog.open) imageDialog.showModal();
  }

  function releaseImageUrls() {
    for (const url of state.objectUrls) URL.revokeObjectURL(url);
    state.objectUrls = [];
    state.imageUrl = '';
  }

  function reasonForm() {
    const section = node('section', 'reason-section');
    section.append(node('h3', '', t('reason')));
    section.append(node('p', 'subtitle', t('reasonHint')));
    const presets = node('div', 'reason-presets');
    for (const [value, key] of [['blur', 'presetBlur'], ['expired', 'presetExpired'], ['face', 'presetFace']]) {
      const preset = button(t(key), 'preset', 'preset'); preset.dataset.reason = value; presets.append(preset);
    }
    const area = node('textarea', 'input'); area.maxLength = 500; area.minLength = 3; area.dataset.reasonInput = 'true'; area.value = state.reason; area.placeholder = t('reasonHint');
    section.append(presets, area, button(t('reject'), 'confirm-reject', 'button danger'));
    return section;
  }

  function showConfirm(action) {
    state.pendingAction = action;
    confirmDialog.replaceChildren();
    const title = action === 'approve' ? t('approveQuestion') : t('rejectQuestion');
    const body = { approve: t('approveQuestion'), delete: t('deleteQuestion') }[action] || state.reason;
    confirmDialog.append(node('h2', '', t('confirm')), node('p', '', body));
    const actions = node('div', 'dialog-actions');
    actions.append(button(t('cancel'), 'cancel-confirm', 'button secondary'));
    actions.append(button(t('confirm'), 'confirm-action', action === 'approve' ? 'button' : 'button danger'));
    confirmDialog.append(actions);
    confirmDialog.dataset.actionTitle = title;
    confirmDialog.showModal();
  }

  async function performReview() {
    const action = state.pendingAction; state.pendingAction = null; confirmDialog.close();
    if (!state.detail || !action) return;
    state.actionError = ''; renderDetail();
    try {
      if (action === 'delete') {
        if (demo) {
          const index = mockItems.findIndex((entry) => entry.id === state.detail.id);
          if (index >= 0) mockItems.splice(index, 1);
        } else {
          await api(`/api/admin/drivers/${encodeURIComponent(state.detail.driver_id)}`, { method: 'DELETE' });
        }
      } else if (demo) {
        const item = mockItems.find((entry) => entry.id === state.detail.id);
        if (item) item.status = action === 'approve' ? 'approved' : 'rejected';
        state.counts = { pending: 2, approved: 2, rejected: 1 };
      } else {
        await api(`/api/admin/verifications/${encodeURIComponent(state.detail.id)}/${action}`, {
          method: 'POST', body: action === 'reject' ? JSON.stringify({ reason: state.reason.trim() }) : undefined,
        });
      }
      releaseImageUrls(); state.screen = 'dashboard'; state.detail = null; state.page = 1;
      await loadList();
    } catch (error) {
      state.actionError = error.code === 'ALREADY_REVIEWED' ? t('alreadyReviewed') : t('actionError');
      renderDetail();
    }
  }

  let searchTimer;
  app.addEventListener('input', (event) => {
    if (event.target.matches('[data-search]')) {
      state.search = event.target.value;
      state.page = 1;
      clearTimeout(searchTimer);
      searchTimer = setTimeout(() => loadList(false), 280);
    } else if (event.target.matches('[data-reason-input]')) {
      state.reason = event.target.value;
    }
  });

  app.addEventListener('change', (event) => {
    if (event.target.matches('[data-filter]')) {
      state.status = event.target.value; state.page = 1; loadList();
    }
  });

  app.addEventListener('submit', async (event) => {
    if (!event.target.matches('[data-form="login"]')) return;
    event.preventDefault();
    const form = new FormData(event.target);
    state.loginError = ''; state.loginBusy = true; renderLogin();
    try {
      if (demo) {
        state.token = 'demo-session';
      } else {
        const result = await api('/api/admin/login', {
          method: 'POST', body: JSON.stringify({ username: form.get('username'), password: form.get('password') }),
        });
        if (!result.access_token) throw new Error('INVALID_RESPONSE');
        state.token = result.access_token;
        sessionStorage.setItem('intertaxi_admin_token', state.token);
      }
      state.screen = 'dashboard'; state.page = 1;
      await loadList();
    } catch (error) {
      state.loginError = errorText(error.code);
    } finally {
      state.loginBusy = false;
      if (state.screen === 'login') renderLogin();
    }
  });

  app.addEventListener('click', async (event) => {
    const target = event.target.closest('[data-action]');
    if (!target) return;
    const action = target.dataset.action;
    if (action === 'logout') {
      releaseImageUrls(); clearSession(); state.screen = 'login'; state.loginError = ''; state.detail = null; renderLogin();
    } else if (action === 'retry') loadList();
    else if (action === 'next' || action === 'previous') {
      state.page += action === 'next' ? 1 : -1; loadList();
    } else if (action === 'open-detail') openDetail(target.dataset.id);
    else if (action === 'back') { releaseImageUrls(); state.screen = 'dashboard'; state.detail = null; loadList(); }
    else if (action === 'start-approve') showConfirm('approve');
    else if (action === 'start-delete') showConfirm('delete');
    else if (action === 'start-reject') {
      state.showReason = true;
      renderDetail();
      const area = app.querySelector('[data-reason-input]'); if (area) area.focus();
    } else if (action === 'preset') {
      const values = { blur: t('presetBlur'), expired: t('presetExpired'), face: t('presetFace') };
      state.reason = values[target.dataset.reason] || '';
      state.showReason = true;
      renderDetail();
      const area = app.querySelector('[data-reason-input]'); if (area) { area.value = state.reason; area.focus(); }
    } else if (action === 'confirm-reject') {
      const area = app.querySelector('[data-reason-input]'); state.reason = area ? area.value : state.reason;
      if (state.reason.trim().length < 3) { state.actionError = t('reasonShort'); renderDetail(); return; }
      if (state.reason.trim().length > 500) { state.actionError = t('reasonLong'); renderDetail(); return; }
      showConfirm('reject');
    } else if (action === 'confirm-action') performReview();
  });

  confirmDialog.addEventListener('click', (event) => {
    const target = event.target.closest('[data-action]');
    if (!target) return;
    if (target.dataset.action === 'cancel-confirm') confirmDialog.close();
    if (target.dataset.action === 'confirm-action') performReview();
  });

  imageDialog.addEventListener('click', (event) => {
    const target = event.target.closest('[data-action]');
    if (!target) return;
    if (target.dataset.action === 'close-image') imageDialog.close();
    if (target.dataset.action === 'fullscreen-image' && imageDialog.requestFullscreen) imageDialog.requestFullscreen();
  });
  imageDialog.addEventListener('close', () => {
    state.imageUrl = '';
  });

  function render() {
    document.title = t('title');
    if (state.screen === 'login') renderLogin();
    else if (state.screen === 'detail') renderDetail();
    else renderDashboard();
  }

  async function initialize() {
    if (!demo) {
      try {
        const mode = await api('/api/admin/auth-mode');
        state.authDisabled = mode.auth_disabled === true;
      } catch (_) {
        state.authDisabled = false;
      }
      if (state.authDisabled) state.screen = 'dashboard';
    }
    render();
    if (state.screen === 'dashboard') loadList();
  }

  initialize();
})();
