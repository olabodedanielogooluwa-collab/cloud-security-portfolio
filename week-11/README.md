# Week 11: NAT Gateway, Routing and Cost Visibility

> Update: Steps 2 and 3 were applied in Step 4. Corrections from that apply are noted below and in Step 4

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


## Step 2: Project 03 Stack (Validated, Then Applied in Step 4)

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
- `terraform init -reconfigure`, `validate` and `plan` all succeeded against the S3 backend. The stack was applied later, in Step 4.
- Traced the private-subnet HTTPS path rule by rule. The trace was wrong: it missed that NAT replies keep the remote server's address as their source, so the private NACL dropped them. Found and fixed at apply (see Step 4).

**Lesson**
- A passing plan proves syntax and references, not traffic. Whether the NACL rules let packets through is decided at apply, and one missing rule breaks one direction of the NAT path.
- NACL rules written inline do not count as resources in the plan, but Terraform treats the inline list as the NACL's full rule set, so a rule added in the console is removed on the next apply.

**Limits**
- The traffic flows were traced from the rules and not tested until Step 4, where one trace turned out to be wrong.
- Web tier outbound is still allow-all.
- The public NACL allows inbound 1024-65535 from anywhere; the security groups do the fine-grained filtering.
- No state locking: Terraform 1.9.8 has no built-in S3 locking and no lock table was added, which is acceptable for one person.
- The SSH rule uses a documentation placeholder IP (203.0.113.10), unreachable from the internet. No web-tier instance used it in Step 4.

**Code**
- [`project-03/terraform/`](../project-03/terraform/)

---

## Step 3: VPC Flow Logs (Validated, Then Applied in Step 4)

**Problem**
- The NAT-deleted and route black-hole drills need evidence of where traffic stops. Without logging, a dropped packet leaves no trace (T4, detection and visibility gaps).

**Concept**
- A flow log records connection metadata per network interface: IPs, ports, protocol, bytes and ACCEPT or REJECT. It never records packet contents, and records arrive minutes late.
- It records the final decision, not which layer made it. A NACL or security group block shows as REJECT.
- A packet dropped by the route table is not logged as REJECT. In the Week 11 NAT-deleted incident it left no records at all (see Step 4).

**Decision**
- VPC-level flow log with `traffic_type = "ALL"`, sent to S3.
- Private bucket: public access blocked, random name suffix, `force_destroy` so a lab destroy can remove it.
- 60-second aggregation interval, so drill evidence appears quickly.

**Evidence**
- `terraform validate` passed and the plan grew from 19 to 22 resources: the bucket, its public access block and the flow log.
- Predicted outbound ACCEPT with the reply missing for the NAT-deleted drill. The real result was no records at all (see Step 4).

**Verification**
- Validate and plan passed (19 to 22 resources). Applied in Step 4: logs reached S3 about every 5 minutes.

**Lesson**
- What you log decides what you can prove later, and logs have blind spots. A route black-hole left no flow records even with traffic_type = "ALL", so it has to be caught by other signals (route state, timeouts, a drop in log volume).

**Limits**
- Delivery and format were confirmed at apply. The logs have blind spots: a route black-hole left no records (see Step 4).
- AWS attached the bucket's delivery permission itself when the flow log was created.
- Logs show the decision, not the layer, so the layer has to be reasoned out.
- Traffic to the VPC DNS resolver and instance metadata is not recorded.

**Code**
- [`project-03/terraform/flow_logs.tf`](../project-03/terraform/flow_logs.tf)

---

## Step 4: Apply Session A (Incident 1 and a Design Fault)

**Problem**
- First apply of the Project 03 stack. A tester instance in the private subnet made an HTTPS request every 35 seconds, but every request failed.

**Evidence**
- Console log: `https=fail` every 35 seconds. That is a 30-second sleep plus a 5-second timeout, so connections were hanging and not failing instantly.
- Flow log: every inbound record from a public address (source port 443) to the instance was REJECT.

