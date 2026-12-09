/**
 * Drift check: site/public/tv (served at plaidtv.com/tv) must be the exact output of scripts/package-samsung.sh
 * run on samsung/ (ADR 0059). A failure means one side was edited alone: run the script, never edit the copy.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const root = join(import.meta.dirname, '..', '..');
const source = join(root, 'samsung');
const copy = join(root, 'site', 'public', 'tv');

// The packaged entries come from the script itself, so the list lives in one place.
function packagedEntries(): string[] {
  const script = readFileSync(join(root, 'scripts', 'package-samsung.sh'), 'utf8');
  const match = script.match(/^FILES=\(([^)]*)\)/m);
  assert.ok(match, 'FILES=(...) not found in scripts/package-samsung.sh');
  return match[1].trim().split(/\s+/);
}

function filesUnder(dir: string, base: string): string[] {
  if (!statSync(dir).isDirectory()) return [relative(base, dir)];
  return readdirSync(dir).flatMap((name) => filesUnder(join(dir, name), base));
}

test('site/public/tv matches samsung/ file for file (run scripts/package-samsung.sh)', () => {
  const expected = packagedEntries().flatMap((entry) => filesUnder(join(source, entry), source)).sort();
  const actual = filesUnder(copy, copy).sort();
  assert.deepEqual(actual, expected, 'file lists differ');

  const drifted = expected.filter((file) => !readFileSync(join(source, file)).equals(readFileSync(join(copy, file))));
  assert.deepEqual(drifted, [], 'content differs');
});
