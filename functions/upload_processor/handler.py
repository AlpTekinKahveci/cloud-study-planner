import json
import os
from urllib.parse import unquote_plus

import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
table = dynamodb.Table(os.environ["TABLE_NAME"])


def lambda_handler(event, context):
    processed = 0

    for record in event.get("Records", []):
        obj = record["s3"]["object"]
        key = unquote_plus(obj["key"])

        parts = key.split("/", 3)

        if len(parts) != 4 or parts[0] != "uploads":
            continue

        _, user_id, note_id, filename = parts

        if not all((user_id, note_id, filename)):
            continue

        try:
            table.update_item(
                Key={
                    "pk": f"USER#{user_id}",
                    "sk": f"NOTE#{note_id}"
                },
                ConditionExpression="attribute_exists(pk) AND object_key = :key",
                UpdateExpression=(
                    "SET note_id = :id, filename = :filename, "
                    "object_key = :key, file_size = :size, "
                    "#status = :status, uploaded_at = :uploaded"
                ),
                ExpressionAttributeNames={
                    "#status": "status"
                },
                ExpressionAttributeValues={
                    ":id": note_id,
                    ":filename": filename,
                    ":key": key,
                    ":size": int(obj.get("size", 0)),
                    ":status": "PROCESSED",
                    ":uploaded": record["eventTime"]
                }
            )
        except ClientError as error:
            if error.response["Error"]["Code"] == "ConditionalCheckFailedException":
                continue
            raise


        processed += 1
        print(json.dumps({
            "event": "note_processed",
            "note_id": note_id
        }))

    return {"processed": processed}
