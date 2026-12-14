"""Validate the complete public seed before opening a network connection."""
import argparse
import collections
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIELDS = {
    "authors": {"name", "birthYear", "biography", "nationality", "portraitUrl", "active"},
    "categories": {"name", "active"},
    "books": {"title", "titleKey", "categoryId", "authorIds", "isbn", "pageCount",
              "synopsis", "coverUrl", "publisher", "languageCode", "publicationYear", "edition", "active", "availableCount"},
    "copies": {"bookId", "status", "conditionGrade", "shelfLocation", "barcode", "activeLoanItemId", "openIssues", "repairingIssues"},
    "settings": {"loanDays", "renewalDays", "tierDays", "rateFirst", "rateNext", "updatedBy"},
}


def require(test, message):
    if not test:
        raise ValueError(message)


def validate(seed):
    require(set(seed) == {"version", "documents", "counts"} and seed["version"] == "2.1.1", "manifest version/keys")
    docs = seed["documents"]
    counts = collections.Counter()
    available = collections.Counter()
    for path, data in docs.items():
        parts = path.split("/")
        require(len(parts) == 2 and re.fullmatch(r"[A-Za-z0-9_-]{1,96}", parts[1]), "invalid seed path")
        col, key = parts
        require(col in FIELDS and set(data) == FIELDS[col], f"unexpected seed fields at {path}")
        counts[col] += 1
        if col in ("authors", "books", "categories"):
            require(data["active"] is True, path)
            name = data.get("title", data.get("name"))
            require(isinstance(name, str) and 0 < len(name.strip()) <= 255, path)
        if col == "authors":
            require(all(data[k] is None for k in ("biography","nationality","portraitUrl")) and (data["birthYear"] is None or type(data["birthYear"]) is int), path)
        if col == "books":
            require(data["titleKey"] == data["title"].casefold(), path)
            require(data["categoryId"] is None or "categories/"+data["categoryId"] in docs, path)
            ids = data["authorIds"]
            require(isinstance(ids,list) and len(ids)==len(set(ids)) and all("authors/"+a in docs for a in ids), path)
            require(type(data["availableCount"]) is int and data["availableCount"] >= 0, path)
            require(all(data[k] is None for k in ("isbn","pageCount","synopsis","coverUrl","publisher","languageCode","publicationYear","edition")), path)
        if col == "copies":
            require("books/"+data["bookId"] in docs and data["status"]=="AVAILABLE", path)
            require(all(data[k] is None for k in ("conditionGrade","shelfLocation","barcode")) and data["activeLoanItemId"] is None and
                    all(type(data[k]) is int and data[k]==0 for k in ("openIssues","repairingIssues")), path)
            available[data["bookId"]] += 1
        if col == "settings":
            require(key == "default" and data["updatedBy"] is None, path)
            for k in ("loanDays","renewalDays","tierDays","rateFirst","rateNext"):
                require(type(data[k]) is int and data[k] >= (0 if k.startswith("rate") else 1), path)
    require("settings/default" in docs, "missing default policy")
    for path, data in docs.items():
        if path.startswith("books/"):
            require(data["availableCount"] == available[path.split("/")[1]], "title count mismatch: "+path)
    require(dict(counts) == seed["counts"], "manifest counts do not match documents")
    return dict(sorted(counts.items()))


def unique_keys(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "duplicate JSON key")
        result[key] = value
    return result


def read_seed(path):
    return json.loads(Path(path).read_text(encoding="utf-8"), object_pairs_hook=unique_keys)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path", nargs="?", default=ROOT/"firebase/seed_data.json")
    print(validate(read_seed(parser.parse_args().path)))
