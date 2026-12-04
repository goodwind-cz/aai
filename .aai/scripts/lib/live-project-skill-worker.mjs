import { runClaimedProjectSkill } from './live-project-skills.mjs';

const [id, launcher] = process.argv.slice(2);
if (/^[a-f0-9-]{36}$/.test(id ?? '') && /^[1-9]\d*$/.test(launcher ?? '')) {
  await runClaimedProjectSkill(process.cwd(), id, Number(launcher));
}
