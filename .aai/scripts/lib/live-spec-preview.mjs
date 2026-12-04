import { splitTableCells } from './docs-model.mjs';

const escape = text => text.replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]);

function inline(text) {
  const tokens = /\x60([^\x60]+)\x60|\*\*([^*]+)\*\*|\*([^*]+)\*|\[([^\]]+)\]\(([^)]+)\)/g;
  let html = '';
  let offset = 0;
  for (const match of text.matchAll(tokens)) {
    html += escape(text.slice(offset, match.index));
    const [token, code, bold, emphasis, label, href] = match;
    if (code) html += `<code>${escape(code)}</code>`;
    else if (bold) html += `<strong>${escape(bold)}</strong>`;
    else if (emphasis) html += `<em>${escape(emphasis)}</em>`;
    else if (/^https?:\/\/[^\s]+$/i.test(href)) {
      html += `<a href="${escape(href)}" rel="noreferrer">${escape(label)}</a>`;
    } else html += escape(label);
    offset = match.index + token.length;
  }
  return html + escape(text.slice(offset));
}

function tableCells(line, tag) {
  return splitTableCells(line.trim()).map(cell => `<${tag}>${inline(cell.replaceAll('\\|', '|'))}</${tag}>`).join('');
}

export function specPreview(markdown) {
  const lines = markdown.replace(/\r\n?/g, '\n').split('\n');
  const frontmatterEnd = lines[0].trim() === '---' ? lines.findIndex((line, i) => i > 0 && line.trim() === '---') : -1;
  let index = frontmatterEnd + 1;
  let paragraph = [];
  const blocks = [];
  const flush = () => {
    if (paragraph.length) blocks.push(`<p>${inline(paragraph.join(' '))}</p>`);
    paragraph = [];
  };
  while (index < lines.length) {
    const line = lines[index++].trim();
    const heading = /^(#{1,6})\s+(.+)$/.exec(line);
    const fence = /^(\x60{3,}|~{3,})(.*)$/.exec(line);
    const list = /^(?:([-+*])|(\d+)[.)])\s+(.+)$/.exec(line);
    if (!line) { flush(); continue; }
    if (fence) {
      flush();
      const code = [];
      const end = new RegExp(`^${fence[1][0]}{${fence[1].length},}\\s*$`);
      while (index < lines.length && !end.test(lines[index].trim())) code.push(lines[index++]);
      if (index < lines.length) index++;
      blocks.push(`<pre><code>${escape(code.join('\n'))}</code></pre>`);
    } else if (line.startsWith('<!--')) {
      flush();
      let comment = line;
      while (!comment.includes('-->') && index < lines.length) comment = lines[index++];
    } else if (heading) {
      flush();
      const tag = `h${Math.min(heading[1].length + 2, 6)}`;
      blocks.push(`<${tag}>${inline(heading[2])}</${tag}>`);
    } else if (line.startsWith('|') && /^\|(?:\s*:?-{3,}:?\s*\|)+$/.test(lines[index]?.trim() ?? '')) {
      flush();
      index++;
      const rows = [];
      while (lines[index]?.trim().startsWith('|')) rows.push(`<tr>${tableCells(lines[index++], 'td')}</tr>`);
      blocks.push(`<div class="spec-table"><table><thead><tr>${tableCells(line, 'th')}</tr></thead><tbody>${rows.join('')}</tbody></table></div>`);
    } else if (list) {
      flush();
      const ordered = Boolean(list[2]);
      const tag = ordered ? 'ol' : 'ul';
      const items = [list[3]];
      const marker = ordered ? /^\d+[.)]\s+(.+)$/ : /^[-+*]\s+(.+)$/;
      for (let next; (next = marker.exec(lines[index]?.trim() ?? '')); index++) items.push(next[1]);
      const start = ordered && list[2] !== '1' ? ` start="${list[2]}"` : '';
      blocks.push(`<${tag}${start}>${items.map(item => `<li>${inline(item)}</li>`).join('')}</${tag}>`);
    } else paragraph.push(line);
  }
  flush();
  return blocks.join('');
}
