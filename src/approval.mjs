// Validation and the approval page. A link only shows the page; the decision is a POST,
// so mail scanners that follow links cannot approve anything.
export const MAX_COUNT = 5;

export function parseRequest({ count, reason } = {}) {
  if (!Number.isInteger(count) || count < 0 || count > MAX_COUNT) throw new Error(`count must be 0 to ${MAX_COUNT}`);
  const text = String(reason ?? '').trim();
  if (!text || text.length > 200) throw new Error('reason is required, 200 characters at most');
  return { count, reason: text };
}

export const escape = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

export function page(title, body) {
  return {
    statusCode: 200,
    headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'referrer-policy': 'no-referrer' },
    body: `<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><title>${escape(title)}</title><body style="font:16px/1.6 system-ui;max-width:32rem;margin:3rem auto;padding:0 1rem"><h1>${escape(title)}</h1>${body}`,
  };
}

export function readDecision(event) {
  const raw = event.isBase64Encoded ? Buffer.from(event.body ?? '', 'base64').toString() : event.body ?? '';
  const form = new URLSearchParams(raw);
  const decision = form.get('decision');
  const token = form.get('token');
  return token && (decision === 'approve' || decision === 'reject') ? { decision, token } : null;
}
