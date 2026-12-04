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