**Root cause (design fault)**
- The private NACL allowed ports 1024-65535 inbound only from the public subnet's range. A NAT keeps the remote server's address as the source of replies, so the stateless NACL dropped every reply. My earlier rule-by-rule trace of this path was wrong.

**Fix**
- Private NACL ingress source changed to `0.0.0.0/0` for ports 1024-65535. `plan` showed 0 to add, 1 to change. After the apply, `https=ok` within about a minute and the next flow log had no REJECT lines. The security groups still restrict who can start connections.

**Incident 1: NAT Gateway deleted**
- Deleted the NAT by hand at 22:46:53 UTC. The private route stayed in place but changed state to `blackhole`. Console: `https=fail` every 35 seconds.
- Plan afterwards: 1 to add, 1 to change. Terraform reported the NAT as changed outside of Terraform, which is drift detection.
- Restored with `terraform apply` at about 23:08:47, a 22-minute outage. The NAT got a new ID and kept the same Elastic IP.

**Flow log findings**
- Records for the instance per 5 minutes: about 390 during the NACL fault, 20 to 55 after the fix, none from 22:50 to 23:05, then recovery.
- During the outage the instance's interface logged `NODATA` for 22 aggregation intervals and `OK` for 2.
- A NACL block leaves REJECT records you can read and attribute. A route black-hole leaves silence. I had predicted outbound ACCEPT with no reply, and the data contradicted that.

**Destroy and verification**
- `terraform destroy` removed all 23 resources. Checked from AWS directly: no NAT Gateway, no Elastic IP, no running instance, and only the state bucket remained.
- Cost: `gross-spend-5` rose from 0.045 to 0.171 USD over the session (approximate, billing data lags).

**Lesson**
- A passing `plan` proved nothing about traffic. The apply found a fault in a design I had traced by hand and believed correct.
- Logs have blind spots. Detect a black-hole from route state, timeouts and a drop in log volume, not from REJECT records.

**Prevention**
- Check route tables for `blackhole` state on a schedule, and alert when flow volume for a busy interface drops to zero.
- Run `terraform plan` regularly to detect resources deleted outside Terraform.

**Limits**
- One observation of each failure. The mechanism behind the missing records is not verified.
- Web tier outbound is still allow-all.
- Not yet done: incident 2 (route removed), incident 3 (server down with no SSH) and the three blind route drills.

**Code**
- [`project-03/terraform/`](../project-03/terraform/)

---

## Step 5: Route, Rule and Server Drills (Apply Sessions B and C)

Three faults applied from encoded commands, then one removed route and one stopped server diagnosed with a read-only script and the AWS CLI. In every network fault the private instance showed `https=fail` every 35 seconds. Times are UTC.

**Drill A: private default route sent to the Internet Gateway**
- **Cause:** the instance has no public IPv4 address, so an Internet Gateway route gives it no path out.
- **Layer:** routing.
- **Detection:** `terraform plan` showed the private route using the Internet Gateway instead of the NAT (1 to change).
- **Fix:** `terraform apply`.
- **Evidence:** failures from 23:10:51 to 23:15:31. Recovery observed, output not saved.

**Drill B: private NACL egress rule 100 deleted**
- **Cause:** NACLs are stateless and deny by default, so outbound TCP 443 was dropped although routing was correct.
- **Layer:** network ACL.
- **Detection:** `terraform plan` showed rule 100 to add. Rules 110 and 120 also appeared as replaced, because AWS reports the protocol as `6` and the code says `tcp`.
- **Fix:** `terraform apply` (1 change).
- **Evidence:** `https=fail` at 23:40:01, `https=ok` at 23:40:32.

**Drill C: public subnet route table association removed**
- **Cause:** the subnet fell back to the main route table, which has only the local route, so the NAT lost its path to the Internet Gateway.
- **Layer:** routing.
- **Detection:** `terraform plan` showed one association to add.
- **Fix:** `terraform apply` (1 add).
- **Evidence:** `https=fail` at 00:05:02, `https=ok` at 00:05:32. Repeated on a second deployment: ok from 23:49:58.

