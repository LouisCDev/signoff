# Signoff

Holds an infrastructure change until a person approves it. A request starts a Step Functions execution that emails a link, waits, and applies the change only after approval.

```mermaid
flowchart LR
  R[Request Lambda] --> W[Wait for approval] -- email link --> H((Approver))
  H -- approve --> A[Scale the ECS service]
  H -- reject or 15 minutes --> X[Nothing changes]
```

Opening the link only shows a page. The decision is a POST, so mail scanners that follow links cannot approve a change.

## Deploy

```sh
node --test
terraform -chdir=terraform init && terraform -chdir=terraform apply
```

## Request a change

```sh
aws lambda invoke --function-name signoff-request --cli-binary-format raw-in-base64-out \
  --payload '{"count":3,"reason":"load test"}' out.json
```

## Cost

A waiting Step Functions Standard execution costs nothing while it waits. The demonstration service has no servers.

## Limits

Whoever holds the link can decide, so it protects against mistakes, not against someone reading the approver's mail. The approver is not identified. Use IAM Identity Center or a login in front of it where that matters.
