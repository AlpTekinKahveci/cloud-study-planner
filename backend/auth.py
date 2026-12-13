import hashlib
import hmac
import json
import os
import time
import uuid
from urllib.request import urlopen

import boto3
import jwt

API_CLIENT_ID = "5e028ee6-894a-4c12-8a25-2e9de44a5ed2"
WEB_CLIENT_ID = "f75ee699-e3cd-41c3-8bac-2985c6c84a10"

JWKS_URL = (
    "https://login.microsoftonline.com/"
    "common/discovery/v2.0/keys"
)

secrets = boto3.client("secretsmanager")

cached_keys = []
keys_fetched_at = 0
secret_key = None


def get_signing_keys():
    global cached_keys, keys_fetched_at

    if not cached_keys or time.monotonic() - keys_fetched_at > 3600:
        with urlopen(JWKS_URL, timeout=5) as response:
            cached_keys = json.load(response)["keys"]

        keys_fetched_at = time.monotonic()

    return cached_keys


def get_secret_key():
    global secret_key

    if secret_key is None:
        response = secrets.get_secret_value(
            SecretId=os.environ["USER_KEY_SECRET_ARN"]
        )
        secret_key = response["SecretString"].encode()

    return secret_key


def authenticate(headers):
    authorization = (headers or {}).get("authorization", "")

    if not authorization.lower().startswith("bearer "):
        raise jwt.InvalidTokenError("Missing access token")

    token = authorization.split(" ", 1)[1]

    header = jwt.get_unverified_header(token)
    unverified = jwt.decode(
        token, options={"verify_signature": False}
    )

    tenant_id = unverified.get("tid")

    try:
        if str(uuid.UUID(tenant_id)) != tenant_id:
            raise ValueError()
    except (ValueError, TypeError, AttributeError):
        raise jwt.InvalidTokenError("Invalid tenant")

    issuer = f"https://login.microsoftonline.com/{tenant_id}/v2.0"

    signing_key = None

    if header.get("alg") != "RS256":
        raise jwt.InvalidTokenError("Invalid algorithm")

    for key in get_signing_keys():
        key_issuer = key.get("issuer", "").replace(
            "{tenantid}", tenant_id
        ).replace("{tenantId}", tenant_id)

        if (
            key.get("kid") == header.get("kid")
            and key_issuer == issuer
            and key.get("kty") == "RSA"
        ):
            signing_key = jwt.PyJWK.from_dict(key).key
            break

    if signing_key is None:
        raise jwt.InvalidTokenError("Signing key not found")

    claims = jwt.decode(
        token,
        signing_key,
        algorithms=["RS256"],
        audience=API_CLIENT_ID,
        issuer=issuer,
        options={
            "require": [
                "exp", "iat", "nbf",
                "sub", "tid", "iss", "aud"
            ]
        },
        leeway=30
    )

    if claims.get("ver") != "2.0":
        raise jwt.InvalidTokenError("Invalid token version")

    if claims.get("azp") != WEB_CLIENT_ID:
        raise jwt.InvalidTokenError("Unauthorized client")

    if "access_as_user" not in claims.get("scp", "").split():
        raise jwt.InvalidTokenError("Missing required scope")

    identity = f"{claims['tid']}:{claims['sub']}"

    user_id = hmac.new(
        get_secret_key(),
        identity.encode(),
        hashlib.sha256
    ).hexdigest()

    return user_id
