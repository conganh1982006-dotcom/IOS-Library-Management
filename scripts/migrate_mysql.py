"""Offline converter for the supplied explicit-column MySQL INSERT dump dialect."""
import argparse
from collections import Counter
import hashlib
import json
import logging
import os
from pathlib import Path
import re
import tempfile

from validate_data import require, validate

TABLES = {"authors":"author_id","categories":"category_id","books":"book_id","borrowers":"borrower_id",
          "users":"user_id","transactions":"tns_id","damaged_books":"issue_id"}
TOKEN = re.compile(r"\s*(NULL\b|-?\d+(?:\.\d+)?|'(?:''|[^'\\])*'|[(),;])", re.I)
HEADER = re.compile(r"INSERT\s+INTO\s+`?(\w+)`?\s*\(([^)]+)\)\s*VALUES\s*", re.I)
POLICY = dict(loanDays=14, renewalDays=7, tierDays=10, rateFirst=1000, rateNext=2000, updatedBy=None)


def statements(source):
    """Split the supported dump without treating semicolons inside a literal as SQL."""
    lexer = re.compile(r"'(?:''|[^'\\])*'|--[^\n]*|;|[^';-]+|-(?!--)")
    chunks = []
    pos = 0
    while pos < len(source):
        token = lexer.match(source,pos)
        require(token is not None,"unsupported escape or unterminated SQL literal")
        word = token[0]
        pos = token.end()
        if word.startswith("--"):
            chunks.append(" ")
        elif word == ";":
            statement = "".join(chunks).strip()
            if statement:
                yield statement+";"
            chunks.clear()
        else:
            chunks.append(word)
    require(not "".join(chunks).strip(),"unterminated SQL statement")


def read_dump(path):
    source = Path(path).read_text(encoding="utf-8-sig")
    tables = {t: {} for t in TABLES}
    schema_tables = set()
    for statement in statements(source):
        ddl = re.match(r"(?i)CREATE\s+TABLE\s+`?(\w+)`?\s*\(",statement)
        if ddl:
            schema_tables.add(ddl[1].lower())
            continue
        if re.match(r"(?i)(?:DROP\s+(?:DATABASE|TABLE)|CREATE\s+DATABASE|USE|SET)\b",statement):
            continue
        h = HEADER.match(statement)
        require(h is not None, "unsupported DML; export explicit-column INSERT statements")
        table, columns = h.groups()
        require(table in TABLES, "unexpected input table")
        cols = [s.strip().strip("`") for s in columns.split(",")]
        require(len(set(cols)) == len(cols) and TABLES[table] in cols, "invalid source columns")
        pos = h.end()

        def token():
            nonlocal pos
            m = TOKEN.match(statement, pos)
            require(m is not None, f"unsupported SQL literal in {table}")
            pos = m.end()
            return m[1]

        while True:
            require(token() == "(", "expected row")
            row = {}
            for i, col in enumerate(cols):
                if i:
                    require(token() == ",", "wrong source column count")
                val = token()
                if val.startswith("'"):
                    val = val[1:-1].replace("''","'")
                elif val.upper() == "NULL":
                    val = None
                else:
                    require(re.fullmatch(r"-?\d+(?:\.\d+)?", val), "unsupported value")
                    val = float(val) if "." in val else int(val)
                row[col] = val
            require(token() == ")", "wrong source column count")
            key = row[TABLES[table]]
            require(type(key) is int and key > 0 and key not in tables[table], "duplicate or invalid legacy PK")
            tables[table][key] = {} if table == "users" else row
            separator = token()
            if separator == ";":
                break
            require(separator == ",", "malformed INSERT")
        require(not statement[pos:].strip(),"unexpected content after INSERT")
    require(set(TABLES) <= schema_tables, "expected complete V1 schema and seed dump")
    return tables


def atomic_file(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode="w", encoding="utf8") as f:
        f.write(content)
    os.replace(f.name, path)


