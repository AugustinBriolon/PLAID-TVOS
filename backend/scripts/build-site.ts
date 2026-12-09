/**
 * Writes the static pages of plaidtv.com into `site/public/` (ADR 0087). Run after editing
 * `src/pages/site-pages.ts` or `src/pages/site-layout.ts`, then commit the output:
 *   cd backend && node scripts/build-site.ts
 * `test/site.test.ts` fails while the files on disk differ from what this writes.
 */

import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { siteFiles } from '../src/pages/site-pages.ts';

const publicDir = join(dirname(fileURLToPath(import.meta.url)), '../../site/public');
for (const [path, content] of siteFiles()) {
  const target = join(publicDir, path);
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, content);
  console.log(`wrote site/public/${path}`);
}
