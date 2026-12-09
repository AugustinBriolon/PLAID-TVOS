/**
 * Drift check: each TV web app served from site/public must be the exact output of its package script run on its
 * source folder (ADR 0059, 0085). A failure means one side was edited alone: run the script, never edit the copy.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const root = join(import.meta.dirname, '..', '..');

const copies = [
  { source: 'samsung', copy: 'site/public/tv', script: 'scripts/package-samsung.sh' },
  { source: 'titanos', copy: 'site/public/titan', script: 'scripts/package-titanos.sh' },
];

// The packaged entries come from the script itself, so the list lives in one place.
function packagedEntries(script: string): string[] {
  const match = readFileSync(join(root, script), 'utf8').match(/^FILES=\(([^)]*)\)/m);
  assert.ok(match, `FILES=(...) not found in ${script}`);
  return match[1].trim().split(/\s+/);
}

function filesUnder(dir: string, base: string): string[] {
  if (!statSync(dir).isDirectory()) return [relative(base, dir)];
  return readdirSync(dir).flatMap((name) => filesUnder(join(dir, name), base));
}

for (const { source, copy, script } of copies) {
  test(`${copy} matches ${source}/ file for file (run ${script})`, () => {
    const sourceDir = join(root, source);
    const copyDir = join(root, copy);
    const expected = packagedEntries(script).flatMap((entry) => filesUnder(join(sourceDir, entry), sourceDir)).sort();
    const actual = filesUnder(copyDir, copyDir).sort();
    assert.deepEqual(actual, expected, 'file lists differ');

    const drifted = expected.filter((file) => !readFileSync(join(sourceDir, file)).equals(readFileSync(join(copyDir, file))));
    assert.deepEqual(drifted, [], 'content differs');
  });
}
