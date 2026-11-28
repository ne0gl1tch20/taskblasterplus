import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const html = readFileSync('assets/web/index.html', 'utf8');
const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)];
if (scripts.length !== 1) {
  throw new Error(\`Expected one bundled application script, found \${scripts.length}.\`);
}

const checked = spawnSync(process.execPath, ['--check'], {
  input: scripts[0][1],
  encoding: 'utf8',
});
if (checked.status !== 0) {
  process.stderr.write(checked.stderr || checked.stdout);
  process.exit(checked.status ?? 1);
}

for (const required of [
  'TaskBlasterBridgeReceive',
  'data-filter="upcoming"',
  'data-filter="overdue"',
  'prefers-reduced-motion',
]) {
  if (!html.includes(required)) throw new Error(\`Missing required web UI contract: \${required}\`);
}

if (/<script[^>]+src=["']https?:/i.test(html)) {
  throw new Error('Remote scripts are not allowed in the privileged local WebView.');
}

console.log('Bundled HTML and JavaScript validation passed.');
