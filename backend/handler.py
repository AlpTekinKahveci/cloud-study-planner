import base64
import binascii
import json
import os
import re
import uuid
from datetime import datetime, timezone
from decimal import Decimal

import boto3
import jwt
from boto3.dynamodb.conditions import Key
from botocore.exceptions import ClientError
from botocore.config import Config

from auth import authenticate

dynamodb = boto3.resource("dynamodb")
table = dynamodb.Table(os.environ["TABLE_NAME"])

s3 = boto3.client(
    "s3",
    region_name="eu-north-1",
    endpoint_url="https://s3.eu-north-1.amazonaws.com",
    config=Config(
        signature_version="s3v4",
        s3={"addressing_style": "virtual"}
    )
)
bucket = os.environ["NOTES_BUCKET"]

MAX_FILE_SIZE = 2 * 1024 * 1024


class APIError(Exception):
    def __init__(self, status, message):
        self.status = status
        self.message = message


def now():
    return datetime.now(timezone.utc).isoformat()


def json_default(value):
    if isinstance(value, Decimal):
        return int(value) if value % 1 == 0 else float(value)
    raise TypeError("Unsupported value")


def response(status, data):
    return {
        "statusCode": status,
        "headers": {
            "Content-Type": "application/json",
            "Cache-Control": "no-store"
        },
        "body": json.dumps(
            data, default=json_default, ensure_ascii=False
        )
    }


def read_body(event):
    try:
        body = event.get("body") or "{}"

        if event.get("isBase64Encoded"):
            body = base64.b64decode(body)

        data = json.loads(body)

        if not isinstance(data, dict):
            raise ValueError()

        return data

    except (ValueError, TypeError, binascii.Error):
        raise APIError(400, "Invalid JSON body")


def public_item(item):
    return {
        k: v for k, v in item.items()
        if k not in ("pk", "sk", "object_key")
    }


def list_items(pk, prefix):
    args = {
        "KeyConditionExpression": (
            Key("pk").eq(pk)
            & Key("sk").begins_with(prefix)
        )
    }

    items = []

    while True:
        result = table.query(**args)
        items.extend(result.get("Items", []))

        if "LastEvaluatedKey" not in result:
            break

        args["ExclusiveStartKey"] = result["LastEvaluatedKey"]

    items.sort(
        key=lambda item: item.get("created_at", ""),
        reverse=True
    )

    return [public_item(item) for item in items]


def create_task(pk, data):
    title = data.get("title", "")
    course = data.get("course", "")

    if not isinstance(title, str) or not title.strip():
        raise APIError(400, "Title is required")

    if not isinstance(course, str):
        raise APIError(400, "Invalid course")

    if len(title) > 200 or len(course) > 100:
        raise APIError(400, "Text is too long")

    task_id = str(uuid.uuid4())

    item = {
        "pk": pk,
        "sk": f"TASK#{task_id}",
        "task_id": task_id,
        "title": title.strip(),
        "course": course.strip(),
        "completed": False,
        "created_at": now()
    }

    table.put_item(Item=item)

    return response(201, public_item(item))


def upload_note(pk, user_id, data):
    filename = data.get("filename", "")
    content = data.get("content", "")

    if not isinstance(filename, str):
        raise APIError(400, "Invalid filename")

    filename = re.sub(
        r"[^a-zA-Z0-9._-]", "_", filename
    )[:120]

    if not filename.lower().endswith((".pdf", ".txt")):
        raise APIError(400, "Only PDF and TXT files are allowed")

    if not isinstance(content, str):
        raise APIError(400, "Invalid file content")

    if len(content) > 2800000:
        raise APIError(413, "Maximum file size is 2 MB")

    try:
        file_bytes = base64.b64decode(content, validate=True)
    except (ValueError, binascii.Error):
        raise APIError(400, "Invalid file encoding")

    if not file_bytes:
        raise APIError(400, "Empty file")

    if len(file_bytes) > MAX_FILE_SIZE:
        raise APIError(413, "Maximum file size is 2 MB")

    note_id = str(uuid.uuid4())
    object_key = f"uploads/{user_id}/{note_id}/{filename}"

    item = {
        "pk": pk,
        "sk": f"NOTE#{note_id}",
        "note_id": note_id,
        "filename": filename,
        "object_key": object_key,
        "file_size": len(file_bytes),
        "status": "PENDING",
        "created_at": now()
    }

    table.put_item(Item=item)

    try:
        s3.put_object(
            Bucket=bucket,
            Key=object_key,
            Body=file_bytes,
            ContentType=(
                "application/pdf"
                if filename.lower().endswith(".pdf")
                else "text/plain"
            )
        )

    except ClientError:
        try:
            table.update_item(
                Key={"pk": pk, "sk": f"NOTE#{note_id}"},
                UpdateExpression="SET #s = :s",
                ExpressionAttributeNames={"#s": "status"},
                ExpressionAttributeValues={
                    ":s": "FAILED",
                    ":pending": "PENDING"
                },
                ConditionExpression="#s = :pending"
            )
        except ClientError:
            print("Could not update failed upload status")
        raise

    return response(202, public_item(item))


