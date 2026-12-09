import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { SITE_PAGES, siteFiles } from '../src/pages/site-pages.ts';
import { landingPage } from '../src/pages/landing.ts';

const publicDir = join(dirname(fileURLToPath(import.meta.url)), '../../site/public');

/**
 * Words the public site never carries (docs/seo-geo-brief-2026-12-09.md R1–R3): competitor names, piracy wording.
 * Former names follow scripts/check-user-facing-terms.sh (ADR 0026, 0029). "add-on" is allowed once, in the
 * definition on /extensions/ (ADR 0087).
 */
const DENIED = /stremio|kodi|vortx|\bloge\b|enloge|cinemeta|torrentio|\btorrent|debrid|p2p\b|films? gratuits?|streaming gratuit|sans abonnement|\biptv\b/i;

test('the static site files on disk match site-pages.ts (run: node scripts/build-site.ts)', () => {
  for (const [path, content] of siteFiles()) {
    assert.equal(readFileSync(join(publicDir, path), 'utf8'), content, `site/public/${path} is stale`);
  }
});

test('public pages carry no competitor name or piracy wording', () => {
  for (const [path, content] of [...siteFiles(), ['index (landing)', landingPage] as [string, string]]) {
    assert.doesNotMatch(content, DENIED, path);
  }
  for (const page of SITE_PAGES) {
    const html = siteFiles().get(`${page.path.slice(1)}index.html`)!;
    const addOns = html.match(/add-?ons?\b/gi) ?? [];
    assert.equal(addOns.length, page.path === '/extensions/' ? 1 : 0, `${page.path}: "add-on" only in the definition on /extensions/`);
  }
  assert.doesNotMatch(landingPage, /add-?ons?\b/i);
});

test('every static page meets the on-page rules of the brief', () => {
  for (const page of SITE_PAGES) {
    const html = siteFiles().get(`${page.path.slice(1)}index.html`)!;
    assert.ok(page.title.length <= 60 && page.title.endsWith('| Plaid TV'), `${page.path}: title "${page.title}"`);
    assert.ok(page.description.length <= 155, `${page.path}: description is ${page.description.length} characters`);
    const leadWords = page.lead.split(/\s+/).length;
    assert.ok(leadWords >= 35 && leadWords <= 65, `${page.path}: lead has ${leadWords} words`);
    assert.match(page.lead, /Plaid TV/, `${page.path}: the lead names Plaid TV`);
    assert.equal(html.match(/<h1[ >]/g)?.length, 1, `${page.path}: one h1`);
    assert.match(html, new RegExp(`<link rel="canonical" href="https://plaidtv\\.com${page.path}">`));
    assert.match(html, new RegExp(`<time datetime="${page.updated}">`), `${page.path}: shows its date`);
    assert.match(html, /Sans lien avec Plaid Inc\./);
    assert.doesNotMatch(html, /noindex/);
    const jsonLd = JSON.parse(html.match(/<script type="application\/ld\+json">(.*?)<\/script>/s)![1]);
    const types = jsonLd['@graph'].map((node: { '@type': string }) => node['@type']);
    assert.ok(types.includes('Organization') && types.includes('BreadcrumbList'), `${page.path}: ${types}`);
    assert.equal(types.includes('FAQPage'), Boolean(page.faq));
    for (const href of html.matchAll(/href="(\/[^"#]*)"/g)) {
      const target = href[1];
      const known = target === '/' || ['/support/', '/privacy/'].includes(target) || target.startsWith('/img/') ||
        SITE_PAGES.some((p) => p.path === target);
      assert.ok(known, `${page.path}: link to unknown page ${target}`);
    }
  }
});

test('extension pages say Plaid TV hosts no video', () => {
  for (const page of SITE_PAGES.filter((p) => p.path.startsWith('/extensions/'))) {
    assert.match(page.body, /n’héberge ni ne fournit aucun contenu vidéo/, page.path);
  }
});

test('the Worker never answers the static pages; the sitemap lists them all', () => {
  const routes = JSON.parse(siteFiles().get('_routes.json')!);
  const sitemap = siteFiles().get('sitemap.xml')!;
  for (const page of SITE_PAGES) {
    const root = `/${page.path.split('/')[1]}`;
    assert.ok(routes.exclude.includes(root) && routes.exclude.includes(`${root}/*`), page.path);
    assert.match(sitemap, new RegExp(`<loc>https://plaidtv\\.com${page.path}</loc><lastmod>${page.updated}</lastmod>`));
  }
  assert.ok(routes.exclude.length <= 100, 'Pages accepts at most 100 rules');
  for (const kept of ['/tv', '/tv/*', '/titan', '/titan/*', '/img/*']) assert.ok(routes.exclude.includes(kept), kept);
  assert.ok(!routes.exclude.some((rule: string) => rule.startsWith('/api') || rule.startsWith('/demo')), 'the API stays on the Worker');
});
