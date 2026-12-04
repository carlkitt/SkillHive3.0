import express, { type Express } from 'express';
import type { Deps } from '../../deps.js';
import { verifyPaymongoSignature } from './paymongo.js';
import { handlePaymongoEvent, paymongoEventSchema, topupReferenceSchema } from './topups.service.js';

/**
 * The two payment URLs outside /api/v1, on the public listener only. Register them before the
 * JSON body parser: the webhook signature is checked against the exact bytes PayMongo sent.
 */
export function registerPaymentPages(app: Express, deps: Deps): void {
  app.post('/webhooks/paymongo', express.raw({ type: () => true, limit: '256kb' }), async (req, res) => {
    const secret = deps.config.paymongo.webhookSecret;
    const client = deps.paymongo;
    if (!secret || !client) {
      res.status(503).json({ error: { code: 'webhooks_unavailable', message: 'PayMongo is not set up on this server.' } });
      return;
    }

    const raw = Buffer.isBuffer(req.body) ? req.body : Buffer.alloc(0);
    if (!verifyPaymongoSignature(req.get('paymongo-signature'), raw, secret, client.livemode)) {
      deps.logger.warn({ ip: req.ip }, 'PayMongo webhook refused: bad signature');
      res.status(401).json({ error: { code: 'invalid_signature', message: 'The signature does not match.' } });
      return;
    }

    let parsed;
    try {
      parsed = paymongoEventSchema.safeParse(JSON.parse(raw.toString('utf8')));
    } catch {
      parsed = null;
    }
    if (!parsed?.success) {
      res.status(400).json({ error: { code: 'invalid_event', message: 'Not a PayMongo event we understand.' } });
      return;
    }
    const event = parsed.data;
    const { type, livemode } = event.data.attributes;
    if (livemode !== client.livemode) {
      // A test event at a live server (or the other way round) never moves Honey.
      deps.logger.warn({ eventId: event.data.id, type, livemode }, 'PayMongo webhook for the other mode; ignored');
      res.json({ received: true, outcome: 'ignored' });
      return;
    }

    const outcome = await handlePaymongoEvent(deps, event);
    deps.logger.info({ eventId: event.data.id, type, outcome }, 'PayMongo webhook');
    res.json({ received: true, outcome });
  });

  // Where GCash sends the student after paying: a short page that hands back to the app.
  app.get('/pay/return', (req, res) => {
    const ref = topupReferenceSchema.safeParse(req.query['ref']);
    const appLink = ref.success ? `skillhive://wallet?topup=${ref.data}` : 'skillhive://wallet';
    res.set('Cache-Control', 'no-store').type('html').send(returnPage(appLink, ref.success ? ref.data : null));
  });
}

function returnPage(appLink: string, reference: string | null): string {
  // appLink and reference only ever hold [A-Za-z0-9:/?=-] (checked above), so they are safe in HTML.
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="1;url=${appLink}">
<title>Back to SkillHive</title>
<style>
  body { font-family: system-ui, sans-serif; background: #FFF8EC; color: #2B1D0E; display: grid; place-items: center; min-height: 100vh; margin: 0; }
  main { max-width: 26rem; padding: 2rem; text-align: center; }
  a { display: inline-block; margin-top: 1rem; padding: .75rem 1.5rem; border-radius: 999px; background: #F7A21B; color: #2B1D0E; font-weight: 600; text-decoration: none; }
  small { display: block; margin-top: 1.5rem; color: #7A6650; }
</style>
</head>
<body>
<main>
  <h1>Payment sent</h1>
  <p>Go back to SkillHive to see your Honey. It appears as soon as GCash confirms the payment.</p>
  <a href="${appLink}">Open SkillHive</a>
  ${reference ? `<small>Top-up ${reference}</small>` : ''}
  <small>On a computer, you can close this tab.</small>
</main>
</body>
</html>`;
}