def lambda_handler(event, context):
    method = event.get(
        "requestContext", {}
    ).get("http", {}).get("method", "")

    path = (event.get("rawPath") or "/").rstrip("/") or "/"

    if method == "GET" and path == "/health":
        return response(200, {
            "status": "ok",
            "service": "Cloud Study Planner API",
            "cloud": "AWS"
        })

    try:
        user_id = authenticate(event.get("headers"))
        pk = f"USER#{user_id}"

        if method == "GET" and path == "/me":
            return response(200, {
                "authenticated": True,
                "user_id": user_id
            })

        if path == "/tasks":
            if method == "GET":
                return response(200, {
                    "tasks": list_items(pk, "TASK#")
                })

            if method == "POST":
                return create_task(pk, read_body(event))

        task_match = re.fullmatch(
            r"/tasks/([a-f0-9-]{36})", path
        )

        if task_match:
            task_id = task_match.group(1)
            key = {"pk": pk, "sk": f"TASK#{task_id}"}

            if method == "PATCH":
                completed = read_body(event).get("completed")

                if not isinstance(completed, bool):
                    raise APIError(400, "Expected a boolean")

                result = table.update_item(
                    Key=key,
                    UpdateExpression="SET completed = :c",
                    ExpressionAttributeValues={
                        ":c": completed
                    },
                    ConditionExpression="attribute_exists(pk)",
                    ReturnValues="ALL_NEW"
                )

                return response(
                    200, public_item(result["Attributes"])
                )

            if method == "DELETE":
                table.delete_item(
                    Key=key,
                    ConditionExpression="attribute_exists(pk)"
                )
                return response(200, {"deleted": True})

        if method == "GET" and path == "/notes":
            return response(200, {
                "notes": list_items(pk, "NOTE#")
            })

        if method == "POST" and path == "/notes/upload":
            return upload_note(
                pk, user_id, read_body(event)
            )

        delete_match = re.fullmatch(
            r"/notes/([a-f0-9-]{36})", path
        )

        if method == "DELETE" and delete_match:
            key = {
                "pk": pk,
                "sk": f"NOTE#{delete_match.group(1)}"
            }

            item = table.get_item(
                Key=key, ConsistentRead=True
            ).get("Item")

            if not item:
                raise APIError(404, "Note not found")

            if item.get("status") == "PENDING":
                raise APIError(409, "File is still processing")

            s3.delete_object(
                Bucket=bucket,
                Key=item["object_key"]
            )

            table.delete_item(Key=key)

            return response(200, {"deleted": True})

        note_match = re.fullmatch(
            r"/notes/([a-f0-9-]{36})/download", path
        )

        if method == "GET" and note_match:
            result = table.get_item(
                Key={
                    "pk": pk,
                    "sk": f"NOTE#{note_match.group(1)}"
                }
            )

            item = result.get("Item")

            if not item or item.get("status") != "PROCESSED":
                raise APIError(404, "File not available")

            url = s3.generate_presigned_url(
                "get_object",
                Params={
                    "Bucket": bucket,
                    "Key": item["object_key"],
                    "ResponseContentDisposition": "attachment"
                },
                ExpiresIn=60
            )

            return response(200, {"url": url})

        return response(404, {"error": "Not found"})

    except jwt.InvalidTokenError:
        return response(401, {"error": "Invalid access token"})

    except APIError as error:
        return response(error.status, {"error": error.message})

    except ClientError as error:
        if error.response["Error"]["Code"] == (
            "ConditionalCheckFailedException"
        ):
            return response(404, {"error": "Resource not found"})

        print("AWS error:", error.response["Error"]["Code"])
        return response(500, {"error": "Internal server error"})

    except Exception as error:
        print("Internal error:", type(error).__name__)
        return response(500, {"error": "Internal server error"})
