(() => {
  const { t, diagnostic } = window.aaiLiveUi;
  const translations = [];

  function localize(element, property, en, cs) {
    const apply = () => element[property] = t(en, cs);
    translations.push(apply);
    apply();
    return element;
  }

  const projectStatus = document.getElementById('project-status');
  const board = document.getElementById('draft-body');
  const inbox = document.getElementById('intake-body');
  let capability = document.body.dataset.capability;
  const agentNames = { codex: 'Codex', claude: 'Claude Code', gemini: 'Gemini CLI' };
  const phases = () => ({
    intake: t('Intake', 'Příjem zadání'), planning: t('Planning', 'Plánování'), preparation: t('Preparation', 'Příprava'),
    implementation: t('Implementation', 'Implementace'), validation: t('Validation', 'Validace'), code_review: t('Code review', 'Kontrola kódu'),
    remediation: t('Remediation', 'Opravy'), closed: t('Closed', 'Uzavřeno'),
  });
  const states = () => ({
    assigned: t('Assigned', 'Přiřazeno'), starting: t('Agent is reading the draft', 'Agent čte zadání'), intake: t('AAI is looking for a rule', 'AAI dohledává pravidlo'),
    waiting: t('Waiting for a decision', 'Čeká na rozhodnutí'), finishing: t('Rule saved', 'Pravidlo uloženo'), paused: t('Paused', 'Pozastaveno'),
    interrupted: t('Run interrupted', 'Běh přerušen'), blocked: t('Blocked', 'Blokováno'), error: t('Error', 'Chyba'), failed: t('Error', 'Chyba'),
    cancelled: t('Cancelled', 'Zrušeno'), 'handed-over': t('Handed over', 'Předáno jinam'), moved: t('Moved', 'Přesunuto'),
  });
  const groups = () => [
    { id: 'waiting', label: t('Needs your decision', 'Čeká na tebe') },
    { id: 'active', label: t('In progress', 'Rozpracované') },
    { id: 'pull-request', label: t('Pull requests', 'Pull requesty') },
    { id: 'draft', label: t('Drafts', 'Drafty') },
    { id: 'local-draft', label: t('Local drafts', 'Lokální drafty') },
    { id: 'blocked', label: t('Interrupted and blocked', 'Přerušené a blokované') },
    { id: 'done', label: t('Done', 'Dokončené') },
    { id: 'agent-runs', label: t('Agent runs', 'Běhy agentů') },
  ];
  const boardGroup = task => Object.prototype.hasOwnProperty.call(task, 'documentStatus')
    ? task.documentStatus || (task.run ? 'agent-runs' : null)
    : task.status === 'running' ? 'active' : task.status;
  function operationalMatch(task, group) {
    if (group === 'waiting') return task.attention === 'waiting' || task.status === 'waiting';
    if (group === 'blocked') return task.attention === 'blocked' || task.status === 'blocked';
    if (group === 'pull-request') {
      const pr = currentPr(task);
      return !!pr && (pr.state === 'OPEN' || !pr.state && boardGroup(task) !== 'done');
    }
    return false;
  }
  const pending = new Set();
  const selections = new Map();
  const checkedPrs = new Map();
  const openedGroups = new Set();
  const writtenAnswers = new Map();
  const recentCount = 5;
  const historyPageSize = 25;
  let historyLimit = historyPageSize;
  let activeGroup = 'all';
  let activeCheckout = '';
  let search = '';
  let project;
  let boardSnapshot = '';
  let inboxSnapshot = '';
  let loading = false;
  let refreshRequested = false;

  function node(tag, text, cls) {
    const el = document.createElement(tag);
    if (text !== undefined && text !== null) el.textContent = text;
    if (cls) el.className = cls;
    return el;
  }

  function button(label, handler, cls = 'control-button') {
    const el = node('button', label, cls);
    el.type = 'button';
    el.addEventListener('click', handler);
    return el;
  }

  function status(text = '', error = false) {
    projectStatus.textContent = text;
    projectStatus.classList.toggle('control-error', error);
  }

  function externalLink(value, label) {
    let url;
    try { url = new URL(value); } catch { return null; }
    if (!['https:', 'http:'].includes(url.protocol)) return null;
    const link = node('a', label, 'control-link');
    link.href = url.href;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    return link;
  }

  function taskKey(task) {
    return JSON.stringify([task.worktree ?? '', task.ref]);
  }

  function taskArguments(task) {
    return task.worktree ? { worktree: task.worktree, ref: task.ref } : { ref: task.ref };
  }

  function displayAgent(id, agents = project?.agents ?? []) {
    return agents.find(agent => agent.id === id)?.label || agentNames[id] || id || t('Unassigned agent', 'Nepřiřazený agent');
  }

  function checkoutLabel(id) {
    return project?.worktrees.find(item => item.id === id)?.label || id || t('Current checkout', 'Aktuální checkout');
  }

  function phaseLabel(value) {
    return phases()[value] || value;
  }

  function runStatus(task) {
    if (task.documentStatus === 'done') return t('Done', 'Dokončené');
    const run = task.run;
    if (run?.state === 'done') return run.mode === 'ship' ? t('Handed off for review', 'Předáno k review') : t('Intake complete', 'Příjem zadání dokončen');
    return states()[run?.state] || phaseLabel(task.phase || run?.phase) || groups().find(group => group.id === boardGroup(task))?.label || t('Status unavailable', 'Stav není k dispozici');
  }

  function normalize(data) {
    const legacy = task => ({
      ...task,
      status: task.run?.state === 'waiting' ? 'waiting' :
        task.run?.state === 'done' ? 'done' :
          ['error', 'failed', 'interrupted', 'paused'].includes(task.run?.state) ? 'blocked' :
            task.run && task.run.state !== 'assigned' ? 'running' : 'draft',
    });
    return {
      agents: data.agents ?? [],
      worktrees: data.worktrees ?? [],
      tasks: data.tasks ?? (data.drafts ?? []).map(legacy),
      decisions: data.decisions ?? [],
      indexes: data.indexes ?? [],
    };
  }

  async function request(route, body, reconnect = true) {
    const headers = { 'x-aai-live-token': capability };
    const options = { cache: 'no-store', headers };
    if (body !== undefined) {
      options.method = 'POST';
      headers['content-type'] = 'application/json';
      options.body = JSON.stringify(body);
    }
    const response = await fetch(route, options);
    if (response.status === 403 && reconnect && route === '/project' && body === undefined) {
      // A restarted local server issues a new capability. Refresh the read
      // without reloading the panel or replaying a write from the old session.
      const page = await fetch('/', { cache: 'no-store' });
      const html = page.ok && new DOMParser().parseFromString(await page.text(), 'text/html');
      const next = html?.body?.dataset.capability;
      if (/^[a-f0-9]{64}$/.test(next ?? '') && next !== capability) {
        capability = next;
        return request(route, body, false);
      }
    }
    const value = await response.json();
    if (!response.ok) throw new Error(value.error || t('The action failed.', 'Akce se nezdařila.'));
    return value;
  }

  async function act(control, route, body, key, onSuccess, localStatus = status) {
    if (pending.has(key)) return;
    pending.add(key);
    const wasDisabled = control.disabled;
    control.disabled = true;
    localStatus(t('Working…', 'Zpracovávám…'));
    try {
      const result = await request(route, body);
      onSuccess?.(result);
      localStatus('');
    } catch (error) {
      localStatus(diagnostic(error.message), true);
    } finally {
      pending.delete(key);
      control.disabled = wasDisabled;
      void poll(true);
    }
  }

  function field(en, cs, input) {
    const wrapper = node('label', undefined, 'control-field');
    wrapper.append(localize(node('span'), 'textContent', en, cs), input);
    return wrapper;
  }

  function checkoutOptions(select, all = false) {
    const previous = select.value;
    select.replaceChildren();
    if (all) select.append(new Option(t('All checkouts', 'Všechny checkouty'), ''));
    for (const checkout of project.worktrees) select.append(new Option(checkout.label || checkout.id, checkout.id));
    if ([...select.options].some(option => option.value === previous)) select.value = previous;
  }

  const shell = node('div', undefined, 'control-center');
  const header = node('div', undefined, 'control-board-header');
  const heading = node('div');
  heading.append(localize(node('h2', null, 'control-heading'), 'textContent', 'Control center', 'Řídicí centrum'));
  const checkoutSummary = node('p', '', 'control-subtitle');
  heading.append(checkoutSummary);
  const newDraft = node('details', undefined, 'control-create');
  newDraft.append(localize(node('summary', null, 'control-button control-primary'), 'textContent', '+ New draft', '+ Nový draft'));
  const draftForm = node('form', undefined, 'control-create-form');
  const draftTitle = node('input');
  draftTitle.maxLength = 120;
  draftTitle.required = true;
  const draftDescription = node('textarea');
  draftDescription.rows = 4;
  draftDescription.required = true;
  draftDescription.maxLength = 6000;
  const draftCheckout = node('select');
  const submitDraft = localize(node('button', null, 'control-button control-primary'), 'textContent', 'Create draft', 'Vytvořit draft');
  submitDraft.type = 'submit';
  draftForm.append(field('Title', 'Název', draftTitle), field('Description', 'Zadání', draftDescription), field('Checkout', 'Checkout', draftCheckout), submitDraft);
  draftForm.addEventListener('submit', event => {
    event.preventDefault();
    void act(submitDraft, '/project/create', {
      worktree: draftCheckout.value, title: draftTitle.value.trim(), description: draftDescription.value.trim(),
    }, 'new-draft', () => {
      draftTitle.value = '';
      draftDescription.value = '';
      newDraft.open = false;
      activeGroup = 'local-draft';
      search = '';
      searchInput.value = '';
    });
  });
  newDraft.append(draftForm);
  const controls = node('div', undefined, 'control-board-controls');
  const skillsButton = localize(button('', () => openSkills()), 'textContent', 'Run a skill', 'Spustit skill');
  skillsButton.disabled = true;
  const updateBadge = localize(button('', () => {
    const checkout = activeCheckout || project?.worktrees[0]?.id;
    openSkills({ checkout, skill: 'aai-update' });
  }, 'control-button control-update-notice'), 'textContent', 'AAI update available', 'Dostupná aktualizace AAI');
  updateBadge.hidden = true;
  controls.append(updateBadge, skillsButton, newDraft);
  header.append(heading, controls);

  const stats = node('div', undefined, 'control-metrics');
  localize(stats, 'ariaLabel', 'Project summary', 'Souhrn projektu');
  const toolbar = node('div', undefined, 'control-toolbar');
  const filters = node('div', undefined, 'control-filters');
  localize(filters, 'ariaLabel', 'Task status', 'Stav úlohy');
  const searchInput = node('input', undefined, 'control-search');
  searchInput.type = 'search';
  localize(searchInput, 'placeholder', 'Search by title or ID', 'Hledat název nebo ID');
  localize(searchInput, 'ariaLabel', 'Search by title or ID', 'Hledat název nebo ID');
  searchInput.addEventListener('input', () => { search = searchInput.value.trim(); historyLimit = historyPageSize; renderBoard(); });
  const checkoutSelect = node('select');
  localize(checkoutSelect, 'ariaLabel', 'Filter by checkout', 'Filtrovat checkout');
  checkoutSelect.addEventListener('change', () => {
    activeCheckout = checkoutSelect.value;
    historyLimit = historyPageSize;
    if (activeCheckout) draftCheckout.value = activeCheckout;
    renderBoardUpdate();
    void loadBoardUpdateDiscovery();
    renderBoard();
  });
  toolbar.append(filters, checkoutSelect, searchInput);
  const agentList = document.getElementById('panel-agents');
  const groupHost = node('div', undefined, 'control-groups');
  shell.append(header, stats, toolbar, groupHost);
  board.replaceChildren(shell);

  const existingProjectHeading = document.querySelector('#project > h2');
  if (existingProjectHeading) existingProjectHeading.hidden = true;

  function selectGroup(group) {
    activeGroup = group;
    historyLimit = historyPageSize;
    renderBoard();
  }

  function metric(label, count, group) {
    const el = button('', () => selectGroup(group), 'control-metric');
    el.classList.add(`control-tone-${group}`);
    el.setAttribute('aria-pressed', String(activeGroup === group));
    el.append(node('span', label), node('strong', count));
    return el;
  }

  function renderAgents(agents) {
    agentList.replaceChildren();
    for (const agent of agents) {
      const label = displayAgent(agent.id, agents);
      const note = agent.available
        ? (agent.actions?.length ? agent.actions.map(action => action === 'ship' ? 'aai-ship' : t('Intake', 'Příjem zadání')).join(' · ') : t('Intake', 'Příjem zadání'))
        : (agent.reasonCode === 'unsupported-launcher'
          ? t('This launcher cannot receive AAI arguments safely.', 'Tento spouštěč AAI neumí bezpečně předat argumenty.')
          : agent.detected ? t('No dashboard launcher', 'Panel klienta neumí spustit')
            : t('Client not found in this environment', 'Klient se v tomto prostředí nenašel'));
      const detections = [
        agent.cli && t('CLI found', 'CLI nalezeno'),
        agent.desktop && t('Desktop app found', 'Desktopová aplikace nalezena'),
        note,
      ].filter(Boolean);
      const row = node('div', undefined, 'control-agent-row');
      row.append(node('strong', label), node('span', detections.join(' · '), agent.available ? 'control-available' : 'control-secondary'));
      agentList.append(row);
    }
  }

  function progress(task) {
    const value = task.progress;
    const done = value?.done;
    const total = value?.total;
    if (!Number.isInteger(total) || total < 1 || !Number.isInteger(done) || done < 0 || done > total) return null;
    const bar = node('progress', undefined, 'control-progress');
    bar.max = total;
    bar.value = done;
    const label = `${t('Criteria', 'Kritéria')} ${done} / ${total}`;
    bar.setAttribute('aria-label', label);
    const area = node('div', undefined, 'control-progress-block');
    area.append(node('span', label), bar);
    return area;
  }

  function currentPr(task) {
    return checkedPrs.get(taskKey(task)) || task.pr;
  }

  function updatePr(task, value) {
    if (value) checkedPrs.set(taskKey(task), value);
  }

  function ciLabel(value) {
    if (!value) return t('Unverified', 'Zatím neověřeno');
    if (Array.isArray(value)) {
      if (!value.length) return t('No recorded checks', 'Bez zaznamenaných kontrol');
      const outcomes = value.map(item => String(item.conclusion || item.state || item.status || '').toUpperCase());
      if (outcomes.some(item => ['FAILURE', 'FAILED', 'ERROR', 'TIMED_OUT', 'CANCELLED', 'ACTION_REQUIRED'].includes(item))) return t('A check failed', 'Některá kontrola selhala');
      if (outcomes.every(item => ['SUCCESS', 'SKIPPED', 'NEUTRAL'].includes(item)) && outcomes.includes('SUCCESS')) return t('Checks passed', 'Kontroly prošly');
      if (outcomes.every(item => ['SKIPPED', 'NEUTRAL'].includes(item))) return t('Checks skipped or neutral', 'Kontroly byly přeskočeny nebo jsou neutrální');
      return t('Waiting for checks', 'Čeká na výsledek kontrol');
    }
    const label = typeof value === 'string' ? value : value.label || value.status || value.conclusion;
    return ({
      success: t('Passed', 'Prošlo'), pass: t('Passed', 'Prošlo'), passed: t('Passed', 'Prošlo'), failure: t('Failed', 'Selhalo'), fail: t('Failed', 'Selhalo'),
      failed: t('Failed', 'Selhalo'), pending: t('Pending', 'Čeká'), in_progress: t('Running', 'Probíhá'), running: t('Running', 'Probíhá'),
      completed: t('Completed', 'Dokončeno'), unknown: t('Unverified', 'Zatím neověřeno'), skipped: t('Skipped', 'Přeskočeno'),
    })[String(label).toLowerCase()] || label || t('Unverified', 'Zatím neověřeno');
  }

  function renderPr(task, pr = currentPr(task), detailed = false, localStatus = status) {
    const section = node('div', undefined, 'control-pr');
    const label = pr?.number ? `PR #${pr.number}` : 'Pull request';
    const url = externalLink(pr?.url, label);
    section.append(url || node('strong', label));
    if (pr?.head) section.append(node('code', pr.head.slice(0, 10), 'control-sha'));
    const prState = String(pr?.state || '').toLowerCase();
    const meta = node('div', undefined, 'control-pr-status');
    if (prState === 'merged') {
      meta.append(node('span', `${t('Merged', 'Začleněno')}${pr.mergeCommit ? ` · ${pr.mergeCommit.slice(0, 10)}` : ''}`));
      meta.append(node('span', `${t('Post-merge CI', 'CI po začlenění')} · ${ciLabel(pr.postMergeCi)}`));
    } else {
      meta.append(node('span', `CI · ${ciLabel(pr?.checks)}`));
      if (pr?.review) {
        const review = String(typeof pr.review === 'string' ? pr.review : pr.review.status || '');
        meta.append(node('span', `${t('Review', 'Kontrola kódu')} · ${({ APPROVED: t('Approved', 'Schváleno'), CHANGES_REQUESTED: t('Changes requested', 'Vyžaduje změny'), REVIEW_REQUIRED: t('Pending', 'Čeká') })[review] || review}`));
      }
    }
    section.append(meta);
    if (detailed) {
      for (const [title, source] of [[t('Branch checks', 'Kontroly větve'), pr?.checks], [t('Post-merge checks', 'Kontroly po začlenění'), pr?.postMergeCi]]) {
        if (!source?.runs?.length) continue;
        const checks = node('details', undefined, 'control-pr-checks');
        const list = evidenceList(source.runs, '', (row, run) => {
          row.append(externalLink(run.url, run.name) || node('strong', run.name),
            node('span', evidenceStatus(run.conclusion || run.status), 'control-state'));
        });
        checks.append(node('summary', title), list);
        section.append(checks);
      }
    }
    const actions = node('div', undefined, 'control-actions');
    const refresh = button(t('Refresh PR status', 'Ověřit stav PR'), () => {
      void act(refresh, '/project/pr/status', { ...taskArguments(task), number: pr?.number }, taskKey(task),
        result => {
          updatePr(task, result.pr);
          if (result.pr) section.replaceWith(renderPr(task, result.pr, detailed, localStatus));
        }, localStatus);
    });
    actions.append(refresh);
    if (prState === 'open' && Number.isInteger(pr.number) && /^[a-f0-9]{40,64}$/i.test(pr.head || '')) {
      actions.append(button(t('Review merge', 'Připravit merge'), () => confirmMerge(task, pr), 'control-button control-secondary-button'));
    }
    section.append(actions);
    return section;
  }

  function assignActions(task, row, agents) {
    if (!['draft', 'local-draft'].includes(boardGroup(task)) || (task.run && task.run.state !== 'assigned')) return;
    const key = taskKey(task);
    const run = task.run;
    const actions = node('div', undefined, 'control-actions');
    const select = node('select');
    select.setAttribute('aria-label', `${t('Agent for', 'Agent pro')} ${task.title}`);
    for (const agent of agents.filter(item => item.available)) {
      select.append(new Option(displayAgent(agent.id), agent.id));
    }
    if (!select.options.length) {
      row.append(node('p', t('No agent available. See Settings.', 'Žádný agent není dostupný. Podrobnosti jsou v Nastavení.'), 'control-secondary'));
      return;
    }
    select.value = selections.get(key) || run?.agent || agents.find(agent => agent.available)?.id || '';
    select.addEventListener('change', () => {
      selections.set(key, select.value);
      assign.disabled = !select.value || select.value === run?.agent;
      for (const start of starts) start.disabled = select.value !== run?.agent;
    });
    const assign = button(t('Assign', 'Přiřadit'), () => {
      void act(assign, '/project/assign', { ...taskArguments(task), agent: select.value }, key);
    });
    assign.disabled = !select.value || select.value === run?.agent;
    actions.append(select, assign);
    const starts = [];
    if (run) {
      const agent = agents.find(item => item.id === run.agent);
      const availableActions = agent?.actions ?? ['intake'];
      for (const mode of ['intake', 'ship']) {
        if (!availableActions.includes(mode)) continue;
        const start = button(mode === 'ship' ? t('Run aai-ship', 'Spustit aai-ship') : t('Start intake', 'Spustit příjem'), () => {
          void act(start, '/project/start', { ...taskArguments(task), mode }, key);
        }, `control-button ${mode === 'ship' ? 'control-primary' : ''}`);
        start.disabled = !agent?.available || select.value !== run.agent || pending.has(key);
        actions.append(start);
        starts.push(start);
      }
    }
    row.append(actions);
  }

  function submissionActions(task, card) {
    const submission = task.submission;
    if (!task.canSubmit && !submission) return;
    const actions = node('div', undefined, 'control-actions');
    if (submission?.state === 'pushed') {
      const message = node('span', t('On main (pushed directly)', 'Na main (odesláno přímo)'), 'control-secondary');
      message.setAttribute('role', 'status');
      actions.append(message);
    } else if (submission?.state === 'submitted') {
      const link = externalLink(submission.url, t('Documentation PR', 'Dokumentační PR'));
      if (link) actions.append(link);
    } else if (submission?.state === 'running') {
      const message = node('span', t('Submitting draft…', 'Odesílám draft…'), 'control-secondary');
      message.setAttribute('role', 'status');
      actions.append(message);
    } else if (task.canSubmit) {
      const label = submission?.state === 'error'
        ? t('Retry submission', 'Zkusit odeslání znovu') : t('Submit to project', 'Poslat do projektu');
      const send = button(label, () => void act(send, '/project/submit-intake', taskArguments(task), taskKey(task)));
      send.title = t('Push the intake to main (a documentation PR when main refuses the push) and keep the task as a draft.', 'Pošle zadání přímo na main (dokumentační PR, když main push odmítne) a ponechá úlohu jako draft.');
      send.disabled = pending.has(taskKey(task));
      actions.append(send);
    }
    if (submission?.error) card.append(node('p', diagnostic(submission.error), 'control-error'));
    if (actions.childElementCount) card.append(actions);
  }

  // A Codex ship's own clone: everything in it was written by the run.
  function cloneNote(run, card) {
    for (const [path, label] of [[run?.clone, t('Own clone', 'Vlastní kopie')], [run?.kept_clone, t('Clone kept from an earlier run', 'Kopie ponechaná z dřívějšího běhu')]]) {
      if (!path) continue;
      card.append(node('p', `${label}: ${path}`, 'control-secondary'),
        node('p', t('Do not run git, a git-aware shell prompt or an editor there: the run could have changed its settings and hooks. Fetch its branch into your own checkout instead.', 'Nespouštěj tam git, shell s git promptem ani editor: běh mohl změnit nastavení a hooky kopie. Větev si raději stáhni do vlastního checkoutu.'), 'control-secondary'));
      if (path === run.kept_clone || !['starting', 'running', 'waiting'].includes(run.state)) {
        card.append(node('p', t('AAI Live does not delete the clone. Delete it yourself once nothing in it is needed.', 'AAI Live kopii nemaže. Smaž ji, až z ní nebudeš nic potřebovat.'), 'control-secondary'));
      }
    }
  }

  function renderTask(task) {
    const card = node('article', undefined, `control-task control-tone-${task.status}`);
    const caption = node('div', undefined, 'control-task-caption');
    caption.append(node('code', task.ref), node('span', checkoutLabel(task.worktree)));
    const heading = node('h4', task.title || task.ref);
    const info = node('div', undefined, 'control-task-meta');
    const run = task.run;
    info.append(node('span', runStatus(task), 'control-state'));
    if (task.attention) info.append(node('span', task.attention === 'waiting' ? t('Needs your decision', 'Čeká na tebe') : t('Interrupted and blocked', 'Přerušené a blokované'), 'control-state'));
    if (task.documentStatus && task.statusOrigin && task.statusOrigin !== 'index') info.append(node('span', task.statusOrigin === 'local-document' ? t('Local document', 'Lokální dokument') : t('Document fallback', 'Náhradní stav z dokumentu'), 'control-secondary'));
    if (run?.agent || task.agent) info.append(node('span', displayAgent(run?.agent || task.agent)));
    if (task.status === 'running' && !run && task.activity === 'recorded') {
      info.append(node('span', t('Recorded phase', 'Zaznamenaná fáze')));
    }
    const detail = button(t('Details', 'Detail'), () => openTask(task), 'control-button control-detail-button');
    detail.setAttribute('aria-label', `${t('Details for', 'Detail úlohy')} ${task.title || task.ref}`);
    card.append(caption, heading, info);
    const progressBlock = progress(task);
    if (progressBlock) card.append(progressBlock);
    if (run?.result) card.append(node('p', run.result, 'control-result'));
    if (run?.error || task.error) card.append(node('p', diagnostic(run?.error || task.error), 'control-error'));
    cloneNote(run, card);
    if (Array.isArray(run?.denials) && run.denials.length) {
      const denied = node('ul', undefined, 'control-denials');
      for (const item of run.denials.slice(0, 5)) denied.append(node('li', String(item.command || item.tool)));
      card.append(denied);
    }
    assignActions(task, card, project.agents);
    submissionActions(task, card);
    if (currentPr(task) || task.status === 'pull-request') card.append(renderPr(task));
    const actions = node('div', undefined, 'control-actions control-task-bottom');
    actions.append(detail);
    const ship = continueShip(task);
    if (ship && boardGroup(task) !== 'done') actions.append(ship);
    if (task.worktree && run?.mode === 'ship' && run.session && run.owner && ['running', 'waiting'].includes(task.status)) {
      const pause = button(t('Pause', 'Pozastavit'), () => void act(pause, '/project/pause', taskArguments(task), taskKey(task)));
      pause.disabled = pending.has(taskKey(task));
      actions.append(pause);
    }
    if (task.worktree && (run?.state === 'error' || (run?.session && ['paused', 'interrupted', 'blocked'].includes(run.state)))) {
      const resume = button(run.session ? t('Resume', 'Pokračovat') : t('Retry', 'Zkusit znovu'),
        () => void act(resume, '/project/resume', taskArguments(task), taskKey(task)));
      resume.disabled = pending.has(taskKey(task));
      actions.append(resume);
    }
    if (task.worktree && run?.mode === 'ship' && !['pull-request', 'done'].includes(task.status) && ['starting', 'intake', 'running', 'finishing', 'resuming', 'waiting', 'paused', 'interrupted', 'blocked', 'error'].includes(run.state)) {
      for (const [label, reason] of [[t('Cancel run', 'Zrušit běh'), 'cancel'], [t('Hand over', 'Předat jinam'), 'handover']]) {
        const end = button(label, () => void act(end, '/project/cancel', { ...taskArguments(task), reason }, `${taskKey(task)}:${reason}`));
        end.disabled = pending.has(`${taskKey(task)}:${reason}`);
        actions.append(end);
      }
    }
    card.append(actions);
    return card;
  }

  function continueShip(task) {
    const run = task.run;
    if (!task.worktree || run?.mode !== 'intake' || run.state !== 'done' ||
        !project.agents.find(agent => agent.available && agent.id === run.agent)?.actions?.includes('ship')) return null;
    const key = taskKey(task);
    const ship = button(t('Continue with aai-ship', 'Pokračovat přes aai-ship'), () => {
      void act(ship, '/project/start', { ...taskArguments(task), mode: 'ship' }, key);
    });
    ship.disabled = pending.has(key);
    return ship;
  }

  function renderHistory(section, tasks, limit) {
    const horizontal = node('div', undefined, 'control-history-scroll');
    const table = node('table', undefined, 'control-history');
    const head = node('thead');
    const headers = node('tr');
    for (const label of [t('Task', 'Úloha'), t('Result', 'Výsledek'), t('Completed', 'Dokončeno')]) {
      const th = node('th', label);
      th.scope = 'col';
      headers.append(th);
    }
    head.append(headers);
    const rows = node('tbody');
    const dateFormat = new Intl.DateTimeFormat(document.documentElement.lang, { dateStyle: 'medium' });
    const sorted = [...tasks].sort((a, b) => (Date.parse(b.completedAt) || 0) - (Date.parse(a.completedAt) || 0) || a.title.localeCompare(b.title));
    for (const task of sorted.slice(0, limit)) {
      const row = node('tr');
      const title = node('td');
      const show = button(task.title || task.ref, () => openTask(task), 'control-button control-history-title');
      show.setAttribute('aria-label', `${t('Details for', 'Detail úlohy')} ${task.title || task.ref}`);
      title.append(show, node('small', checkoutLabel(task.worktree), 'control-secondary'));
      const result = node('td');
      result.append(node('span', runStatus(task), 'control-state'));
      const pr = currentPr(task);
      if (pr?.number) result.append(externalLink(pr.url, `PR #${pr.number}`) || node('small', `PR #${pr.number}`, 'control-secondary'));
      const ship = continueShip(task);
      if (ship) result.append(ship);
      const date = node('td');
      if (task.completedAt && Number.isFinite(Date.parse(task.completedAt))) {
        const time = node('time', dateFormat.format(new Date(task.completedAt)));
        time.dateTime = task.completedAt;
        date.append(time);
      } else date.append(node('span', '—'));
      row.append(title, result, date);
      rows.append(row);
    }
    table.append(head, rows);
    horizontal.append(table);
    section.append(horizontal);
  }

  function renderBoard() {
    if (!project) return;
    const { tasks, worktrees } = project;
    const scoped = tasks.filter(task => activeCheckout ? task.worktree === activeCheckout : task.preferred !== false);
    const documents = scoped.filter(task => boardGroup(task) && boardGroup(task) !== 'agent-runs');
    const count = id => scoped.filter(task => boardGroup(task) === id).length;
    const word = (n, labels) => labels[n === 1 ? 0 : n >= 2 && n <= 4 ? 1 : 2];
    const checkoutCount = worktrees.length || 1;
    checkoutSummary.textContent = `${documents.length} ${word(documents.length, t(['task', 'tasks', 'tasks'], ['úloha', 'úlohy', 'úloh']))} · ${
      activeCheckout ? checkoutLabel(activeCheckout) : `${checkoutCount} ${word(checkoutCount, t(['checkout', 'checkouts', 'checkouts'], ['checkout', 'checkouty', 'checkoutů']))}`}`;
    stats.replaceChildren(
      metric(t('Needs your decision', 'Čeká na tebe'), scoped.filter(task => operationalMatch(task, 'waiting')).length, 'waiting'),
      metric(t('In progress', 'Rozpracované'), count('active'), 'active'),
      metric(t('Pull requests', 'Pull requesty'), scoped.filter(task => operationalMatch(task, 'pull-request')).length, 'pull-request'),
      metric(t('Done', 'Dokončené'), count('done'), 'done'),
    );
    filters.replaceChildren(...[{ id: 'all', label: t('All', 'Vše') }, ...groups()].map(group => {
      const filter = button(group.label, () => selectGroup(group.id), 'control-filter');
      filter.setAttribute('aria-pressed', String(activeGroup === group.id));
      return filter;
    }));
    const needle = search.toLocaleLowerCase(document.documentElement.lang);
    const visible = scoped.filter(task => !needle || `${task.title} ${task.ref}`.toLocaleLowerCase(document.documentElement.lang).includes(needle));
    groupHost.replaceChildren();
    for (const index of project.indexes ?? []) if (index.health !== 'valid' && (!activeCheckout || index.worktree === activeCheckout)) {
      const health = { missing: t('missing', 'chybí'), invalid: t('invalid', 'neplatný'), stale: t('stale', 'neaktuální') }[index.health] || index.health;
      groupHost.append(node('p', `${checkoutLabel(index.worktree)} · ${t('Document index', 'Index dokumentů')}: ${health} · ${index.origin === 'index' ? t('Index placement retained', 'Zařazení z indexu zachováno') : t('Document fallback', 'Náhradní stav z dokumentu')}`, 'control-secondary'));
    }
    for (const group of groups()) {
      if (activeGroup !== 'all' && activeGroup !== group.id) continue;
      const matches = visible.filter(task => ['waiting', 'blocked', 'pull-request'].includes(activeGroup)
        ? operationalMatch(task, group.id) : boardGroup(task) === group.id);
      if (!matches.length) continue;
      const section = node('section', undefined, `control-group control-tone-${group.id === 'active' ? 'running' : group.id}`);
      const title = node('h3', group.label);
      title.append(node('span', matches.length, 'control-count'));
      section.append(title);
      if (group.id === 'done') {
        const overview = activeGroup === 'all';
        const limit = overview ? recentCount : historyLimit;
        const shown = overview ? matches.filter(task => Number.isFinite(Date.parse(task.completedAt))) : matches;
        if (shown.length) renderHistory(section, shown, limit);
        if (matches.length > limit || matches.length !== shown.length) {
          section.append(overview ? button(t('Completed history', 'Historie dokončených'), () => selectGroup('done'))
            : button(t('Show more', 'Zobrazit další'), () => { historyLimit += historyPageSize; renderBoard(); }));
        }
        groupHost.append(section);
        continue;
      }
      const grid = node('div', undefined, 'control-card-grid');
      const limit = openedGroups.has(group.id) ? matches.length : 9;
      grid.append(...matches.slice(0, limit).map(renderTask));
      section.append(grid);
      if (matches.length > limit) {
        section.append(button(`${t('Show all', 'Zobrazit všech')} ${matches.length}`, () => { openedGroups.add(group.id); renderBoard(); }));
      }
      groupHost.append(section);
    }
    if (!groupHost.hasChildNodes()) groupHost.append(node('p', t('No tasks match this filter.', 'Pro zvolený filtr tu nejsou žádné úlohy.'), 'control-empty'));
  }

  function renderDecision(decision) {
    const task = project.tasks.find(item => item.ref === decision.ref &&
      (!decision.worktree || item.worktree === decision.worktree) &&
      (!decision.session || item.run?.session === decision.session))
      ?? project.tasks.find(item => item.ref === decision.ref && item.worktree === decision.worktree);
    const card = node('article', undefined, decision.choice ? 'card control-decision is-applied' : 'card control-decision');
    const context = [task?.title || decision.ref, decision.agent || task?.run?.agent || task?.agent]
      .filter(Boolean).map((value, i) => i ? displayAgent(value) : value).join(' · ');
    card.append(node('p', context, 'control-secondary'), node('h3', decision.prompt || decision.question));
    if (decision.choice) {
      const winner = decision.choices?.find(option => option.id === decision.choice);
      card.append(node('p', `${winner?.label || decision.choice} · ${decision.applied ? t('Decision applied', 'Rozhodnutí použito') : t('Answer accepted · awaiting application', 'Odpověď přijata · zápis čeká')}`, 'control-available'));
      return card;
    }
    if (decision.citations?.length) card.append(node('p', decision.citations.join(' · '), 'control-secondary'));
    const route = `/project/decisions/${encodeURIComponent(decision.token)}`;
    const key = `decision:${decision.token}`;
    const localNotice = node('div', undefined, 'control-decision-notice');
    localNotice.setAttribute('role', 'status');
    const localStatus = (text, error = false) => {
      localNotice.textContent = text;
      localNotice.classList.toggle('control-error', error);
    };
    if (decision.choices?.length) {
      const options = node('div', undefined, 'intake-options');
      for (const option of decision.choices) {
        const pick = button(option.label, () => {
          void act(pick, route, { choice: option.id, worktree: decision.worktree }, key, undefined, localStatus);
        }, option.recommended ? 'control-choice is-recommended' : 'control-choice');
        if (option.recommended) pick.append(node('span', t('Recommended', 'Doporučeno'), 'control-recommended'));
        if (option.detail) pick.append(node('small', option.detail));
        options.append(pick);
      }
      card.append(options);
    }
    // A HITL decision keeps its free-text form under the options; an intake card stays option-only.
    if (decision.token && (!decision.choices?.length || /^(HITL|RUN)-/.test(decision.token))) {
      const form = node('form', undefined, 'control-actions');
      const input = node('input');
      input.required = true;
      input.value = writtenAnswers.get(key) || '';
      input.addEventListener('input', () => writtenAnswers.set(key, input.value));
      input.maxLength = 4000;
      input.placeholder = t('Type an answer', 'Napiš odpověď');
      input.setAttribute('aria-label', t('Answer to the decision', 'Odpověď na rozhodnutí'));
      const send = node('button', t('Send answer', 'Odeslat odpověď'), 'control-button control-primary');
      send.type = 'submit';
      form.append(input, send);
      form.addEventListener('submit', event => {
        event.preventDefault();
        if (input.value.trim()) void act(send, route, { text: input.value.trim(), worktree: decision.worktree }, key, () => writtenAnswers.delete(key), localStatus);
      });
      card.append(form);
    }
    card.append(localNotice);
    return card;
  }

  function makeDialog(className) {
    const dialog = node('dialog', undefined, `control-dialog ${className}`);
    const top = node('div', undefined, 'control-dialog-top');
    const label = node('h2');
    label.id = `${className}-title`;
    const close = localize(button('', () => dialog.close()), 'textContent', 'Close', 'Zavřít');
    top.append(label, close);
    const content = node('div', undefined, 'control-dialog-content');
    dialog.setAttribute('aria-labelledby', label.id);
    dialog.append(top, content);
    document.body.append(dialog);
    return { dialog, label, content };
  }

  const skillsSheet = makeDialog('control-skills');
  localize(skillsSheet.label, 'textContent', 'AAI skills', 'Skilly AAI');
  const skillNav = node('div', undefined, 'control-skill-nav');
  const skillCatalogTab = button('', () => { showSkillSection('catalog'); void loadSkills(); });
  const skillHistoryTab = button('', () => { showSkillSection('history'); void loadSkills(); });
  localize(skillCatalogTab, 'textContent', 'Catalog', 'Katalog');
  localize(skillHistoryTab, 'textContent', 'Run history', 'Historie spuštění');
  skillNav.append(skillCatalogTab, skillHistoryTab);
  const skillCheckout = node('select');
  localize(skillCheckout, 'ariaLabel', 'Skill checkout', 'Checkout skillu');
  const skillSearch = node('input');
  skillSearch.type = 'search';
  localize(skillSearch, 'ariaLabel', 'Search skills', 'Hledat skill');
  localize(skillSearch, 'placeholder', 'Search skills', 'Hledat skill');
  const skillFilters = node('div', undefined, 'control-skill-filters');
  skillFilters.append(skillCheckout, skillNav, skillSearch);
  const skillList = node('div', undefined, 'control-skill-list');
  const skillResults = node('div');
  const skillNotice = node('p');
  skillNotice.setAttribute('role', 'status');
  skillsSheet.content.append(skillFilters, skillNotice, skillList, skillResults);
  let skillsData;
  let skillsRequest = 0;
  let updateDiscovery;
  let updateRequest = 0;
  let updateLoading = false;
  const pendingUpdateChecks = new Map();
  const boardUpdateChecks = new Map();
  let skillHistoryPage = 0;
  let skillSection = 'catalog';
  let selectedSkill;
  let selectedReceipt;
  let startingSkill = false;
  let showSkillHelp = false;
  const favoriteKey = 'aai-live:favorite-skills';
  const defaultFavorites = ['aai-intake', 'aai-ship', 'aai-docs-audit', 'aai-roadmap', 'aai-update', 'aai-merge'];
  let favorites = new Set(defaultFavorites);
  try {
    const saved = JSON.parse(localStorage.getItem(favoriteKey));
    if (Array.isArray(saved)) favorites = new Set(saved.filter(id => typeof id === 'string'));
  } catch { /* Browser storage is optional. */ }

  function showSkillSection(section) {
    skillSection = section;
    const catalog = section === 'catalog';
    skillCatalogTab.setAttribute('aria-pressed', String(catalog));
    skillHistoryTab.setAttribute('aria-pressed', String(!catalog));
    skillSearch.hidden = skillList.hidden = !catalog;
    skillResults.hidden = catalog;
    if (catalog) renderSkillList();
    else renderSkillResults();
  }

  function renderSkillResults() {
    skillResults.replaceChildren();
    if (!skillsData) return;
    if (!skillsData.runs.length) {
      skillResults.append(node('p', t('No recorded skill runs in this checkout.', 'V tomto checkoutu zatím nejsou žádné běhy skillů.'), 'control-empty'));
      return;
    }
    for (const run of skillsData.runs) {
      const details = node('details', undefined, 'control-skill-result');
      details.open = run.id === selectedReceipt;
      details.addEventListener('toggle', () => {
        if (details.open) selectedReceipt = run.id;
        else if (selectedReceipt === run.id) selectedReceipt = null;
      });
      const label = { running: t('Running', 'Probíhá'), done: t('Finished', 'Dokončeno'),
        failed: t('Failed', 'Selhalo'), interrupted: t('Interrupted', 'Přerušeno') }[run.state] || run.state;
      details.append(node('summary', `/${run.skill} · ${label}`));
      const formatTime = value => new Date(value).toLocaleString(document.documentElement.lang);
      const observed = run.reason === 'runner-lost';
      const times = [run.started, observed ? null : run.finished].filter(Boolean).map(formatTime);
      details.append(node('p', `${checkoutLabel(skillCheckout.value)} · ${times.join(' → ')}`, 'control-secondary'));
      if (observed && run.finished) details.append(node('p', `${t('Interruption detected', 'Zjištěno přerušení')} · ${formatTime(run.finished)}`, 'control-secondary'));
      if (run.code !== null) details.append(node('p', `${t('Exit code', 'Návratový kód')} ${run.code}`));
      if (run.reason) details.append(node('p', ({
        'restart-panel': t('Restart the panel to load the updated server.', 'Restartuj panel, aby načetl aktualizovaný server.'),
        'update-failed': t('The updater reported a failure.', 'Aktualizátor ohlásil chybu.'),
        'updater-interrupted': t('The updater was interrupted.', 'Aktualizátor byl přerušen.'),
        'runner-start-failed': t('The skill could not start.', 'Skill se nepodařilo spustit.'),
        'runner-lost': t('The original runner is no longer available.', 'Původní běh už není dostupný.'),
        'runner-stopped': t('The local runner stopped.', 'Lokální běh byl zastaven.'),
        timeout: t('The skill timed out.', 'Skill překročil časový limit.'),
      })[run.reason] || run.reason));
      if (run.skill === 'aai-update' && run.state === 'done') {
        details.append(node('p', t('AAI updated. Review git diff, the AAI pin and any sync conflict report. Restart this panel with /aai-live restart to load the updated server.',
          'AAI aktualizováno. Zkontroluj git diff, pin AAI a případný report konfliktů synchronizace. Spusť /aai-live restart, aby panel načetl aktualizovaný server.'), 'control-update-guidance'));
      } else if (run.skill === 'aai-update' && ['failed', 'interrupted'].includes(run.state)) {
        details.append(node('p', t('Inspect this receipt and git status, then run /aai-doctor before choosing a manual retry. This update will not retry automatically.',
          'Prohlédni tento záznam a git status, potom spusť /aai-doctor před případným ručním opakováním. Aktualizace se sama neopakuje.'), 'control-update-guidance'));
      }
      if (run.output) details.append(node('pre', run.output, 'control-skill-output'));
      skillResults.append(details);
    }
    if (skillsData.page > 0) {
      skillResults.append(button(t('Newer runs', 'Novější běhy'), () => {
        skillHistoryPage = skillsData.page - 1;
        void loadSkills();
      }));
    }
    if (skillsData.hasOlderRuns) {
      skillResults.append(button(t('Older runs', 'Starší běhy'), () => {
        skillHistoryPage = skillsData.page + 1;
        void loadSkills();
      }));
    }
  }

  function renderSkillList() {
    if (!skillsData) return;
    const query = skillSearch.value.trim().toLowerCase();
    const hits = skillsData.skills.filter(skill => `${skill.id} ${skill.description}`.toLowerCase().includes(query));
    hits.sort((a, b) => Number(favorites.has(b.id)) - Number(favorites.has(a.id)) || Number(b.available) - Number(a.available) || a.id.localeCompare(b.id));
    const focus = skillList.contains(document.activeElement) ? document.activeElement.dataset.skillFocus : null;
    skillList.replaceChildren();
    if (!hits.length) skillList.append(node('p', t('No matching installed skills.', 'Žádný nainstalovaný skill neodpovídá.'), 'control-empty'));
    for (const skill of hits) {
      const section = node('section', undefined, 'control-skill');
      const row = node('div', undefined, 'control-skill-row');
      const expanded = selectedSkill === skill.id;
      const detailId = `control-skill-detail-${skill.id}`;
      const select = button(undefined, () => {
        selectedSkill = expanded ? null : skill.id;
        showSkillHelp = false;
        renderSkillList();
      }, 'control-button control-skill-select');
      select.dataset.skillFocus = skill.id;
      select.setAttribute('aria-expanded', String(expanded));
      select.setAttribute('aria-controls', detailId);
      select.setAttribute('aria-label', skill.command);
      const shortDescription = skill.description.split(/(?<=[.!?])\s+(?=\p{Lu})|\s+Run by reading\b/u, 1)[0];
      const description = node('span', shortDescription, 'control-skill-description');
      description.id = `control-skill-description-${skill.id}`;
      select.setAttribute('aria-describedby', description.id);
      select.append(node('strong', skill.command), description);
      if (skill.id === 'aai-update') select.append(node('span', updateLabel(), `control-update-state ${updateDiscovery?.state ?? 'checking'}`));
      const pinned = favorites.has(skill.id);
      const favorite = button(pinned ? '★' : '☆', () => {
        if (favorites.has(skill.id)) favorites.delete(skill.id); else favorites.add(skill.id);
        try { localStorage.setItem(favoriteKey, JSON.stringify([...favorites])); } catch { /* Still pinned for this page. */ }
        renderSkillList();
      }, 'control-button control-skill-star');
      favorite.dataset.skillFocus = `${skill.id}:star`;
      favorite.setAttribute('aria-pressed', String(pinned));
      favorite.setAttribute('aria-label', `${pinned ? t('Unpin', 'Odepnout') : t('Pin', 'Připnout')} ${skill.command}`);
      favorite.title = favorite.getAttribute('aria-label');
      row.append(select, favorite);
      const detail = node('div', undefined, 'control-skill-detail');
      detail.id = detailId;
      detail.hidden = !expanded;
      if (expanded) renderSkillDetail(detail, skill);
      section.append(row, detail);
      skillList.append(section);
    }
    if (focus) Array.from(skillList.querySelectorAll('[data-skill-focus]'))
      .find(element => element.dataset.skillFocus === focus)?.focus({ preventScroll: true });
  }

  function renderSkillDetail(detail, skill) {
    const actions = node('div', undefined, 'control-actions');
    detail.append(node('p', skill.description));
    const isUpdate = skill.id === 'aai-update';
    if (isUpdate) renderUpdateDetail(detail);
    if (skill.available) {
      const run = button(isUpdate ? t('Update AAI', 'Aktualizovat AAI') : t('Run audit', 'Spustit audit'), async () => {
        if (startingSkill) return;
        startingSkill = true;
        run.disabled = true;
        skillNotice.textContent = '';
        const checkout = skillCheckout.value;
        try {
          const payload = { worktree: checkout, skill: skill.id };
          if (isUpdate) payload.token = updateDiscovery?.token;
          const result = await request('/project/skills/start', payload);
          if (checkout !== skillCheckout.value) return;
          selectedReceipt = result.id;
          skillHistoryPage = 0;
          showSkillSection('history');
          skillHistoryTab.focus();
          await loadSkills();
        } catch (error) { skillNotice.textContent = isUpdate ? updateReason(error.message) : diagnostic(error.message); }
        finally {
          startingSkill = false;
          if (isUpdate) void loadUpdateDiscovery();
          renderSkillList();
        }
      }, 'control-button control-primary');
      run.disabled = startingSkill || skillsData.runs.some(item => item.state === 'running') ||
        (isUpdate && (!updateDiscovery?.eligible || updateDiscovery.state !== 'update_available' || !updateDiscovery.token));
      actions.append(run);
      detail.append(node('p', isUpdate
        ? t('This explicit click applies the checked source revision to this checkout. Review the diff afterward; restart the panel after success.',
          'Toto výslovné potvrzení použije ověřenou revizi zdroje v tomto checkoutu. Potom zkontroluj změny; po úspěchu restartuj panel.')
        : t('Checks the selected checkout without changing its documents.', 'Zkontroluje vybraný checkout bez změny dokumentů.'), 'control-secondary'));
    } else {
      detail.append(node('p', skill.reason === 'missing-script' ? (isUpdate ? t('The installed update script is missing.', 'Chybí nainstalovaný skript aktualizace.') : t('The audit script is missing.', 'Chybí skript auditu.'))
        : skill.reason === 'retired' ? t('Retired skill', 'Ukončený skill')
          : t('See the instructions for use in chat.', 'Návod popisuje použití v chatu.'), 'control-secondary'));
    }
    const help = node('details');
    const worktree = skillCheckout.value;
    const docs = node('div');
    async function loadHelp() {
      if (docs.hasChildNodes()) return;
      docs.append(node('p', t('Loading instructions…', 'Načítám návod…')));
      try {
        const result = await request(`/project/skills/${encodeURIComponent(worktree)}/${encodeURIComponent(skill.id)}`);
        docs.replaceChildren(...result.source.map((source, index) => {
          if (index === 0) return documentView(source);
          const prompt = node('details');
          prompt.append(node('summary', `${t('Canonical instructions', 'Kanonický návod')} · ${source.path}`), documentView(source));
          return prompt;
        }));
      } catch (error) { docs.replaceChildren(node('p', diagnostic(error.message), 'control-error')); }
    }
    help.open = showSkillHelp;
    if (help.open) void loadHelp();
    help.addEventListener('toggle', () => {
      if (!help.isConnected || selectedSkill !== skill.id) return;
      showSkillHelp = help.open;
      if (help.open) void loadHelp();
    });
    help.append(node('summary', t('Open instructions', 'Otevřít návod')), docs);
    if (actions.hasChildNodes()) detail.append(actions);
    detail.append(help);
  }

  function updateLabel() {
    return ({ current: t('AAI is current', 'AAI je aktuální'),
      update_available: t('Update available', 'Dostupná aktualizace'),
      unavailable: t('Update unavailable', 'Aktualizace není dostupná') })[updateDiscovery?.state]
      ?? t('Checking AAI…', 'Ověřuji AAI…');
  }

  function updateReason(reason) {
    return ({
      'canonical-checkout': t('This is the canonical AAI repository. Update it with Git.', 'Toto je kanonický repozitář AAI. Aktualizuj ho pomocí Gitu.'),
      'linked-worktree': t('Update AAI from the primary checkout.', 'Aktualizuj AAI z hlavního checkoutu.'),
      'untrusted-source': t('The pin must name a credential-free HTTPS repository or a usable local checkout.', 'Pin musí uvádět HTTPS repozitář bez přihlašovacích údajů nebo dostupný místní checkout.'),
      'missing-script': t('The installed update or drift script is missing.', 'Chybí nainstalovaný skript aktualizace nebo kontroly revize.'),
      'probe-unavailable': t('The source could not be checked. Try checking again when it is available.', 'Zdroj se nepodařilo ověřit. Zkus kontrolu znovu, až bude dostupný.'),
      'auto-update-running': t('A session update is already running. Wait for it to finish.', 'Aktualizace relace už probíhá. Počkej na její dokončení.'),
      'stale-check': t('The checked revision changed or expired. Check again before updating.', 'Ověřená revize se změnila nebo kontrola vypršela. Před aktualizací proveď novou kontrolu.'),
      'checkout-busy': t('Another skill is running in this checkout. Wait for it to finish.', 'V tomto checkoutu probíhá jiný skill. Počkej na jeho dokončení.'),
    })[reason] ?? (reason ? t('The update is unavailable. Inspect the installed pin and run /aai-doctor.', 'Aktualizace není dostupná. Prohlédni nainstalovaný pin a spusť /aai-doctor.') : '');
  }

  function renderUpdateDetail(detail) {
    detail.append(node('p', updateLabel(), 'control-update-state'));
    if (!updateDiscovery) return;
    const revision = node('dl', undefined, 'control-update-revisions');
    for (const [label, value] of [
      [t('Installed commit', 'Nainstalovaný commit'), updateDiscovery.pinCommit],
      [t('Source commit', 'Commit zdroje'), updateDiscovery.upstreamCommit],
      [t('Source', 'Zdroj'), updateDiscovery.source],
      [t('Ref', 'Větev'), updateDiscovery.ref],
      [t('Checked', 'Ověřeno'), updateDiscovery.checkedAt ? new Date(updateDiscovery.checkedAt).toLocaleString(document.documentElement.lang) : null],
    ]) {
      revision.append(node('dt', label), node('dd', value || t('Unknown', 'Neznámé')));
    }
    detail.append(revision);
    if (updateDiscovery.reason) detail.append(node('p', updateReason(updateDiscovery.reason), 'control-secondary'));
  }

  function readUpdateDiscovery(checkout) {
    if (!pendingUpdateChecks.has(checkout)) {
      const check = request(`/project/skills/${encodeURIComponent(checkout)}/update`)
        .finally(() => pendingUpdateChecks.delete(checkout));
      pendingUpdateChecks.set(checkout, check);
    }
    return pendingUpdateChecks.get(checkout);
  }

  function renderBoardUpdate() {
    const checkout = activeCheckout || project?.worktrees[0]?.id;
    const checked = boardUpdateChecks.get(checkout);
    updateBadge.hidden = checked?.state !== 'update_available';
    updateBadge.title = checkout ? checkoutLabel(checkout) : '';
  }

  async function loadBoardUpdateDiscovery() {
    const checkout = activeCheckout || project?.worktrees[0]?.id;
    if (!checkout) return;
    try {
      const checked = await readUpdateDiscovery(checkout);
      boardUpdateChecks.set(checkout, checked);
    } catch { boardUpdateChecks.delete(checkout); }
    renderBoardUpdate();
  }

  async function loadUpdateDiscovery() {
    if (!skillsSheet.dialog.open || !skillCheckout.value || updateLoading || !skillsData?.skills.some(skill => skill.id === 'aai-update')) return;
    const checkout = skillCheckout.value;
    const version = ++updateRequest;
    updateLoading = true;
    try {
      const next = await readUpdateDiscovery(checkout);
      if (version !== updateRequest || checkout !== skillCheckout.value || !skillsSheet.dialog.open) return;
      if (JSON.stringify(updateDiscovery) !== JSON.stringify(next)) {
        updateDiscovery = next;
        if (skillSection === 'catalog') renderSkillList();
      }
    } catch (error) {
      if (version === updateRequest && checkout === skillCheckout.value && skillsSheet.dialog.open) {
        updateDiscovery = { state: 'unavailable', eligible: false, reason: 'probe-unavailable' };
        if (skillSection === 'catalog') renderSkillList();
      }
    } finally { if (version === updateRequest) updateLoading = false; }
  }

  async function loadSkills() {
    if (!skillsSheet.dialog.open || !skillCheckout.value) return;
    const version = ++skillsRequest;
    try {
      const page = skillSection === 'history' ? skillHistoryPage : 0;
      const next = await request(`/project/skills/${encodeURIComponent(skillCheckout.value)}?page=${page}`);
      if (version !== skillsRequest || !skillsSheet.dialog.open) return;
      if (JSON.stringify(skillsData) === JSON.stringify(next)) return;
      const updateFinished = next.runs.some(run => run.skill === 'aai-update' && run.state === 'done' &&
        !skillsData?.runs.some(previous => previous.id === run.id && previous.state === 'done'));
      skillsData = next;
      if (!updateDiscovery || updateFinished) void loadUpdateDiscovery();
      skillNotice.textContent = '';
      showSkillSection(skillSection);
    } catch (error) { if (version === skillsRequest) skillNotice.textContent = diagnostic(error.message); }
  }

  function openSkills(target = {}) {
    if (!project?.worktrees.length) return;
    checkoutOptions(skillCheckout);
    if (target.checkout || activeCheckout) skillCheckout.value = target.checkout || activeCheckout;
    skillsData = null;
    updateDiscovery = null;
    updateLoading = false;
    updateRequest += 1;
    skillHistoryPage = 0;
    selectedSkill = target.skill || null;
    showSkillHelp = false;
    selectedReceipt = null;
    skillSearch.value = '';
    skillList.replaceChildren();
    skillsSheet.dialog.showModal();
    showSkillSection('catalog');
    void loadSkills();
  }
  skillSearch.addEventListener('input', renderSkillList);
  skillCheckout.addEventListener('change', () => {
    skillsData = null;
    updateDiscovery = null;
    updateLoading = false;
    updateRequest += 1;
    skillHistoryPage = 0;
    selectedSkill = selectedReceipt = null;
    showSkillHelp = false;
    skillList.replaceChildren();
    skillResults.replaceChildren();
    void loadSkills();
  });
  setInterval(loadSkills, 2_500);
  setInterval(loadUpdateDiscovery, 10_000);

  const detailSheet = makeDialog('control-detail');
  const mergeSheet = makeDialog('control-merge');
  let detailRequest = 0;

  function documentView(artifact, empty) {
    if (!artifact) return node('p', empty, 'control-empty');
    const view = node('div', undefined, 'control-document');
    if (artifact.path) view.append(node('code', artifact.path, 'control-document-path'));
    const preview = node('div', undefined, 'project-spec');
    // These fragments come exclusively from the escaped local Markdown renderer.
    if (typeof artifact.html === 'string') preview.innerHTML = artifact.html;
    else if (artifact.text) preview.textContent = artifact.text;
    view.append(preview);
    return view;
  }

  function evidence(value, localRoute) {
    const list = (Array.isArray(value) ? value : [value]).filter(Boolean);
    const rows = node('div', undefined, 'control-evidence');
    for (const [index, item] of list.entries()) {
      const label = typeof item === 'string' ? item : item.path || item.url || item.label;
      if (!label) continue;
      const link = externalLink(typeof item === 'string' ? item : item.url, label);
      if (link) rows.append(link);
      else if (item.html) {
        const disclosure = node('details');
        disclosure.append(node('summary', label), documentView(item));
        rows.append(disclosure);
      } else if (localRoute && typeof item === 'string') {
        const disclosure = node('details');
        const content = node('div');
        disclosure.append(node('summary', label), content);
        disclosure.ontoggle = async () => {
          if (!disclosure.open || content.hasChildNodes()) return;
          content.append(node('p', t('Loading evidence…', 'Načítám důkaz…')));
          try { content.replaceChildren(documentView(await request(`${localRoute}/${index}`))); }
          catch (error) { content.replaceChildren(node('p', diagnostic(error.message), 'control-error')); }
        };
        rows.append(disclosure);
      } else rows.append(node('code', label));
    }
    return rows;
  }

  function evidenceList(items, empty, render) {
    if (!items?.length) return node('p', empty, 'control-empty');
    const list = node('ul', undefined, 'control-evidence-list');
    for (const item of items) {
      const row = node('li');
      render(row, item);
      list.append(row);
    }
    return list;
  }

  function evidenceStatus(value) {
    const label = ({
      done: t('Met', 'Splněno'), pass: t('Passed', 'Prošlo'), passed: t('Passed', 'Prošlo'), success: t('Passed', 'Prošlo'), green: t('Passed', 'Prošlo'),
      fail: t('Failed', 'Selhalo'), failed: t('Failed', 'Selhalo'), red: t('Failed', 'Selhalo'), planned: t('Planned', 'Naplánováno'), open: t('Open', 'Otevřené'),
      skipped: t('Skipped', 'Přeskočeno'), blocked: t('Blocked', 'Blokováno'), waived: t('Waived', 'Výjimka'), not_run: t('Not run', 'Nespustilo se'),
    })[String(value || '').toLowerCase()];
    return label || value || t('No verified result', 'Bez ověřeného výsledku');
  }

  // The steps AAI Live stored for a task. Rows carry no run identity, so the view cannot separate runs.
  const workingRuns = new Set(['starting', 'intake', 'running', 'finishing', 'resuming']);
  let steps;

  function stepRow(row) {
    const kind = ({ tool: t('Tool call', 'Volání nástroje'), message: t('Message', 'Zpráva'), denial: t('Denied', 'Odepřeno'),
      result: t('Result', 'Výsledek'), note: t('Note', 'Poznámka') })[row.kind] || row.kind;
    const item = node('li', undefined, `control-step${row.kind === 'denial' ? ' control-tone-blocked' : ''}`);
    const time = node('time', new Date(row.ts).toLocaleString(document.documentElement.lang, { dateStyle: 'short', timeStyle: 'medium' }));
    time.dateTime = row.ts;
    // Agents and their tools wrote this text: it is only ever set as text.
    const text = node('p', row.text || t('(no text)', '(bez textu)'));
    text.dir = 'auto';
    item.append(time, node('span', kind, 'control-state'), text);
    return item;
  }

  // Changes only what differs, so focus, selection and the steps on screen stay where they are.
  // Returns false while a selection keeps a step that already left the stored rows.
  function updateSteps(view, rows) {
    const { box, list } = view;
    const next = rows.map(row => JSON.stringify([row.ts, row.kind, row.text]));
    let gone = 0;
    while (view.rows.slice(gone).some((row, index) => row !== next[index])) gone += 1;
    const added = rows.slice(view.rows.length - gone).map(stepRow);
    const selection = getSelection();
    const selecting = !!selection && !selection.isCollapsed && selection.containsNode(box, true);
    const old = [...list.children].slice(0, gone);
    const held = selecting ? old.findIndex(item => selection.containsNode(item, true)) : -1;
    const removed = held < 0 ? old : old.slice(0, held);
    const atEnd = box.scrollHeight - box.scrollTop - box.clientHeight < 8;
    const anchor = list.children[removed.length];
    const before = anchor?.getBoundingClientRect().top;
    for (const item of removed) item.remove();
    list.append(...added);
    view.rows = [...view.rows.slice(removed.length), ...next.slice(next.length - added.length)];
    box.hidden = !view.rows.length;
    if (atEnd && !selecting) box.scrollTop = box.scrollHeight;
    else if (anchor) {
      const top = box.scrollTop;
      const shift = before - anchor.getBoundingClientRect().top;
      if (shift) box.scrollTop = top - shift;
    }
    return removed.length === gone;
  }

  function stepsStatus(view, run, working) {
    const shown = view.rows.length > 0;
    if (view.error) {
      return `${t('Could not read the steps', 'Kroky se nepodařilo načíst')}: ${view.error}${shown ? ` · ${t('The last steps read stay shown.', 'Naposledy načtené kroky zůstávají zobrazené.')}` : ''}`;
    }
    if (working) {
      return shown ? t('The agent is working. New steps appear by themselves.', 'Agent pracuje. Nové kroky přibývají samy.')
        : t('The agent is working. No steps yet.', 'Agent pracuje. Zatím žádné kroky.');
    }
    if (run?.state === 'moved') return t('The run moved to its own checkout. Open the task of that checkout to see its steps.', 'Běh se přesunul do vlastního checkoutu. Jeho kroky najdeš u úlohy v tomto checkoutu.');
    const label = { ...states(), done: t('Finished', 'Dokončeno'), 'pull-request': t('Pull request opened', 'Pull request otevřen') }[run?.state];
    const stopped = `${t('The agent is not running', 'Agent neběží')}${label ? ` · ${label}` : ''}`;
    return shown ? stopped : `${stopped}. ${t('No steps are recorded for this task. AAI Live records only the runs it starts.', 'Pro tuto úlohu nejsou zaznamenané žádné kroky. AAI Live zaznamenává jen běhy, které spustí.')}`;
  }

  async function readSteps() {
    const view = steps;
    if (!view || view.reading || !view.root.isConnected || !detailSheet.dialog.open) return;
    view.task = project?.tasks.find(item => taskKey(item) === taskKey(view.task)) ?? view.task;
    view.header.textContent = runStatus(view.task);
    const { run } = view.task;
    const working = workingRuns.has(run?.state);
    const state = JSON.stringify(run ?? null);
    // Two ends of a run can carry the same data, so a working run makes the next end a new one.
    if (working) view.settled = null;
    else if (view.settled === state) return;
    view.reading = true;
    try {
      const { rows } = await request(`/project/progress/${encodeURIComponent(view.task.worktree)}/${encodeURIComponent(view.task.ref)}`);
      view.error = '';
      if (updateSteps(view, rows) && !working) view.settled = state;
    } catch (error) {
      view.error = diagnostic(error.message);
    } finally {
      view.reading = steps.reading = false;
    }
    // The part was chosen again during this read: its new view waited for it.
    if (steps !== view) return readSteps();
    const text = stepsStatus(view, run, working);
    // Writing the same text again could make a screen reader repeat it.
    if (view.status.textContent !== text) view.status.textContent = text;
    view.status.classList.toggle('control-error', !!view.error);
  }

  function stepsView(task, header) {
    const root = node('div', undefined, 'control-steps');
    const status = node('p', t('Loading the steps…', 'Načítám kroky…'));
    status.setAttribute('role', 'status');
    const box = node('div', undefined, 'control-steps-box');
    box.tabIndex = 0;
    box.hidden = true;
    box.setAttribute('role', 'region');
    box.setAttribute('aria-label', t('Agent steps', 'Kroky agenta'));
    const list = node('ol');
    // Safari drops the list role of a list without markers.
    list.setAttribute('role', 'list');
    box.append(list);
    root.append(status, box, node('p', t('AAI Live keeps the latest 200 steps of a task, each up to 500 characters, without tool output. Steps are not separated by run, so older ones can come from an earlier run of this task.',
      'AAI Live u úlohy uchovává posledních 200 kroků, každý do 500 znaků, bez výstupu nástrojů. Kroky nejsou rozdělené podle běhů, starší tedy mohou být z dřívějšího běhu této úlohy.'), 'control-secondary'));
    steps = { root, header, status, box, list, task, rows: [], error: '', reading: !!steps?.reading, settled: null };
    queueMicrotask(readSteps);
    return root;
  }
  setInterval(readSteps, 2_500);

  function buildDetails(task, details) {
    const body = node('div', undefined, 'control-detail-body');
    const stripe = node('div', undefined, 'control-detail-intro');
    const header = node('span', runStatus(task));
    stripe.append(node('code', task.ref), node('span', checkoutLabel(task.worktree)), header);
    const bar = progress(details.task ?? task);
    if (bar) stripe.append(bar);
    body.append(stripe);
    const tabs = node('nav', undefined, 'control-filters');
    tabs.setAttribute('aria-label', t('Task details', 'Detaily úlohy'));
    const display = node('div', undefined, 'control-detail-tab');
    const views = [
      [t('Intake', 'Zadání'), () => documentView(details.intake, t('The draft is unavailable.', 'Zadání není k dispozici.'))],
      [t('Specification', 'Specifikace'), () => documentView(details.spec, t('The specification is not available yet.', 'Specifikace zatím není k dispozici.'))],
      [t('Criteria', 'Kritéria'), () => evidenceList(details.criteria, t('The specification has no recorded criteria.', 'Specifikace nemá zaznamenaná kritéria.'), (row, item) => {
        row.append(node('strong', item.id), node('span', evidenceStatus(item.status), 'control-state'));
        if (item.description) row.append(node('p', item.description));
        row.append(evidence(item.evidence));
      })],
      [t('Tests', 'Testy'), () => evidenceList(details.tests, t('No test plan is recorded for this task.', 'Pro tuto úlohu není zaznamenaný plán testů.'), (row, item) => {
        row.append(node('strong', item.id), node('span', evidenceStatus(item.status), 'control-state'));
        if (item.description) row.append(node('p', item.description));
        const criteria = Array.isArray(item.criteria) ? item.criteria.join(', ') : item.criteria;
        const meta = [criteria, item.type, item.path].filter(Boolean).join(' · ');
        if (meta) row.append(node('p', meta, 'control-secondary'));
        row.append(evidence(item.evidence));
      })],
      [t('Results', 'Výsledky'), () => {
        const results = node('div');
        for (const [label, kind, value] of [[t('Validation', 'Validace'), 'validation', details.validation], [t('Code review', 'Kontrola kódu'), 'review', details.review]]) {
          const section = node('section', undefined, 'control-check-result');
          const result = typeof value === 'string' ? value : value?.status;
          section.append(node('h3', label), node('p', evidenceStatus(value?.valid === false ? null : result)));
          const route = task.worktree && `/project/evidence/${encodeURIComponent(task.worktree)}/${encodeURIComponent(task.ref)}/${kind}`;
          if (value?.valid !== false) section.append(evidence(value?.evidence || value?.evidence_paths || value?.report_paths || value?.path, route));
          results.append(section);
        }
        if (task.run?.result) results.append(node('p', task.run.result, 'control-result'));
        if (currentPr(task) || task.status === 'pull-request') results.append(renderPr(task, checkedPrs.get(taskKey(task)) || details.task?.pr || task.pr, true));
        return results;
      }],
      ...(task.worktree ? [[t('Agent steps', 'Kroky agenta'), () => stepsView(task, header)]] : []),
    ];
    const select = index => {
      for (const [i, tab] of [...tabs.children].entries()) tab.setAttribute('aria-pressed', String(i === index));
      display.replaceChildren(views[index][1]());
    };
    for (const [index, [label]] of views.entries()) tabs.append(button(label, () => select(index), 'control-filter'));
    body.append(tabs, display);
    select(details.intake ? 0 : 1);
    return body;
  }

  async function openTask(task) {
    const token = ++detailRequest;
    detailSheet.label.textContent = task.title || task.ref;
    detailSheet.content.replaceChildren(node('p', t('Loading task details…', 'Načítám detail…'), 'control-secondary'));
    if (!detailSheet.dialog.open) detailSheet.dialog.showModal();
    try {
      const ref = encodeURIComponent(task.ref);
      const details = task.worktree
        ? await request(`/project/task/${encodeURIComponent(task.worktree)}/${ref}`)
        : { spec: task.run?.spec ? await request(`/project/spec/${ref}`) : null };
      if (detailSheet.dialog.open && token === detailRequest) detailSheet.content.replaceChildren(buildDetails(task, details));
    } catch (error) {
      if (token === detailRequest) detailSheet.content.replaceChildren(node('p', diagnostic(error.message), 'control-error'));
    }
  }

  function confirmMerge(task, pr) {
    mergeSheet.label.textContent = `${t('Confirm merge for PR', 'Potvrdit merge PR')} #${pr.number}`;
    const warning = node('p', t('This confirmation applies to this commit. AAI verifies checks and review before merging.', 'Potvrzení platí pro tento commit. AAI ověří kontroly a review před začleněním.'));
    const sha = node('code', pr.head, 'control-merge-head');
    const message = node('p');
    message.setAttribute('role', 'status');
    const localStatus = (text, error = false) => {
      message.textContent = text;
      message.classList.toggle('control-error', error);
    };
    const actions = node('div', undefined, 'control-actions');
    const confirm = button(`${t('Merge PR', 'Začlenit PR')} #${pr.number}`, () => {
      void act(confirm, '/project/pr/merge', { ...taskArguments(task), number: pr.number, head: pr.head }, taskKey(task), result => {
        updatePr(task, result.pr);
        confirm.remove();
        warning.textContent = result.pr?.mergeCommit
          ? `${t('Merged as', 'Začleněno jako')} ${result.pr.mergeCommit}. ${t('Post-merge CI', 'CI po začlenění')} · ${ciLabel(result.pr.postMergeCi)}.`
          : t('Merge requested. The result will appear on the pull request.', 'Pokyn ke sloučení byl přijat. Výsledek se objeví u PR.');
      }, localStatus);
    }, 'control-button control-danger');
    actions.append(button(t('Cancel', 'Zrušit'), () => mergeSheet.dialog.close()), confirm);
    mergeSheet.content.replaceChildren(warning, sha, message, actions);
    mergeSheet.dialog.showModal();
  }

  async function poll(force = false) {
    if (loading) {
      refreshRequested ||= force;
      return;
    }
    loading = true;
    try {
      const data = normalize(await request('/project'));
      project = data;
      renderBoardUpdate();
      void loadBoardUpdateDiscovery();
      const nextBoard = JSON.stringify([data.tasks, data.agents, data.worktrees, data.indexes]);
      const nextInbox = JSON.stringify(data.decisions);
      if (nextBoard !== boardSnapshot || force) {
        if (activeCheckout && !data.worktrees.some(item => item.id === activeCheckout)) activeCheckout = '';
        checkoutOptions(checkoutSelect, true);
        checkoutOptions(draftCheckout);
        checkoutSelect.value = activeCheckout;
        if (activeCheckout) draftCheckout.value = activeCheckout;
        skillsButton.disabled = !data.worktrees.length;
        newDraft.hidden = !data.worktrees.length;
        renderAgents(data.agents);
        renderBoard();
      }
      if (nextInbox !== inboxSnapshot || nextBoard !== boardSnapshot) {
        inbox.replaceChildren(...data.decisions.map(renderDecision));
      }
      boardSnapshot = nextBoard;
      inboxSnapshot = nextInbox;
    } catch (error) {
      status(diagnostic(error.message), true);
    } finally {
      loading = false;
      if (refreshRequested) {
        refreshRequested = false;
        void poll(true);
      }
    }
  }

  document.addEventListener('aai-live-language', () => {
    for (const apply of translations) apply();
    inboxSnapshot = '';
    showSkillSection(skillSection);
    void poll(true);
  });

  void poll();
  setInterval(poll, 5_000);
})();
