import { PublishCommand, SNSClient } from '@aws-sdk/client-sns';

const sns = new SNSClient({});

export const handler = async ({ token, count, reason }) => {
  const link = `${process.env.APPROVAL_URL}?token=${encodeURIComponent(token)}`;
  await sns.send(new PublishCommand({
    TopicArn: process.env.TOPIC_ARN,
    Subject: 'Signoff: approval needed',
    Message: `Scale the service to ${count} tasks\nReason: ${reason}\n\nReview (expires in 15 minutes):\n${link}`,
  }));
};
