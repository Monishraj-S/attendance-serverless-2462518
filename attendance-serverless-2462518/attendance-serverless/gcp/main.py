import json
import logging
import os
import functions_framework
from google.cloud import storage
from google.api_core.exceptions import PreconditionFailed
from attendance import InvalidFile, is_csv, summarise, summary_name

logging.basicConfig(level=logging.INFO)
client = storage.Client()

@functions_framework.cloud_event
def attendance_handler(cloud_event):
    data = cloud_event.data
    bucket, key = data["bucket"], data["name"]
    if bucket != os.environ["INPUT_BUCKET"] or not is_csv(key):
        logging.warning("SKIPPED %s/%s: unexpected bucket or non-CSV", bucket, key)
        return
    try:
        blob = client.bucket(bucket).blob(key, generation=int(data["generation"]) if data.get("generation") else None)
        summary = summarise(blob.download_as_bytes())
    except InvalidFile as exc:
        logging.warning("SKIPPED %s: %s", key, exc)
        return
    except Exception:
        logging.exception("READ FAILED %s", key)
        raise
    for attempt in range(5):
        dest = summary_name(key)
        try:
            client.bucket(os.environ["OUTPUT_BUCKET"]).blob(dest).upload_from_string(
                json.dumps(summary, indent=2), content_type="application/json", if_generation_match=0)
            break
        except PreconditionFailed:
            if attempt == 4:
                raise
        except Exception:
            logging.exception("WRITE FAILED %s", key)
            raise
    logging.info("PROCESSED %s -> %s; students=%d", key, dest, summary["number_of_students"])
