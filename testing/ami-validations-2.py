def lambda_handler(event, context):

    for record in event["Records"]:

        sns_record = record["Sns"]

        message = sns_record["Message"]

        attributes = sns_record.get("MessageAttributes", {})

        source = attributes.get("Source", {}).get("Value")

        if source == "AMI_VALIDATION":

            print("Received AMI validation report")

            process_validation(message)

        else:

            print("Received Image Builder notification")

            process_imagebuilder(json.loads(message))

###################
aws sns publish \
    --topic-arn "$IMAGEBUILDER_TOPIC_ARN" \
    --subject "AMI Validation Report" \
    --message "file://$LOG_FILE" \
    --message-attributes '{
        "Source": {
            "DataType": "String",
            "StringValue": "AMI_VALIDATION"
        }
    }'
