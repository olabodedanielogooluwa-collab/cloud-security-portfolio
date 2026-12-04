import boto3

# Alert when a budget has used this percent of its limit
THRESHOLD = 80

acct = boto3.client("sts").get_caller_identity()["Account"]
client = boto3.client("budgets", region_name="us-east-1")

pages = client.get_paginator("describe_budgets").paginate(AccountId=acct)
for page in pages:
    for b in page.get("Budgets", []):
        limit = b.get("BudgetLimit", {})
        spend = b.get("CalculatedSpend", {}).get("ActualSpend", {})
        credits = b.get("CostTypes", {}).get("IncludeCredit")
        # API returns amounts as strings
        used = float(spend.get("Amount", "0")) / float(limit.get("Amount", "1")) * 100
        print(f"{b['BudgetName']}: limit {limit.get('Amount')} {limit.get('Unit')}, "
              f"actual {spend.get('Amount')}, include_credit={credits}")
        print(f"    used: {used:.2f}% of limit")
        if used >= THRESHOLD:
            print(f"    ALERT: {THRESHOLD}% of limit used")
        # Credits net spend toward zero, hiding real usage
        if credits:
            print("    WARNING: credits included, real spend may be hidden")