def convert(t):
    docs, mapping, sql, holds = {}, {k:{} for k in TABLES}, [], []
    def insert(table, **fields):
        def literal(v):
            if v is None:
                return "NULL"
            if type(v) is int:
                return str(v)
            require("\\" not in v and "\x00" not in v, "unsupported SQL seed escape")
            return "'" + v.replace("'","''") + "'"
        sql.append(f"INSERT INTO {table} ({', '.join(fields)}) VALUES ({', '.join(map(literal,fields.values()))});")

    def add(table, old, key, data):
        require(re.fullmatch(r"[A-Za-z0-9_-]{1,64}", key), "invalid ID")
        path = table+"/"+key
        require(path not in docs, "duplicate mapped ID")
        docs[path] = data
        mapping[table][old] = key

    for old, row in sorted(t["authors"].items()):
        key = f"author-{old}"
        add("authors",old,key,dict(name=row["name"],birthYear=row["birth_year"],biography=None,nationality=None,portraitUrl=None,active=True))
        insert("authors", id=key,name=row["name"],birth_year=row["birth_year"],nationality=None,portrait_url=None)
    for old, row in sorted(t["categories"].items()):
        key = f"category-{old}"
        add("categories",old,key,dict(name=row["name"],active=True))
        insert("categories",id=key,name=row["name"])
    for old,row in sorted(t["borrowers"].items()):
        require(isinstance(row["name"],str) and row["name"].strip(), "blank borrower name")
        key = f"borrower-{old}"
        mapping["borrowers"][old] = key
        insert("borrowers",id=key,display_name=f"Legacy borrower {old}")
    for old,row in sorted(t["books"].items()):
        key,total,available = row["book_code"],row["total_quantity"],row["available_quantity"]
        require(type(total) is int and type(available) is int and 0<=available<=total, f"invalid inventory {old}")
        author = mapping["authors"][row["author_id"]] if row["author_id"] is not None else None
        cat = mapping["categories"][row["category_id"]] if row["category_id"] is not None else None
        uncertain = total != available or any(r["book_id"] == old for table in ("transactions","damaged_books") for r in t[table].values())
        if uncertain:
            holds.append({"bookId":old,"reason":"Stock/history requires physical reconciliation","total":total,"available":available})
        n = 0 if uncertain else total
        add("books",old,key,dict(title=row["title"],titleKey=row["title"].casefold(),categoryId=cat,
            authorIds=[author] if author else [],isbn=None,pageCount=None,synopsis=None,coverUrl=None,
            publisher=None,languageCode=None,publicationYear=None,edition=None,active=True,availableCount=n))
        insert("books",id=key,title=row["title"],category_id=cat,publication_year=None,edition=None)
        if author:
            insert("book_authors",book_id=key,author_id=author)
        # Ordinals materialize one reviewed snapshot. Never allocate a live ID by counting rows.
        for ordinal in range(1,n+1):
            copy_id = f"{key}-{ordinal:03d}"
            docs["copies/"+copy_id] = dict(bookId=key,status="AVAILABLE",conditionGrade=None,shelfLocation=None,barcode=None,
                                            activeLoanItemId=None,openIssues=0,repairingIssues=0)
            insert("book_copies",id=copy_id,book_id=key,status="AVAILABLE",shelf_location=None,barcode=None)
    for table in ("transactions","damaged_books"):
        for old in t[table]:
            holds.append({"table":table,"legacyId":old,"reason":"No physical copy identifier in V1"})
    docs["settings/default"] = POLICY.copy()
    insert("library_settings",id="default",loan_days=14,renewal_days=7,tier_days=10,rate_first=1000,rate_next=2000)
    seed = dict(version="2.1.1",documents=docs,counts=dict(Counter(p.split("/")[0] for p in docs)))
    validate(seed)
    report = dict(sourceCounts={k:len(v) for k,v in t.items()},legacyToNew=mapping,holds=holds,
                  excludedUserIds=sorted(t["users"]),cloudCounts=seed["counts"])
    return seed, "USE library_management_v21;\nSTART TRANSACTION;\n"+"\n".join(sql)+"\nCOMMIT;\n", report


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("dump", type=Path)
    p.add_argument("--out",type=Path, help="New/reusable output directory")
    p.add_argument("--dry-run",action="store_true",help="Validate only (also default without --out)")
    p.add_argument("--private-borrowers",type=Path,help="Optional local-only identity export; never include in public seed")
    args = p.parse_args()
    t = read_dump(args.dump)
    seed, sql, report = convert(t)
    report["sourceSha256"] = hashlib.sha256(args.dump.read_bytes()).hexdigest()
    print(json.dumps({k:report[k] for k in ("sourceCounts","cloudCounts","holds")},indent=2))
    if args.dry_run or not args.out:
        return
    outputs = {"firebase/seed_data.json":json.dumps(seed,ensure_ascii=False,indent=2)+"\n",
               "sql/seed_v2.sql":sql,"docs/migration_manifest.json":json.dumps(report,indent=2)+"\n"}
    for name, body in outputs.items():
        atomic_file(args.out/name, body)
    if args.private_borrowers:
        require(not args.private_borrowers.exists(), "private output must be new")
        require(not args.private_borrowers.resolve().is_relative_to(args.out.resolve()), "private output must be outside package")
        contact_fields = ("borrower_id","borrower_code","name","email","phone_number")
        local = [{"id":report["legacyToNew"]["borrowers"][i], **{k:r.get(k) for k in contact_fields}}
                 for i,r in t["borrowers"].items()]
        atomic_file(args.private_borrowers,json.dumps(local,ensure_ascii=False,indent=2))
    if report["holds"]:
        logging.warning("Unresolved records: review before approving any upload.")
if __name__=="__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as e:
        logging.error("Migration stopped: %s",e)
        raise SystemExit(1)
