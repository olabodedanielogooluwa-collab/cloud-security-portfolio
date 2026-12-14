# Week 11: NAT Gateway, Routing and Cost Visibility

## Step 1: Budget Status Script (Credits Visibility)

**Problem**
- The zero-spend budget never alerted for a forgotten `t3.micro` instance that ran from August until it was found by manual inventory on Nov 27. Free-tier credits absorbed the charges, so the budget saw no spend.

**Concept**
- `IncludeCredit=True` nets credits against usage, so the budget watches net spend and stays near zero while credits last.
- `IncludeCredit=False` watches gross spend, meaning what would be owed without credits.
- An alert is only as good as the number it watches.

**Evidence**
- `budget_status.py` (boto3, `budgets` client, read-only) listed both budgets on the same account in the same month:

```
My Zero-Spend Budget: limit 1.0 USD, actual 0.0, include_credit=True
    used: 0.00% of limit
    WARNING: credits included, real spend may be hidden
gross-spend-5: limit 5.0 USD, actual 0.01, include_credit=False
    used: 0.20% of limit
```

- The credits-included budget reports 0.0 while the gross budget reports real spend. Over the course of the session, `gross-spend-5` rose from 0.005 to 0.01 while the other stayed at 0.0.

**Decision**
- Keep `gross-spend-5` (credits excluded) as the budget that watches real spend.
- The script prints each budget's percent of limit used, flags any budget with `include_credit=True`, and alerts at a `THRESHOLD` variable (80%).

**Verification**
- Lowered `THRESHOLD` to 0.1: ALERT fired on `gross-spend-5` (0.16% used) and stayed silent on the zero-spend budget (0.00% used).
- Restored `THRESHOLD` to 80: no ALERT on either budget.
- Found and fixed one bug: the alert text was hardcoded to "80%" while the threshold was 0.1. The number now lives in one variable used by both the check and the message.

**Lesson**
- A credits-included budget reports 0% used while real spend accumulates, so it can never trigger a percentage alert. A manual inventory found the instance; this script makes that check repeatable.

**Limits**
- The script is a manual audit, not an automatic alert. Automatic notification comes from the budget's own alert settings, which this step did not trigger or test.

**Code**
- [`boto3/budget_status.py`](boto3/budget_status.py)


---


## Step 2: Project 03 Stack (Validated, Not Yet Applied)

**Problem**
- Project 03's pieces lived in separate week folders and separate lab stacks. The Week 9 VPC and the Week 10 security groups and NACLs had never been built together in one stack, and Terraform state sat on Cloud Shell's disk.

**Concept**
- Terraform builds a dependency graph: a resource that uses another's ID is built after it.
- State records what Terraform built. A remote S3 backend moves it off the disk, and the bucket must exist before `terraform init`, so it is created separately first.
- Security groups are stateful (replies to allowed requests are allowed). NACLs are stateless (each direction needs its own rule), and they apply per subnet.

**Decision**
- Start the stack from the Week 9 core VPC code, remove the test security group and test instances, and rename resources from `week9-` to `project03-`.
- S3 backend with versioning, AES256 encryption and public access blocked, created by CLI before the first `init`. Random bucket suffix, so the name carries no account ID.
- Security groups adapted from Week 10 to the stack's VPC.
- New NACLs for the public and private subnets, written for the NAT path: the public NACL also carries the private subnet's forwarded HTTP and HTTPS.
- Public subnet no longer auto-assigns public IPs. Any public IP must be requested explicitly.
- App tier outbound restricted from all traffic to TCP 443 (T2).
- Apache instance deferred. Flow Logs deferred to the apply step.

**Evidence**
- Backend protections verified:

```
"Status": "Enabled"
AES256
"BlockPublicAcls": true, "IgnorePublicAcls": true, "BlockPublicPolicy": true, "RestrictPublicBuckets": true
```

- Plan results as the stack grew: 10 to add (foundation), 17 after the security groups, 19 after the NACLs. After the app-tier egress edit the plan stayed at 19, since changing a rule's content adds no resource.

**Verification**
- `terraform init -reconfigure`, `validate` and `plan` all succeeded against the S3 backend. Nothing was applied, so nothing was created and nothing billed.
- Traced the private-subnet HTTPS path rule by rule: private egress 443, public ingress 443, public egress 443, public ingress and egress on 1024-65535, and private ingress 1024-65535 from the public subnet.

**Lesson**
- A passing plan proves syntax and references, not traffic. Whether the NACL rules let packets through is decided at apply, and one missing rule breaks one direction of the NAT path.
- NACL rules written inline do not count as resources in the plan, but Terraform treats the inline list as the NACL's full rule set, so a rule added in the console is removed on the next apply.

**Limits**
- Not applied: the traffic flows are traced from the rules, not tested.
- Web tier outbound is still allow-all.
- The public NACL allows inbound 1024-65535 from anywhere; the security groups do the fine-grained filtering.
- No state locking: Terraform 1.9.8 has no built-in S3 locking and no lock table was added, which is acceptable for one person.
- The SSH rule in the plan uses a documentation placeholder IP. A real address is supplied at apply time.

**Code**
- [`project-03/terraform/`](../project-03/terraform/)

---

## Step 3: VPC Flow Logs (Validated, Not Yet Applied)

**Problem**
- The NAT-deleted and route black-hole drills need evidence of where traffic stops. Without logging, a dropped packet leaves no trace (T4, detection and visibility gaps).

**Concept**
- A flow log records connection metadata per network interface: IPs, ports, protocol, bytes and ACCEPT or REJECT. It never records packet contents, and records arrive minutes late.
- It records the final decision, not which layer made it. A NACL or security group block shows as REJECT.
- A packet dropped by the route table is not logged as REJECT. The signature is outbound ACCEPT with no reply flow.

**Decision**
- VPC-level flow log with `traffic_type = "ALL"`, sent to S3.
- Private bucket: public access blocked, random name suffix, `force_destroy` so a lab destroy can remove it.
- 60-second aggregation interval, so drill evidence appears quickly.

**Evidence**
- `terraform validate` passed and the plan grew from 19 to 22 resources: the bucket, its public access block and the flow log.
- Predicted for the NAT-deleted drill: the private instance's outbound HTTPS shows ACCEPT with the reply flow missing.

**Verification**
- Validate and plan only. Nothing was applied, so nothing was created or billed.

**Lesson**
- What you log decides what you can prove later. With `"REJECT"` only, the black-hole drill would show nothing at all, which looks like no traffic instead of traffic that vanished.

**Limits**
- Not applied: the log format and delivery are untested until the apply session.
- Delivery relies on AWS attaching the bucket permission when the flow log is created.
- Logs show the decision, not the layer, so the layer has to be reasoned out.
- Traffic to the VPC DNS resolver and instance metadata is not recorded.

**Code**
- [`project-03/terraform/flow_logs.tf`](../project-03/terraform/flow_logs.tf)
