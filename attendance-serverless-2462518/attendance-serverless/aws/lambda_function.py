import json
import logging
import os
from urllib.parse import unquote_plus
import boto3
from botocore.exceptions import ClientError
from attendance import InvalidFile, is_csv, summarise, summary_name

s3 = boto3.client("s3")
log = logging.getLogger()
log.setLevel(logging.INFO)

def lambda_handler(event, context):
    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        key = unquote_plus(record["s3"]["object"]["key"])
        if bucket != os.environ["INPUT_BUCKET"] or not is_csv(key):
            log.warning("SKIPPED %s/%s: unexpected bucket or non-CSV", bucket, key)
            continue
        try:
            raw = s3.get_object(Bucket=bucket, Key=key)["Body"].read()
            summary = summarise(raw)
        except InvalidFile as exc:
            log.warning("SKIPPED %s: %s", key, exc)
            continue
        except ClientError:
            log.exception("READ FAILED %s", key)
            raise
        # Conditional creation prevents overwriting even across concurrent instances.
        for attempt in range(5):
            dest = summary_name(key)
            try:
                s3.put_object(Bucket=os.environ["OUTPUT_BUCKET"], Key=dest,
                              Body=json.dumps(summary, indent=2).encode(), ContentType="application/json", IfNoneMatch="*")
                break
            except ClientError as exc:
                if exc.response.get("ResponseMetadata", {}).get("HTTPStatusCode") not in (409, 412) or attempt == 4:
                    log.exception("WRITE FAILED %s", key)
                    raise
        log.info("PROCESSED %s -> %s; students=%d", key, dest, summary["number_of_students"])
    return {"status": "complete"}
