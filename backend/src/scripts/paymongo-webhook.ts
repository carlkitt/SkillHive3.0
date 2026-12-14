/**
 * Registers SkillHive's webhook with PayMongo, or lists the ones already registered.
 *
 *   npm run paymongo:webhook -- list
 *   npm run paymongo:webhook -- create https://<server>.<tailnet>.ts.net/webhooks/paymongo
 *
 * If the Funnel serves the API under a path, include it: https://<server>.<tailnet>.ts.net/skill/webhooks/paymongo
 *
 * Uses PAYMONGO_SECRET_KEY from .env (test or live, whichever it is). `create` prints the webhook's
 * secret once: put it in .env as PAYMONGO_WEBHOOK_SECRET and restart the API.
 */
import { existsSync } from 'node:fs';

const EVENTS = ['payment.paid', 'payment.failed'];

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');
  const key = process.env['PAYMONGO_SECRET_KEY'];
  if (!key) throw new Error('Set PAYMONGO_SECRET_KEY in .env first.');
  const [command, url] = process.argv.slice(2);
  const headers = {
    Authorization: `Basic ${Buffer.from(`${key}:`).toString('base64')}`,
    Accept: 'application/json',
    'Content-Type': 'application/json',
  };
  const mode = key.startsWith('sk_live_') ? 'LIVE' : 'test';

  if (command === 'list') {
    const res = await fetch('https://api.paymongo.com/v1/webhooks', { headers });
    const body = (await res.json()) as { data?: { id: string; attributes: { url: string; status: string; events: string[] } }[] };
    if (!res.ok) throw new Error(`PayMongo answered ${res.status}: ${JSON.stringify(body)}`);
    console.log(`Webhooks (${mode} mode):`);
    for (const hook of body.data ?? []) {
      console.log(`- ${hook.id}  ${hook.attributes.status}  ${hook.attributes.url}  [${hook.attributes.events.join(', ')}]`);
    }
    return;
  }

  if (command === 'create' && url) {
    if (!/^https:\/\/[^/\s]+(\/[^/\s]+)*\/webhooks\/paymongo$/.test(url)) {
      throw new Error('Give the full HTTPS URL ending in /webhooks/paymongo (your Tailscale Funnel address, with its path if it has one).');
    }
    const res = await fetch('https://api.paymongo.com/v1/webhooks', {
      method: 'POST',
      headers,
      body: JSON.stringify({ data: { attributes: { url, events: EVENTS } } }),
    });
    const body = (await res.json()) as { data?: { id: string; attributes: { secret_key: string } } };
    if (!res.ok || !body.data) throw new Error(`PayMongo answered ${res.status}: ${JSON.stringify(body)}`);
    console.log(`Created webhook ${body.data.id} (${mode} mode) for ${url}`);
    console.log('Add this line to .env, then restart the API:');
    console.log(`PAYMONGO_WEBHOOK_SECRET=${body.data.attributes.secret_key}`);
    return;
  }

  console.log('Usage: npm run paymongo:webhook -- list | create <https://…/webhooks/paymongo>');
  process.exitCode = 1;
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
