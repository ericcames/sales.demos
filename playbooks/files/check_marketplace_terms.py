#!/usr/bin/env python3
"""Has this AWS account accepted the terms of a paid Marketplace image?

Usage: check_marketplace_terms.py REGION IMAGE_NAME_PATTERN
Keys come from AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY.

Exit 0: accepted. 3: not accepted, and the link to accept is printed.
1: could not tell. Changes nothing.

Without this, Terraform builds the network and the web servers first and only
then fails with OptInRequired.
"""
import os
import re
import sys

import boto3

# aws_terraform_init.yml blanks AWS_PROFILE to shut out ~/.aws. Terraform reads
# blank as unset; boto3 looks for a profile named "".
for name in ("AWS_PROFILE", "AWS_SESSION_TOKEN"):
    if not os.environ.get(name):
        os.environ.pop(name, None)

region, pattern = sys.argv[1:3]
images = boto3.client("ec2", region_name=region).describe_images(
    Owners=["aws-marketplace"], Filters=[{"Name": "name", "Values": [pattern]}]
)["Images"]
if not images:
    sys.exit(f"No Marketplace image in {region} matches '{pattern}'.")
image = max(images, key=lambda i: i["CreationDate"])  # the one Terraform picks

# A Marketplace image name ends in the ID of the product it belongs to.
found = re.search(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", image["Name"])
if not found:
    sys.exit(f"No product ID in the image name '{image['Name']}'.")

# The agreement API exists only in us-east-1, whatever region the image is in.
client = boto3.client("marketplace-agreement", region_name="us-east-1")
query = {
    "catalog": "AWSMarketplace",
    "filters": [
        {"name": "PartyType", "values": ["Acceptor"]},
        {"name": "AgreementType", "values": ["PurchaseAgreement"]},
        {"name": "Status", "values": ["ACTIVE"]},
    ],
}
while True:
    page = client.search_agreements(**query)
    for agreement in page.get("agreementViewSummaries", []):
        for resource in agreement.get("proposalSummary", {}).get("resources", []):
            if resource.get("id") == found.group(0):
                print(f"Accepted: {image['Name']}")
                sys.exit(0)
    if not page.get("nextToken"):
        break
    query["nextToken"] = page["nextToken"]

code = image.get("ProductCodes", [{}])[0].get("ProductCodeId", "")
print(f"NOT accepted: {image['Name']}")
print(f"Accept the terms: https://aws.amazon.com/marketplace/pp?sku={code}")
sys.exit(3)
