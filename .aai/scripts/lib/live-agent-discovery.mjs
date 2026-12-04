import { accessSync, constants, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { isAbsolute, join } from 'node:path';

const REGISTRY = Object.freeze([
  { id: 'codex', label: 'Codex', npmEntry: ['@openai', 'codex', 'bin', 'codex.js'], actions: ['intake', 'ship'] },
  { id: 'claude', label: 'Claude Code', npmEntry: ['@anthropic-ai', 'claude-code', 'cli.js'], actions: ['intake', 'ship'] },
  { id: 'gemini', label: 'Gemini CLI', actions: [] },
  { id: 'antigravity', label: 'Antigravity', apps: ['Antigravity.app', 'Antigravity IDE.app'], actions: [] },
  { id: 'copilot', label: 'GitHub Copilot CLI', actions: [] },
  { id: 'grok', label: 'Grok', commands: ['grok', 'grok-cli'], apps: ['Grok Bot.app'], actions: [] },
  { id: 'hermes', label: 'Hermes Agent', commands: ['hermes', 'hermes-agent'], actions: [] },
  { id: 'vibe', label: 'Mistral / Vibe', commands: ['vibe', 'mistral-vibe'], apps: ['Vibe.app'], actions: [] },
  { id: 'opencode', label: 'OpenCode', actions: [] },
]);

function isFile(path, executable = false) {
  try {
    if (!statSync(path).isFile()) return false;
    if (executable) accessSync(path, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

// Windows npm shims are detected but never executed through cmd.exe. Resolve
// the registered JavaScript entry and launch it with Node and a typed argv.
export function detectLiveAgents({
  path = process.env.PATH ?? '', platform = process.platform, node = process.execPath,
  desktopDirs = platform === 'darwin' ? ['/Applications', join(homedir(), 'Applications')] : [],
} = {}) {
  const win = platform === 'win32';
  const dirs = path.split(win ? ';' : ':').map(dir => dir.trim().replace(/^"(.*)"$/, '$1')).filter(isAbsolute);
  return REGISTRY.map(({ id, label, commands = [id], apps = [], npmEntry, actions }) => {
    let launch;
    let cli = false;
    for (const dir of dirs) {
      for (const command of commands) {
        const binary = join(dir, win ? `${command}.exe` : command);
        if (isFile(binary, !win)) {
          cli = true;
          launch = { executable: binary, prefix: [] };
          break;
        }
        if (!win || !isFile(join(dir, `${command}.cmd`))) continue;
        cli = true;
        if (!npmEntry) continue;
        const entry = join(dir, 'node_modules', ...npmEntry);
        if (isFile(entry)) {
          launch = { executable: node, prefix: [entry] };
          break;
        }
      }
      if (launch) break;
    }
    const desktop = desktopDirs.some(dir => apps.some(app => isFile(join(dir, app, 'Contents', 'Info.plist'))));
    const detected = cli || desktop;
    const available = Boolean(launch && actions.length);
    const reason = available ? null : !detected ? 'Příkaz nebyl nalezen v PATH.'
      : actions.length ? 'Tento spouštěč AAI neumí bezpečně předat argumenty.'
      : 'Agent je nainstalovaný, ale řídicí panel pro něj zatím nemá ověřený adaptér.';
    const reasonCode = available ? null : !detected ? 'not-found' : actions.length ? 'unsupported-launcher' : 'no-adapter';
    return { id, label, detected, cli, desktop, available, reason, reasonCode, actions: available ? actions : [], ...(available ? { launch } : {}) };
  });
}
