import { SendTaskFailureCommand, SendTaskSuccessCommand, SFNClient } from '@aws-sdk/client-sfn';
import { escape, page, readDecision } from './approval.mjs';

const sfn = new SFNClient({});

export const handler = async (event) => {
  if (event.requestContext?.http?.method !== 'POST') {
    const token = event.queryStringParameters?.token ?? '';
    return page('Approve this change?', `<form method="post"><input type="hidden" name="token" value="${escape(token)}"><button name="decision" value="approve">Approve</button> <button name="decision" value="reject">Reject</button></form>`);
  }
  const choice = readDecision(event);
  if (!choice) return { statusCode: 400, body: 'Bad request' };
  try {
    await sfn.send(choice.decision === 'approve'
      ? new SendTaskSuccessCommand({ taskToken: choice.token, output: JSON.stringify({ approved: true }) })
      : new SendTaskFailureCommand({ taskToken: choice.token, error: 'Rejected', cause: 'Rejected by approver' }));
  } catch {
    return page('Link expired', '<p>This request was already decided or has timed out.</p>');
  }
  return page(choice.decision === 'approve' ? 'Approved' : 'Rejected', '<p>You can close this page.</p>');
};
