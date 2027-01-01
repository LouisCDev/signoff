import { SFNClient, StartExecutionCommand } from '@aws-sdk/client-sfn';
import { parseRequest } from './approval.mjs';

const sfn = new SFNClient({});

// Invoked with IAM credentials only; it validates before anything is started
export const handler = async (event) => {
  const request = parseRequest(event);
  const { executionArn } = await sfn.send(new StartExecutionCommand({ stateMachineArn: process.env.STATE_MACHINE_ARN, input: JSON.stringify(request) }));
  return { executionArn };
};
