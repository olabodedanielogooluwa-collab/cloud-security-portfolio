# Project 03: Secure VPC + Threat Model

A two-subnet AWS network built in Terraform, with layered controls, logging, and a written threat model. Built and tested across Weeks 9 to 11 of a self-directed cloud security program.

## Architecture

![Project 03 Secure VPC Architecture](project03-v2.drawio.png)

**Diagram conventions:**
- Solid: deployed and verified.
- Dashed: configured but not exercised.
- Grey dotted: not deployed.

**Files:**
- [Editable architecture diagram](project03-v2.drawio)
- [Earlier architecture diagram (Week 9)](../week-9/project03-v1.png)

## What it is
- VPC `10.0.0.0/16` with a public and a private subnet, Internet Gateway, NAT Gateway and separate route tables.
- Security groups (web and app tiers) and a NACL on each subnet. The app tier can send HTTPS only.
- VPC Flow Logs to a private S3 bucket.
- Remote Terraform state in an encrypted, versioned S3 bucket.
- A private tester instance (no public IP, no key pair, IMDSv2 required) that makes an HTTPS request every 30 seconds, to generate traffic.

## Verified by apply (Week 11)
- Private instance reaches the internet through the NAT.
- One design fault found and fixed: the private NACL dropped NAT replies.
- NAT Gateway deleted and restored through Terraform, with the outage measured from flow logs.
- Full destroy, then checked from AWS directly.
- Six deliberate faults and one design fault, each diagnosed and repaired: a deleted NAT, a wrong default route, a missing NACL rule, a removed route table association, a removed route and a stopped server.

## Where the evidence is
| Topic | Where |
|---|---|
| Threat model | [threat-model.md](threat-model.md) |
| VPC build and first drills | [week-9](../week-9/README.md) |
| Security groups, NACLs, audit scripts | [week-10](../week-10/README.md) |
| Apply session, NACL fault, NAT incident | [week-11](../week-11/README.md) |
| Terraform code | [terraform/](terraform/) |
| Path check script | [tools/diagnose.sh](tools/diagnose.sh) |

## Reproduce it
1. Create a private state bucket (versioning, AES256, public access blocked) with the AWS CLI:
   ```
   aws s3api create-bucket --bucket <bucket-name> --region us-east-1
   aws s3api put-bucket-versioning --bucket <bucket-name> --versioning-configuration Status=Enabled
   aws s3api put-bucket-encryption --bucket <bucket-name> --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
   aws s3api put-public-access-block --bucket <bucket-name> --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
   ```
2. Put the name in `terraform/backend.tf`, then run `terraform init`, `terraform plan -var "my_ip=<your IP>"` and `terraform apply`.
3. Destroy when finished. The NAT Gateway bills every hour it exists.

## Known limits
- Web tier outbound traffic is still allow-all, and the web tier's inbound rules have not been exercised.
- No Apache or web instance yet.
- No state locking (Terraform 1.9.8 has no built-in S3 locking, and no lock table was added).
- Restarting a stopped instance, instead of replacing it, was not tested.
