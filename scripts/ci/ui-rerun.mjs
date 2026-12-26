// A change of UI test files alone (26 Dec 2026): the app is the same, so tests that neither changed nor call anything that
// changed keep their result. This finds the ones that have to run again: every test whose own text changed, every test that
// calls a changed helper, directly or through other helpers. Anything it does not clearly understand gives null: run all.
const declaration = /^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:private|fileprivate|public|internal|static|final|override|mutating|class(?=\s+func)|nonisolated|lazy|weak)\s+)*(func|var|let|class|struct|enum|protocol|extension|typealias|actor)\s+`?([\w.]+)/;

/** The parts of a Swift file: [{ block, kind, open, name, text }]; `name` null is the head of a block. */
export function pieces(source) {
  const found = [];
  let block = null;
  let current = null;
  let lead = [];
  const lines = source.split('\n');
  for (const line of lines) {
    if (block) {
      if (line === '}') { block = null; current = null; lead = []; continue; }
      const member = /^ {4}\S/.test(line) ? line.slice(4).match(declaration) : null;
      if (/^ {4}(\/\/|@\w+(\([^)]*\))?\s*$)/.test(line)) { lead.push(line); continue; }
      if (member) { current = { ...block, name: member[2], text: '' }; found.push(current); }
      current.text += `${lead.join('\n')}\n${line}\n`;
      lead = [];
      continue;
    }
    // A compiler switch around whole parts counts as the head of the file: a change to it means all tests.
    if (/^#(if|else|elseif|endif)\b/.test(line)) { found.push({ block: '', kind: 'head', open: false, name: null, text: line }); lead = []; continue; }
    const top = line.match(declaration);
    if (top) {
      const [, kind, name] = top;
      const type = !['func', 'var', 'let', 'typealias'].includes(kind);
      const owner = { block: name, kind, open: kind === 'class' && !/\bfinal\b/.test(line) };
      current = { ...owner, name: type ? null : name, text: `${line}\n` };
      found.push(current);
      // Only the plain form "head {" ... "}" is understood.
      if (/\{\s*$/.test(line)) block = owner; else if (type && !/\}\s*$/.test(line)) return null;
      lead = [];
    } else if (line.trim() && !/^(import |\/\/|@\w+(\([^)]*\))?\s*$|\/\/\/)/.test(line)) return null;
    else if (/^(import |@)/.test(line)) found.push({ block: '', kind: 'head', open: false, name: null, text: line });
  }
  return block ? null : found;
}

const textsOf = (list) => {
  const map = new Map();
  for (const { block, kind, name, text } of list) { const key = `${kind} ${block} ${name}`; map.set(key, (map.get(key) ?? '') + text); }
  return map;
};

/**
 * Which of `selection` ("Class/test") must run again. `before`, `after`: file -> text of all UI test files; `red`: tests without a
 * green result; `had`: the tests that ran before. null: run all.
 */
export function rerun({ before, after, selection, had, red }) {
  if (JSON.stringify(Object.keys(before).sort()) !== JSON.stringify(Object.keys(after).sort())) return null;
  if (selection.some((id) => !/^\w+\/\w+$/.test(id))) return null;
  const all = [];
  const names = new Set(); // changed helpers, by name
  const classes = new Set(); // classes that run again as a whole
  const tests = new Set(red);
  for (const file of Object.keys(after)) {
    const now = pieces(after[file]);
    if (!now) return null;
    all.push(...now);
    if (before[file] === after[file]) continue;
    const old = pieces(before[file]);
    if (!old) return null;
    const [was, is] = [textsOf(old), textsOf(now)];
    let differences = 0;
    for (const key of new Set([...was.keys(), ...is.keys()])) {
      if (was.get(key) === is.get(key)) continue;
      differences++;
      const piece = [...now, ...old].find(({ block, kind, name }) => `${kind} ${block} ${name}` === key);
      if (piece.name === null) return null; // a type's own line, an import, a switch for the whole file
      mark(piece);
    }
    if (!differences) return null; // something changed that no part shows
  }
  function mark(piece) {
    if (['class', 'extension'].includes(piece.kind) && /^test/.test(piece.name)) { tests.add(`${piece.block}/${piece.name}`); return; }
    // A helper inside a class: the whole class runs again, whatever it is built on, and so does all that names the class.
    if (piece.kind === 'class') { classes.add(piece.block); names.add(piece.block); if (piece.open) names.add(piece.name); return; }
    names.add(piece.name);
    if (piece.kind !== 'extension') names.add(piece.block);
  }
  for (let size = -1; size !== names.size + classes.size + tests.size;) {
    size = names.size + classes.size + tests.size;
    if (!names.size) break;
    const used = new RegExp(`(?<![\\w])(?:${[...names].map((name) => name.replaceAll('.', '\\.')).join('|')})(?![\\w])`);
    for (const piece of all) {
      if (!used.test(piece.text)) continue;
      if (piece.name !== null) mark(piece);
      else if (piece.kind === 'class') { classes.add(piece.block); names.add(piece.block); } else if (!['extension', 'head'].includes(piece.kind)) names.add(piece.block);
    }
  }
  return selection.filter((id) => !had.includes(id) || tests.has(id) || classes.has(id.split('/')[0]));
}
