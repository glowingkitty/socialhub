import assert from 'node:assert/strict';
import { test } from 'node:test';
import { rerun } from './ui-rerun.mjs';

const helpers = (tap = 'tap()') => `import XCTest

extension XCUIApplication {
    // opens the row
    func pick(_ id: String) {
        buttons[id].${tap}
    }

    func scroll() {
        swipeUp()
    }
}
`;
const classOf = (name, body) => `import XCTest\n\n@MainActor\nfinal class ${name}: XCTestCase {\n${body}}\n`;
const member = (name, line, more = '') => `    ${more}func ${name}() {\n        ${line}\n    }\n\n`;
const files = (tap) => ({
  'helpers.swift': helpers(tap),
  'A.swift': classOf('A', member('testPicks', 'app.pick("x")') + member('testScrolls', 'app.scroll()')),
  'B.swift': classOf('B', member('testOne', 'open()') + member('testTwo', 'app.scroll()') + member('open', 'app.pick("y")', 'private ')),
  'C.swift': classOf('C', member('testPlain', 'app.tap()')),
});
const selection = ['A/testPicks', 'A/testScrolls', 'B/testOne', 'B/testTwo', 'C/testPlain'];
const run = (after, more = {}) => rerun({ before: files(), after, selection, had: selection, red: [], ...more });

test('only callers of the changed helper run again; a class whose own helper calls it runs as a whole', () => {
  assert.deepEqual(run(files('press()')), ['A/testPicks', 'B/testOne', 'B/testTwo']);
});
test('a red test and a test without an earlier result always run', () => {
  assert.deepEqual(run(files('press()'), { red: ['C/testPlain'] }), ['A/testPicks', 'B/testOne', 'B/testTwo', 'C/testPlain']);
  assert.deepEqual(run(files(), { had: selection.slice(1) }), ['A/testPicks']);
});
test('a helper calling the changed helper passes it on', () => {
  const chain = (tap) => ({ ...files(tap), 'more.swift': 'func openAll(_ app: XCUIApplication) {\n    app.pick("z")\n}\n', 'C.swift': classOf('C', member('testPlain', 'openAll(app)')) });
  assert.ok(rerun({ before: chain(), after: chain('press()'), selection, had: selection, red: [] }).includes('C/testPlain'));
});
test('a changed test runs again alone', () => {
  const after = { ...files(), 'C.swift': classOf('C', member('testPlain', 'app.press()')) };
  assert.deepEqual(run(after), ['C/testPlain']);
});
test('anything not clearly understood means all tests', () => {
  assert.equal(run({ ...files(), 'new.swift': 'import XCTest\n' }), null, 'a new file');
  assert.equal(run({ ...files(), 'C.swift': files()['C.swift'].replace('C: XCTestCase', 'C: Base') }), null, 'another base class');
  assert.equal(run({ ...files(), 'C.swift': `#if os(iOS)\n${files()['C.swift']}#endif\n` }), null, 'a compiler switch');
  assert.equal(run({ ...files(), 'C.swift': files()['C.swift'].replace('import XCTest', 'import XCTest\nimport UIKit') }), null, 'another import');
  assert.equal(rerun({ before: files(), after: files('press()'), selection: ['A'], had: ['A'], red: [] }), null, 'a whole class selected');
});
test('test classes on a base class of their own count too, and a changed base class reaches them', () => {
  const base = (line) => `import XCTest\n\nclass Base: XCTestCase {\n${member('start', line)}}\n`;
  const based = (tap, line = 'launch()') => ({ ...files(tap), 'Base.swift': base(line), 'C.swift': classOf('C', member('testPlain', 'app.pick("c")')).replace('XCTestCase {', 'Base {') });
  assert.ok(rerun({ before: based(), after: based('press()'), selection, had: selection, red: [] }).includes('C/testPlain'));
  assert.deepEqual(rerun({ before: based(), after: based('tap()', 'other()'), selection, had: selection, red: [] }), ['C/testPlain']);
});
