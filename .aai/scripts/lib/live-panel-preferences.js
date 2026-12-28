(() => {
  const root = document.documentElement;
  const systemTheme = matchMedia('(prefers-color-scheme: dark)');
  const languageKey = 'aai-live:language';
  const themeKey = 'aai-live:theme';

  // Published server messages remain backward-compatible for API consumers.
  const messages = new Map([
    ['Očekávám JSON.', 'Expected JSON.'],
    ['Požadavek je příliš dlouhý.', 'The request is too large.'],
    ['Požadavek musí být objekt.', 'Expected a JSON object.'],
    ['Adresář odpovědí není součástí tohoto checkoutu.', 'The answer directory is outside this checkout.'],
    ['Evidence odpovědí musí být místní soubor.', 'The answer ledger must be a local file.'],
    ['Pracovní kopie není součástí tohoto projektu.', 'This checkout does not belong to the project.'],
    ['Zadej odpověď.', 'Enter an answer.'],
    ['Tento PR není doložený u vybrané úlohy.', 'This PR is not recorded on the selected task.'],
    ['Načti aktuální stav a potvrď přesný commit PR.', 'Refresh the PR status and confirm the exact commit.'],
    ['Začlenění už probíhá.', 'A merge is already in progress.'],
    ['Přístup je povolen jen z místního panelu.', 'Only the local dashboard can access this route.'],
    ['Neznámý přehled.', 'Unknown view.'],
    ['Nepodporovaná akce.', 'Unsupported action.'],
    ['Tato otázka už není dostupná.', 'This question is no longer available.'],
    ['Vyber úlohu.', 'Choose a task.'],
    ['Neznámá akce.', 'Unknown action.'],
    ['Stav úlohy už tuto akci neumožňuje.', 'The task no longer permits this action.'],
    ['Zvolený agent nebo akce nejsou dostupné.', 'The selected agent or action is unavailable.'],
    ['Běh skončil před potvrzením výsledku.', 'The run stopped before confirming its result.'],
    ['Nový běh se nepodařilo převzít.', 'The new run could not be claimed.'],
    ['V projektu musí být právě jeden odpovídající draft.', 'The project must contain exactly one matching draft.'],
    ['Tento běh ještě nemá uloženou specifikaci.', 'This run has no saved specification yet.'],
    ['Agent se připojil k nesprávné relaci.', 'The agent joined the wrong session.'],
    ['Agent nepotvrdil výsledek ve správné relaci.', 'The agent did not confirm the result in the expected session.'],
    ['Agent neurčil druh příjmu.', 'The agent did not identify an intake type.'],
    ['Výsledek příjmu patří jiné úloze.', 'The intake result belongs to another task.'],
    ['AAI nepotvrdilo uložení pravidla.', 'AAI did not confirm that the rule was saved.'],
    ['V tomto checkoutu už běží jiná úloha.', 'Another task is already running in this checkout.'],
    ['Úlohu nelze jednoznačně najít v pracovní kopii.', 'The task could not be identified unambiguously in this checkout.'],
    ['Důkaz pro tuto kontrolu úlohy není dostupný.', 'Evidence for this check is unavailable.'],
    ['Důkaz už není v pracovní kopii.', 'The evidence is no longer in this checkout.'],
    ['Zadej název na jednom řádku a popis úlohy.', 'Enter a single-line title and task description.'],
    ['Pro přípravu draftu spusť dostupného agenta s podporou příjmu.', 'Draft preparation needs an available agent with intake support.'],
    ['Agent nepotvrdil platný anglický návrh. Draft nebyl uložen.', 'The agent did not return a valid English draft.'],
    ['Název musí obsahovat písmeno nebo číslici pro identifikátor.', 'The title must contain a letter or digit to form an ID.'],
    ['Složka pro draft musí být součástí této pracovní kopie.', 'The draft folder must be in this checkout.'],
    ['Úloha s tímto identifikátorem už existuje.', 'A task with this ID already exists.'],
    ['Zadej platné číslo pull requestu.', 'Enter a valid pull request number.'],
    ['Projekt nemá dostupný vzdálený repozitář origin.', 'The project has no available origin remote.'],
    ['Nastavená platforma PR neodpovídá vzdálenému repozitáři origin.', 'The configured PR platform does not match the origin remote.'],
    ['Tento panel ovládá PR na GitHubu, kde lze merge podmínit přesným commitem.', 'This dashboard manages GitHub PRs where merging can require the exact head commit.'],
    ['Z origin nelze jednoznačně určit GitHub repozitář.', 'A single GitHub repository could not be resolved from origin.'],
    ['Odkaz na PR nepatří tomuto projektu.', 'The PR link belongs to another project.'],
    ['Platforma nepotvrdila identitu nebo stav požadovaného PR.', 'The platform did not confirm the identity or status of the requested PR.'],
    ['Potvrď přesný commit zobrazený u PR.', 'Confirm the exact commit displayed for this PR.'],
    ['Pro tento PR už probíhá ověření merge.', 'A merge check for this PR is already in progress.'],
    ['Commit PR se změnil. Znovu načti stav a potvrď nový commit.', 'The PR head changed. Refresh its status and confirm the new commit.'],
    ['GitHub původní merge ještě nepotvrdil. Znovu načti stav PR.', 'GitHub has not confirmed the earlier merge yet. Refresh the PR status.'],
    ['Merge lze potvrdit pouze u otevřeného PR, který je připravený k recenzi.', 'Only an open PR ready for review can be merged.'],
    ['Výchozí repozitář gh se liší od origin projektu.', 'The default GitHub CLI repository differs from the project origin.'],
    ['AAI už merge nevydalo. Načti znovu stav PR a jeho commit.', 'AAI did not issue a merge. Refresh the PR status and head.'],
    ['AAI nevrátilo ověřitelné potvrzení merge.', 'AAI did not return verifiable merge confirmation.'],
    ['Potvrzený příkaz AAI neodpovídá tomuto PR a commitu.', 'The confirmed AAI command does not match this PR and commit.'],
    ['Pokyn k merge byl odeslán, ale GitHub zatím nepotvrdil jeho výsledek. Načti stav PR.', 'The merge was requested. Refresh the PR status to check the GitHub result.'],
    ['GitHub po odeslání hlásí jiný commit PR. Merge původního commitu nelze potvrdit.', 'GitHub returned a different head after the merge request. The original head cannot be verified.'],
    ['GitHub nevrátil ověřitelný commit po merge. Načti znovu stav PR.', 'GitHub did not return a verifiable merge commit. Refresh the PR status.'],
    ['Neplatná žádost o ukončení běhu.', 'Invalid request to end the run.'],
    ['Běh byl zrušen operátorem.', 'The run was cancelled by the operator.'],
    ['Běh byl předán jinam.', 'The run was handed over elsewhere.'],
    ['Předchozí agent se v tomto checkoutu ještě ukončuje.', 'The previous agent in this checkout is still stopping.'],
  ]);
  const diagnosticPrefixes = new Map([
    ['Nelze přečíst stav PR', 'Could not load PR status'],
    ['Nelze přečíst CI po merge', 'Could not load post-merge CI'],
    ['Nelze ověřit cílový repozitář', 'Could not verify the target repository'],
    ['Draft se nepodařilo uložit', 'Could not save the draft'],
    ['Běh vlastní jiný server Live', 'The run is owned by another Live server'],
    ['Hostitel agentovi odepřel příkazy', 'The host denied the agent commands'],
    ['Příprava pracovní kopie selhala: cesta už existuje a zůstává beze změny', 'Could not prepare the worktree: the path already exists and is left unchanged'],
    ['Příprava pracovní kopie selhala: větev už existuje a zůstává beze změny', 'Could not prepare the worktree: the branch already exists and is left unchanged'],
    ['Příprava pracovní kopie selhala', 'Could not prepare the worktree'],
    ['Tato pracovní kopie se teprve připravuje.', 'This worktree is still being prepared.'],
    ['Server Live se ukončuje.', 'The Live server is stopping.'],
    ['Příprava vlastní kopie selhala: cesta už existuje a zůstává beze změny', 'Could not prepare the own clone: the path already exists and is left unchanged'],
    ['Příprava vlastní kopie selhala', 'Could not prepare the own clone'],
    ['Vlastní kopie tohoto běhu už neexistuje', 'The own clone of this run no longer exists'],
    ['Úloha už pokračuje v této pracovní kopii; Codex ship začíná vždy ve vlastní nové kopii. Dokonči ji zde nebo ji přiřaď agentovi Claude Code.', 'This task is already in progress in this checkout; a Codex ship always starts in its own new clone. Finish it here or assign it to Claude Code.'],
    ['Pull request z výsledku agenta se nepodařilo ověřit', 'The pull request in the agent\'s result could not be verified'],
  ]);

  function read(key) {
    try { return localStorage.getItem(key); } catch { return null; }
  }

  function save(key, value) {
    try { localStorage.setItem(key, value); } catch { /* Preferences still work for this page. */ }
  }

  const savedLanguage = read(languageKey);
  root.lang = ['en', 'cs'].includes(savedLanguage) ? savedLanguage :
    (/^cs(?:-|$)/i.test(navigator.language) ? 'cs' : 'en');
  let theme = read(themeKey);
  if (!['light', 'dark'].includes(theme)) theme = 'system';

  function applyTheme() {
    root.dataset.theme = theme === 'system' ? (systemTheme.matches ? 'dark' : 'light') : theme;
  }

  applyTheme();
  systemTheme.addEventListener('change', applyTheme);
  window.aaiLiveUi = {
    t: (en, cs) => root.lang === 'cs' ? cs : en,
    diagnostic(value) {
      if (root.lang === 'cs' || typeof value !== 'string') return value;
      if (messages.has(value)) return messages.get(value);
      for (const [prefix, label] of diagnosticPrefixes) {
        if (value.startsWith(prefix)) return label + value.slice(prefix.length);
      }
      return value;
    },
    get theme() { return theme; },
    setTheme(value) {
      if (!['system', 'light', 'dark'].includes(value)) return;
      theme = value;
      save(themeKey, value);
      applyTheme();
    },
    setLanguage(value) {
      if (!['en', 'cs'].includes(value) || root.lang === value) return;
      root.lang = value;
      save(languageKey, value);
      document.dispatchEvent(new Event('aai-live-language'));
    },
  };
})();
