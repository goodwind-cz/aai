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
  const capability = document.body.dataset.capability;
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
  });
  const groups = () => [
    { id: 'waiting', label: t('Needs your decision', 'Čeká na tebe') },
    { id: 'running', label: t('In progress', 'Rozpracované') },
    { id: 'pull-request', label: t('Pull requests', 'Pull requesty') },
    { id: 'draft', label: t('Drafts', 'Drafty') },
    { id: 'blocked', label: t('Interrupted and blocked', 'Přerušené a blokované') },
    { id: 'done', label: t('Done', 'Dokončené') },
  ];
  const pending = new Set();
  const selections = new Map();
  const checkedPrs = new Map();
  const openedGroups = new Set();
  const writtenAnswers = new Map();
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
    const run = task.run;
    if (run?.state === 'done') return run.mode === 'ship' ? t('Handed off for review', 'Předáno k review') : t('Intake complete', 'Příjem zadání dokončen');
    return states()[run?.state] || phaseLabel(task.phase || run?.phase) || groups().find(group => group.id === task.status)?.label || t('Status unavailable', 'Stav není k dispozici');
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
    };
  }

  async function request(route, body) {
    const headers = { 'x-aai-live-token': capability };
    const options = { cache: 'no-store', headers };
    if (body !== undefined) {
      options.method = 'POST';
      headers['content-type'] = 'application/json';
      options.body = JSON.stringify(body);
    }
    const response = await fetch(route, options);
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
      activeGroup = 'draft';
      search = '';
      searchInput.value = '';
    });
  });
  newDraft.append(draftForm);
  header.append(heading, newDraft);

  const stats = node('div', undefined, 'control-metrics');
  localize(stats, 'ariaLabel', 'Project summary', 'Souhrn projektu');
  const toolbar = node('div', undefined, 'control-toolbar');
  const filters = node('div', undefined, 'control-filters');
  localize(filters, 'ariaLabel', 'Task status', 'Stav úlohy');
  const searchInput = node('input', undefined, 'control-search');
  searchInput.type = 'search';
  localize(searchInput, 'placeholder', 'Search by title or ID', 'Hledat název nebo ID');
  localize(searchInput, 'ariaLabel', 'Search by title or ID', 'Hledat název nebo ID');
  searchInput.addEventListener('input', () => { search = searchInput.value.trim(); renderBoard(); });
  const checkoutSelect = node('select');
  localize(checkoutSelect, 'ariaLabel', 'Filter by checkout', 'Filtrovat checkout');
  checkoutSelect.addEventListener('change', () => {
    activeCheckout = checkoutSelect.value;
    if (activeCheckout) draftCheckout.value = activeCheckout;
    renderBoard();
  });
  toolbar.append(filters, checkoutSelect, searchInput);
  const inventory = node('details', undefined, 'control-agent-inventory');
  inventory.append(localize(node('summary'), 'textContent', 'Detected agents', 'Zjištění agenti'));
  const agentList = node('div', undefined, 'control-agent-list');
  inventory.append(agentList);
  const groupHost = node('div', undefined, 'control-groups');
  shell.append(header, stats, toolbar, inventory, groupHost);
  board.replaceChildren(shell);

  const existingProjectHeading = document.querySelector('#project > h2');
  if (existingProjectHeading) existingProjectHeading.hidden = true;

  function metric(label, count, group) {
    const el = button('', () => { activeGroup = group; renderBoard(); }, 'control-metric');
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
          : agent.detected ? t('Installed, with no dashboard launcher.', 'Klient je nainstalovaný, tento panel ho nemůže spustit.')
            : t('Launcher not found.', 'Spouštěč se v prostředí nenašel.'));
      const row = node('div', undefined, 'control-agent-row');
      row.append(node('strong', label), node('span', note, agent.available ? 'control-available' : 'control-secondary'));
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
    if (task.status !== 'draft' || (task.run && task.run.state !== 'assigned')) return;
    const key = taskKey(task);
    const run = task.run;
    const actions = node('div', undefined, 'control-actions');
    const select = node('select');
    select.setAttribute('aria-label', `${t('Agent for', 'Agent pro')} ${task.title}`);
    for (const agent of agents) {
      const option = new Option(displayAgent(agent.id) + (agent.available ? '' : t(' · unavailable', ' · nedostupný')), agent.id);
      option.disabled = !agent.available;
      select.append(option);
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

  function renderTask(task) {
    const card = node('article', undefined, `control-task control-tone-${task.status}`);
    const caption = node('div', undefined, 'control-task-caption');
    caption.append(node('code', task.ref), node('span', checkoutLabel(task.worktree)));
    const heading = node('h4', task.title || task.ref);
    const info = node('div', undefined, 'control-task-meta');
    const run = task.run;
    info.append(node('span', runStatus(task), 'control-state'));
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
    assignActions(task, card, project.agents);
    if (currentPr(task) || task.status === 'pull-request') card.append(renderPr(task));
    const actions = node('div', undefined, 'control-actions control-task-bottom');
    actions.append(detail);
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
    if (task.worktree && run?.mode === 'intake' && run.state === 'done' &&
        project.agents.find(agent => agent.available && agent.id === run.agent)?.actions?.includes('ship')) {
      const ship = button(t('Continue with aai-ship', 'Pokračovat přes aai-ship'), () => {
        void act(ship, '/project/start', { ...taskArguments(task), mode: 'ship' }, taskKey(task));
      }, 'control-button control-primary');
      ship.disabled = pending.has(taskKey(task));
      actions.append(ship);
    }
    card.append(actions);
    return card;
  }

  function renderBoard() {
    if (!project) return;
    const { tasks, worktrees } = project;
    const scoped = tasks.filter(task => activeCheckout ? task.worktree === activeCheckout : task.preferred !== false);
    const count = id => scoped.filter(task => task.status === id).length;
    const word = (n, labels) => labels[n === 1 ? 0 : n >= 2 && n <= 4 ? 1 : 2];
    const checkoutCount = worktrees.length || 1;
    checkoutSummary.textContent = `${scoped.length} ${word(scoped.length, t(['task', 'tasks', 'tasks'], ['úloha', 'úlohy', 'úloh']))} · ${
      activeCheckout ? checkoutLabel(activeCheckout) : `${checkoutCount} ${word(checkoutCount, t(['checkout', 'checkouts', 'checkouts'], ['checkout', 'checkouty', 'checkoutů']))}`}`;
    stats.replaceChildren(
      metric(t('Needs your decision', 'Čeká na tebe'), count('waiting'), 'waiting'),
      metric(t('In progress', 'Rozpracované'), count('running'), 'running'),
      metric(t('Pull requests', 'Pull requesty'), count('pull-request'), 'pull-request'),
      metric(t('Done', 'Dokončené'), count('done'), 'done'),
    );
    filters.replaceChildren(...[{ id: 'all', label: t('All', 'Vše') }, ...groups()].map(group => {
      const filter = button(group.label, () => { activeGroup = group.id; renderBoard(); }, 'control-filter');
      filter.setAttribute('aria-pressed', String(activeGroup === group.id));
      return filter;
    }));
    const needle = search.toLocaleLowerCase(document.documentElement.lang);
    const visible = scoped.filter(task => !needle || `${task.title} ${task.ref}`.toLocaleLowerCase(document.documentElement.lang).includes(needle));
    groupHost.replaceChildren();
    for (const group of groups()) {
      if (activeGroup !== 'all' && activeGroup !== group.id) continue;
      const matches = visible.filter(task => task.status === group.id);
      if (!matches.length) continue;
      const section = node('section', undefined, `control-group control-tone-${group.id}`);
      const title = node('h3', group.label);
      title.append(node('span', matches.length, 'control-count'));
      section.append(title);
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
    } else if (decision.token) {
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
        if (input.value.trim()) void act(send, route, { choice: input.value.trim(), worktree: decision.worktree }, key, () => writtenAnswers.delete(key), localStatus);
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

  function buildDetails(task, details) {
    const body = node('div', undefined, 'control-detail-body');
    const stripe = node('div', undefined, 'control-detail-intro');
    stripe.append(node('code', task.ref), node('span', checkoutLabel(task.worktree)), node('span', runStatus(task)));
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
      const nextBoard = JSON.stringify([data.tasks, data.agents, data.worktrees]);
      const nextInbox = JSON.stringify(data.decisions);
      if (nextBoard !== boardSnapshot || force) {
        if (activeCheckout && !data.worktrees.some(item => item.id === activeCheckout)) activeCheckout = '';
        checkoutOptions(checkoutSelect, true);
        checkoutOptions(draftCheckout);
        checkoutSelect.value = activeCheckout;
        if (activeCheckout) draftCheckout.value = activeCheckout;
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
    void poll(true);
  });

  void poll();
  setInterval(poll, 5_000);
})();
