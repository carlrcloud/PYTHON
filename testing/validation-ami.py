import boto3
import json
import os
import re
import uuid

sns = boto3.client("sns")
ssm = boto3.client("ssm")

IMAGEBUILDER_TOPIC = os.environ["IMAGEBUILDER_TOPIC_ARN"]
VALIDATION_TOPIC = os.environ["VALIDATION_TOPIC_ARN"]
FAILURE_TOPIC = os.environ["FAILURE_TOPIC_ARN"]
AUTOMATION_DOCUMENT = os.environ["AUTOMATION_DOCUMENT"]


def lambda_handler(event, context):

    for record in event["Records"]:

        topic_arn = record["Sns"]["TopicArn"]
        message = record["Sns"]["Message"]

        print(f"Received notification from: {topic_arn}")

        if topic_arn == IMAGEBUILDER_TOPIC:

            process_imagebuilder(json.loads(message))

        elif topic_arn == VALIDATION_TOPIC:

            process_validation(message)

        else:

            print(f"Unknown SNS topic: {topic_arn}")


# Process Image Builder notifications
def process_imagebuilder(message):

    status = message.get("state", {}).get("status")

    print(f"Image Builder status: {status}")

    if status == "AVAILABLE":

        print("AMI available. No action required.")

    elif status == "FAILED":

        send_notification(
            "Image Builder Pipeline Failed",
            json.dumps(message, indent=2)
        )


# Process validation script notifications
def process_validation(message):

    ami_id = None
    ami_name = None
    passed = 0
    failed = 0
    invalid = 0

    for line in message.splitlines():

        line = line.strip()

        if not line:
            continue

        if line.startswith("AMI ID:"):

            ami_id = line.split(":", 1)[1].strip()

        elif line.startswith("AMI Name:"):

            ami_name = line.split(":", 1)[1].strip()

        elif re.match(r"\[\s*PASS\s*\]", line):

            passed += 1

        elif re.match(r"\[\s*FAIL\s*\]", line):

            failed += 1

        else:

            invalid += 1

    print(f"AMI ID: {ami_id}")
    print(f"AMI Name: {ami_name}")
    print(f"Total checks: {passed + failed}")
    print(f"Passed checks: {passed}")
    print(f"Failed checks: {failed}")
    print(f"Invalid lines: {invalid}")

    if failed or invalid or not passed or not ami_id or not ami_name:

        print("AMI validation failed.")

        send_notification(
            "ACTION REQUIRED - AMI Validation Failed",
            f"Engineering team review required.\n\n"
            f"Passed checks: {passed}\n"
            f"Failed checks: {failed}\n"
            f"Invalid lines: {invalid}\n\n"
            f"{message}"
        )

    else:

        print("All validation checks passed.")

        trigger_automation(ami_id, ami_name, message)


# Trigger SSM manual approval
def trigger_automation(ami_id, ami_name, report):

    print(f"Starting SSM Automation for {ami_id}")

    token = str(uuid.uuid5(uuid.NAMESPACE_URL, ami_id))

    response = ssm.start_automation_execution(
        DocumentName=AUTOMATION_DOCUMENT,
        ClientToken=token,
        Parameters={
            "AmiId": [ami_id],
            "AmiName": [ami_name],
            "ValidationReport": [report]
        }
    )

    print(
        "SSM Automation started:",
        response["AutomationExecutionId"]
    )


# Send notification to engineering team
def send_notification(subject, message):

    response = sns.publish(
        TopicArn=FAILURE_TOPIC,
        Subject=subject,
        Message=message
    )

    print(
        "Engineering team notified:",
        response["MessageId"]
    )
