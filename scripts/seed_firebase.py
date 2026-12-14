"""Default: validate the public seed offline. Explicit apply is create-only."""
import argparse
import hashlib
import json
import logging
import os
from pathlib import Path
import re

from validate_data import ROOT, unique_keys, require, validate


def check_project(actual, expected):
    require(isinstance(actual, str) and re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", actual),
            "use the exact Firebase project ID, not its display name")
    require(actual == expected, "project ID differs from approved configuration")


def same_body(actual, expected):
    return json.dumps(actual, sort_keys=True, default=str) == json.dumps(expected, sort_keys=True)


def apply_seed(db, docs, batch_size=100):
    require(1 <= batch_size <= 400, "invalid batch size")
    created = 0
    paths = sorted(docs)
    for start in range(0, len(paths), batch_size):
        chunk = paths[start:start+batch_size]
        refs = [db.document(path) for path in chunk]
        snapshots = {s.reference.path:s for s in db.get_all(refs)}
        batch = db.batch()
        missing = []
        for ref in refs:
            snap = snapshots.get(ref.path)
            if snap is not None and snap.exists:
                require(same_body(snap.to_dict(), docs[ref.path]), "existing document differs: "+ref.path)
            else:
                batch.create(ref, docs[ref.path])
                missing.append(ref.path)
        if missing:
            # A concurrent creator causes the whole current batch to fail. Retry the same manifest.
            batch.commit()
            created += len(missing)
    verified = 0
    for start in range(0,len(paths),batch_size):
        chunk = paths[start:start+batch_size]
        result = {s.reference.path:s.to_dict() for s in db.get_all([db.document(p) for p in chunk]) if s.exists}
        require(set(result)==set(chunk) and all(same_body(result[p], docs[p]) for p in chunk),
                "post-write verification mismatch")
        verified += len(result)
    return dict(created=created,already_present=verified-created,verified=verified)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--seed",type=Path,default=ROOT/"firebase/seed_data.json")
    group=p.add_mutually_exclusive_group()
    group.add_argument("--dry-run",action="store_true")
    group.add_argument("--apply",action="store_true")
    p.add_argument("--project-id")
    args=p.parse_args()
    raw = args.seed.read_bytes()
    seed = json.loads(raw, object_pairs_hook=unique_keys)
    counts = validate(seed)
    digest = hashlib.sha256(raw).hexdigest()
    if args.project_id or args.apply:
        check_project(args.project_id,os.environ.get("LMS_APPROVED_PROJECT_ID"))
    if not args.apply:
        print(json.dumps(dict(mode="offline",counts=counts,sha256=digest),indent=2))
        return
    require(digest==os.environ.get("LMS_APPROVED_SEED_SHA256"),"approved seed digest mismatch")
    require(not os.environ.get("FIRESTORE_EMULATOR_HOST") or args.project_id.startswith("demo-"),
            "use a demo- project ID on the emulator")
    from google.cloud import firestore
    db=firestore.Client(project=args.project_id, database="(default)")
    check_project(db.project,os.environ.get("LMS_APPROVED_PROJECT_ID"))
    print(json.dumps(apply_seed(db,seed["documents"]),indent=2))


if __name__=="__main__":
    try:
        main()
    except Exception as exc:
        logging.error("Seed stopped (%s): %s", type(exc).__name__,exc)
        raise SystemExit(1)
