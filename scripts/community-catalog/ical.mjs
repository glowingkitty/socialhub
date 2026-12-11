export function unescapeText(v) {
  return v.replace(/\\([\\;,nN])/g, (_, c) => (c === 'n' || c === 'N' ? '\n' : c));
}
/** Parse into a list of VEVENTs: { NAME: [{ params, value }] }. Other components are ignored. */
export function parseIcs(raw) {
  const lines = raw.replace(/\r\n/g, '\n').replace(/\n[ \t]/g, '').split('\n');
  const events = [];
  const stack = [];
  let cal = {};
  let cur = null;
  for (const line of lines) {
    if (!line) continue;
    if (line.startsWith('BEGIN:')) {
      const comp = line.slice(6).trim().toUpperCase();
      stack.push(comp);
      if (comp === 'VEVENT' && stack.length === 2) cur = {};
      continue;
    }
    if (line.startsWith('END:')) {
      const comp = stack.pop();
      if (comp === 'VEVENT' && cur) { events.push(cur); cur = null; }
      continue;
    }
    // name;param=value;param="v:al":value
    let i = 0, inQ = false;
    for (; i < line.length; i++) {
      const c = line[i];
      if (c === '"') inQ = !inQ;
      else if (c === ':' && !inQ) break;
    }
    const head = line.slice(0, i), value = line.slice(i + 1);
    const parts = head.split(';');
    const name = parts[0].toUpperCase();
    const params = {};
    for (const p of parts.slice(1)) {
      const eq = p.indexOf('=');
      if (eq > 0) params[p.slice(0, eq).toUpperCase()] = p.slice(eq + 1).replace(/^"|"$/g, '');
    }
    const target = cur ?? (stack.length === 1 ? cal : null);
    if (!target) continue;
    (target[name] ??= []).push({ params, value });
  }
  return { cal, events };
}

