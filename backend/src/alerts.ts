/**
 * Sale alerts to the owner's chat (ALERT_WEBHOOK_URL). A Telegram bot gets a short receipt in HTML; any other
 * webhook (Discord, Slack) gets the same lines as plain text. Never carries an e-mail address.
 */
import type { Env } from './shared.ts';

const ALERT_TIMEOUT_MS = 3000;

const OFFERS: Record<string, { name: string; period: string }> = {
  'plaid.pro.monthly': { name: 'Pro mensuel', period: ' / mois' },
  'plaid.pro.yearly': { name: 'Pro annuel', period: ' / an' },
  'plaid.ultra.monthly': { name: 'Ultra mensuel', period: ' / mois' },
  'plaid.ultra.yearly': { name: 'Ultra annuel', period: ' / an' },
  'plaid.ultra.lifetime': { name: 'Ultra à vie', period: '' },
};

/** Public prices: the App Store tiers and the web portal's (`pages/web-portal.ts`) differ slightly. */
const PRICES: Record<string, Record<string, string>> = {
  apple: { 'plaid.pro.monthly': '3,99 €', 'plaid.pro.yearly': '29,99 €', 'plaid.ultra.monthly': '7,99 €', 'plaid.ultra.yearly': '59,99 €', 'plaid.ultra.lifetime': '149,99 €' },
  stripe: { 'plaid.pro.monthly': '3,99 €', 'plaid.pro.yearly': '30 €', 'plaid.ultra.monthly': '7,99 €', 'plaid.ultra.yearly': '60 €', 'plaid.ultra.lifetime': '149,99 €' },
};

const CHANNELS: Record<string, string> = { apple: 'App Store', stripe: 'Web · Stripe' };

export interface Sale {
  productId: string;
  source: string;
  /** Apple `Production` / `Sandbox`, Stripe `live` / `test`. */
  environment?: string;
  accountId: string;
  atMs?: number;
  /** A message sent from the admin to check the format. */
  sample?: boolean;
  /** Starts with the launch offer's free week: nothing is charged yet. */
  trial?: boolean;
}

/** TestFlight, Xcode and Stripe test purchases: nothing is charged. */
export function isTest(environment?: string): boolean {
  return environment === 'Sandbox' || environment === 'Xcode' || environment === 'test';
}

/** The receipt's lines, label then value, shared by both formats. */
export function saleLines(sale: Sale): { title: string; rows: [string, string][] } {
  const offer = OFFERS[sale.productId];
  const price = PRICES[sale.source]?.[sale.productId];
  const test = isTest(sale.environment);
  const title = sale.sample ? '🧾 Plaid · Exemple de vente' : test ? '🧪 Plaid · Vente de test'
    : sale.trial ? '🎁 Plaid · Essai gratuit' : '🧾 Plaid · Nouvelle vente';
  const rows: [string, string][] = [
    ['Offre', offer?.name ?? sale.productId],
    ['Prix', price ? (sale.trial ? '7 jours gratuits, puis ' : '') + price + (offer?.period ?? '') : '—'],
    ['Canal', CHANNELS[sale.source] ?? sale.source],
    ['Mode', sale.sample ? 'Exemple, rien n’est vendu' : test ? 'Test, aucun encaissement' : sale.environment ? 'Réel' : '—'],
    ['Compte', sale.accountId.slice(0, 8)],
    ['Date', new Date(sale.atMs ?? Date.now()).toLocaleString('fr-FR', { timeZone: 'Europe/Paris', dateStyle: 'short', timeStyle: 'short' })],
  ];
  return { title, rows };
}

function escapeHTML(text: string): string {
  return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

export function saleMessage(sale: Sale): { html: string; plain: string } {
  const { title, rows } = saleLines(sale);
  const width = Math.max(...rows.map(([label]) => label.length)) + 3;
  const table = rows.map(([label, value]) => label.padEnd(width) + value).join('\n');
  return {
    html: `<b>${escapeHTML(title)}</b>\n<pre>${escapeHTML(table)}</pre>`,
    plain: `${title}\n${table}`,
  };
}

/** Sends one message. Never throws: a chat service that is down must not undo a purchase. Returns whether it went. */
export async function alertOwner(env: Env, message: { html: string; plain: string }): Promise<boolean> {
  if (!env.ALERT_WEBHOOK_URL) return false;
  const telegram = new URL(env.ALERT_WEBHOOK_URL).hostname === 'api.telegram.org';
  // Telegram renders the HTML receipt; Slack reads `text` and Discord `content` as plain text.
  const body = telegram
    ? { text: message.html, parse_mode: 'HTML', disable_web_page_preview: true }
    : { text: message.plain, content: message.plain };
  try {
    const answer = await fetch(env.ALERT_WEBHOOK_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(ALERT_TIMEOUT_MS),
    });
    if (!answer.ok) throw new Error(`status ${answer.status}`);
    return true;
  } catch (error) {
    console.error(JSON.stringify({ alert: 'failed', error: String(error) }));
    return false;
  }
}
