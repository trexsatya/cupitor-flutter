// The script a tab's page runs as the tab is hidden (lib/browser_tab.dart): the
// page lets go of its focused text field, so keys typed afterwards can't land
// in a page that is no longer on screen.
//
//   node --test test/js/browser_tab_focus.test.mjs
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

function dartConst(file, name) {
  const source = readFileSync(new URL(`../../lib/${file}`, import.meta.url), 'utf8');
  const m = source.match(new RegExp(`const String ${name} = '''([\\s\\S]*?)''';`));
  if (!m) throw new Error(`${name} not found in ${file}`);
  return m[1];
}

const RELEASE = dartConst('browser_tab.dart', 'kReleasePageFocusJs');

function run(activeElement) {
  const body = {blurred: false, blur() { this.blurred = true; }};
  const document = {body, activeElement: activeElement === 'body' ? body : activeElement};
  vm.runInContext(RELEASE, vm.createContext({document}));
  return body;
}

test('a focused text field lets go', () => {
  const field = {blurred: false, blur() { this.blurred = true; }};
  run(field);
  assert.equal(field.blurred, true);
});

test('a page with nothing focused is left alone', () => {
  const body = run('body');
  assert.equal(body.blurred, false);
});

test('a page with no active element does not throw', () => {
  assert.doesNotThrow(() => run(null));
});