**Incident 2: private default route removed**
- **Cause:** the private route table's `0.0.0.0/0` route was deleted, leaving only the local route.
- **Layer:** routing.
- **Detection:** `diagnose.sh` flagged "no default route" at the private route table check. The security group, NACL, NAT and public route checks all passed. `terraform plan` then showed one route to add.
- **Fix:** `terraform apply` (1 change).
- **Evidence:** `https=fail` from 16:59:50 to 17:06:50, `https=ok` at 17:07:20, and a final `diagnose.sh` run with every check ok.
- **Compared with the NAT deletion in Step 4:** there the route stayed in place and showed `blackhole`. Here it was missing.

**Incident 3: tester instance stopped (server down, no SSH)**
- **Cause:** the instance was stopped through the API. It has no key pair and sits in a private subnet, so the only evidence came from AWS records.
- **Layer:** the server, not the network.
- **Detection:** `diagnose.sh` flagged "no running tester instance" at step 0 while the security group, NACL, route and NAT checks all passed. The instance state was `stopped` with the reason `User initiated (2026-12-28 10:34:10 GMT)`. CloudTrail showed `StopInstances` by `terraform-cli` at 10:34:10, the same second.
- **Fix:** I did not switch the stopped instance back on. My start command was incomplete and I did not retry it. I replaced it with `terraform apply -replace=aws_instance.tester` (1 added, 1 destroyed). Terraform listed the old instance as `stopped` and planned a destroy and recreate.
- **Result:** the replacement is a different instance with a new ID and a new private IP (10.0.2.92 became 10.0.2.181). The old instance no longer exists. The new one passed every check.
- **Evidence:** healthy before the break, with `https=ok` every 30 seconds and all checks ok (09:47 to 10:01). After the replacement, `https=ok` from 10:59:18 and a full `diagnose.sh` pass.
- **Trade-off:** replacing is not always the right choice. It destroys the old instance's disk and memory and changes its identity, which would lose data on a stateful server. Here the instance only generates test traffic, so nothing was lost, and I knew this when I chose it. For a server holding data I would start it, keep its disk, and find out why it stopped before anything else.

**Findings**
- One symptom, several layers. The symptom narrows the search but does not name the cause.
- Resource IDs change on every apply. Look up the instance by tag each session, because an old ID returns old console output.
- Checking each layer in path order isolated incident 2 in one run, before Terraform was used. For incident 3 the same run showed the network was healthy and the instance was missing, which pointed at the server.
- A stopped instance has two independent records: its state transition reason and CloudTrail. They agreed to the second.
- Replacing an instance gives a new identity. Anything that referred to the old ID or IP would need updating.
- A saved plan from before an apply cannot be reused: `terraform apply tfplan` failed with "Saved plan is stale". Make a fresh plan after any state change.

**Prevention**
- Alert on CloudTrail events `StopInstances`, `ReplaceRoute`, `DeleteRoute`, `DeleteNetworkAclEntry` and `DisassociateRouteTable`.
- Run `terraform plan -detailed-exitcode` on a schedule. Exit code 2 means the infrastructure differs from the code.
- Alert on instance state changes, so a stopped server is noticed when it happens and not when traffic stops.

**Verification**
- Each repair was confirmed by `https=ok` lines and a full `diagnose.sh` pass.
- After the incident 2 and incident 3 sessions, `terraform destroy` removed all 23 resources each time. AWS then showed no NAT Gateway and no Elastic IP, and only the state bucket remained.

**Limits**
- Drills A to C were diagnosed starting with `terraform plan`. Incidents 2 and 3 were diagnosed first with a read-only script and the AWS CLI.
- Drill A's recovery output was not saved. Incident 2's healthy output before the break was not captured.
- Starting the stopped instance, instead of replacing it, was not tried, so the behaviour after a restart was not observed. The startup script runs only on an instance's first boot, so I expect a restarted instance would not resume the HTTPS checks.
- The console output after the stop was not captured.

**Code**
- [`project-03/tools/diagnose.sh`](../project-03/tools/diagnose.sh)
