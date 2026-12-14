import concurrent.futures
from contextlib import closing
from datetime import date, timedelta
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import threading
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"scripts"))
from relational_service import Conflict, new_id, session
from migrate_mysql import TABLES, convert, read_dump
from seed_firebase import apply_seed, check_project
from validate_data import read_seed, validate

DAY=date(2026,1,1)
A,B,C="AST0001-001","AST0001-002","THE0001-001"


def sqlite_sql(name):
    text=(ROOT/"sql"/name).read_text()
    text = text.replace("FOR EACH ROW SET NEW.original_due_date = OLD.original_due_date;",
        "FOR EACH ROW WHEN NEW.original_due_date <> OLD.original_due_date BEGIN SELECT RAISE(ABORT,'immutable original due date'); END;")
    lines=[s for s in text.splitlines() if not s.startswith(("CREATE DATABASE ","USE ","SET default_storage_engine"))]
    return "\n".join(lines).replace("START TRANSACTION;","BEGIN;").replace("CHAR_LENGTH(","length(")


def connect(path):
    db=sqlite3.connect(path,timeout=10,isolation_level=None)
    db.row_factory=sqlite3.Row
    db.execute("PRAGMA foreign_keys=ON")
    return db


class Foundation(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path=Path(self.temp.name)/"test.db"
        self.db=connect(self.path)
        self.addCleanup(self.db.close)
        self.db.executescript(sqlite_sql("schema_v2.sql"))
        self.db.executescript(sqlite_sql("seed_v2.sql"))
        self.db.executemany("INSERT INTO users(uid,role,display_name) VALUES(?,?,?)",
                            [(v,r,v) for v,r in (("staff","STAFF"),("staff2","STAFF"),("admin","ADMIN"),("reader","BORROWER"))])
        self.db.execute("UPDATE borrowers SET uid='reader' WHERE id='borrower-1'")

    def op(self,method,*args,actor="staff",day=DAY,**kwargs):
        with session(self.db,actor,day) as ops:
            return getattr(ops,method)(*args,**kwargs)

    def val(self,sql,*args):
        return self.db.execute(sql,args).fetchone()[0]

    def loan(self,copies=(A,),request=None):
        return self.op("checkout","borrower-1",list(copies),request)

    def item(self,copy=A):
        return self.val("SELECT id FROM loan_items WHERE copy_id=?",copy)

    def status(self,copy=A):
        return self.val("SELECT status FROM book_copies WHERE id=?",copy)

    def damage(self,reasons):
        self.op("report_batch",[(copy,reason,None) for copy,reason in reasons])
        return [r[0] for r in self.db.execute("SELECT id FROM damage_reports ORDER BY rowid")]

    def charge(self):
        self.loan()
        return self.op("assess",self.item(),"DAMAGE",10000,"Cover replacement")

    def pay(self,fine,amount,key=None):
        key=key or new_id()
        self.op("initiate",key,fine,amount,actor="reader")
        self.op("confirm",key)
        return key

    def debt(self):
        return self.val("SELECT outstanding_vnd FROM v_fine_balance")

    def test_01_one(self):
        self.loan()
        self.assertEqual((self.status(),self.val("SELECT available FROM v_inventory WHERE book_id='AST0001'")),("BORROWED",14))

    def test_02_multi_title(self):
        self.loan([A,C])
        self.assertEqual(self.val("SELECT count(DISTINCT ticket_id) FROM loan_items"),1)
        self.assertEqual(self.status(C),"BORROWED")

    def test_03_multi_copy(self):
        self.loan([A,B])
        self.assertEqual(self.val("SELECT count(*) FROM loan_items"),2)
        self.assertEqual(self.val("SELECT available FROM v_inventory WHERE book_id='AST0001'"),13)

    def test_04_race(self):
        barrier=threading.Barrier(2)
        def run(actor):
            with closing(connect(self.path)) as db:
                barrier.wait(timeout=5)
                try:
                    with session(db,actor,DAY) as op:
                        op.checkout("borrower-1",[A])
                    return "committed"
                except Conflict:
                    return "unavailable"
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            self.assertCountEqual(pool.map(run,["staff","staff2"]),["committed","unavailable"])
        self.assertEqual(self.val("SELECT count(*) FROM loan_items"),1)

    def test_05_partial(self):
        self.loan([A,B])
        self.op("close_item",self.item(A))
        self.assertEqual((self.status(A),self.status(B)),("AVAILABLE","BORROWED"))

    def test_06_renew_snapshot(self):
        self.loan([A,B])
        self.db.execute("UPDATE library_settings SET renewal_days=30")
        self.op("renew",self.item(A),"2026-01-15","renew-a")
        rows=list(self.db.execute("SELECT due_on,renewals FROM loan_items ORDER BY copy_id"))
        self.assertEqual([tuple(r) for r in rows],[("2026-01-22",1),("2026-01-15",0)])

    def test_07_overdue(self):
        self.loan()
        self.db.execute("UPDATE library_settings SET rate_next=9000")
        self.op("close_item",self.item(),day=DAY+timedelta(days=25))
        self.assertEqual(self.debt(),12000)

    def test_08_damaged_return(self):
        self.loan()
        self.op("close_item",self.item(),"Torn cover")
        self.assertEqual(self.status(),"DAMAGED")
        self.assertEqual(self.val("SELECT loan_item_id FROM damage_reports"),self.item())

    def test_09_batch(self):
        ids=self.damage([(A,"Cover"),(C,"Spine")])
        self.assertEqual(self.val("SELECT count(DISTINCT batch_id) FROM damage_reports"),1)
        self.assertEqual(self.val("SELECT sum(damaged) FROM v_inventory"),2)
        self.op("repair",ids[0],"Rebound")
        self.assertEqual(self.val("SELECT sum(damaged) FROM v_inventory"),1)

    def test_10_open_issues(self):
        first,second=self.damage([(A,"Cover"),(A,"Pages")])
        self.assertEqual(self.val("SELECT sum(damaged) FROM v_inventory"),1)
        self.op("repair",first)
        self.assertEqual(self.status(),"UNDER_REPAIR")
        self.op("repair",first,"Rebound")
        self.assertEqual(self.status(),"DAMAGED")
        self.op("repair",second,"Replaced")
        self.assertEqual(self.status(),"AVAILABLE")

    def test_11_repair_replay(self):
        issue,=self.damage([(A,"Spine")])
        self.assertTrue(self.op("repair",issue,"Fixed"))
        self.assertFalse(self.op("repair",issue,"Fixed"))
        self.assertEqual(self.val("SELECT sum(available) FROM v_inventory"),80)

    def test_12_retirement(self):
        issue,=self.damage([(A,"Water")])
        self.op("retire",A,"Approved disposal",actor="admin")
        self.op("repair",issue,"Disposed")
        self.assertEqual(self.status(),"RETIRED")
        with self.assertRaises(Conflict):
            self.loan()

    def test_13_partial_payment(self):
        fine=self.charge()
        self.pay(fine,4000)
        self.assertEqual(self.debt(),6000)

    def test_14_full_and_replay(self):
        fine=self.charge()
        key=self.pay(fine,10000)
        self.op("initiate",key,fine,10000,actor="reader")
        self.assertFalse(self.op("confirm",key))
        self.assertEqual((self.debt(),self.val("SELECT count(*) FROM fine_payments")),(0,1))

    def test_15_overpay(self):
        fine=self.charge()
        with self.assertRaises(Conflict):
            self.pay(fine,10001)
        self.op("initiate","p1",fine,7000)
        self.op("initiate","p2",fine,7000)
        self.op("confirm","p1")
        with self.assertRaises(Conflict):
            self.op("confirm","p2")
        self.assertEqual(self.debt(),3000)

    def test_16_duplicate(self):
        self.assertEqual(len({new_id() for _ in range(1000)}),1000)
        self.op("checkout","borrower-1",[A],ticket="stable-id")
        with self.assertRaises(sqlite3.IntegrityError):
            self.op("checkout","borrower-1",[B],ticket="stable-id")
        self.assertEqual(self.status(B),"AVAILABLE")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("""INSERT INTO loan_items(id,ticket_id,copy_id,original_due_date,due_on,state)
                VALUES('new','stable-id',?,'2026-01-22','2026-01-22','ACTIVE')""",(A,))

    def test_17_rollback(self):
        self.loan([C])
        with self.assertRaises(Conflict):
            self.loan([A,C])
        self.assertEqual((self.status(A),self.val("SELECT count(*) FROM loan_tickets")),("AVAILABLE",1))
        self.assertEqual(self.val("SELECT count(*) FROM audit_logs WHERE action='CHECKOUT'"),1)

    def test_18_unauthorized(self):
        fine=self.charge()
        self.op("initiate","p",fine,100,actor="reader")
        for method,args in (("confirm",("p",)),("checkout",("borrower-1",[B])),
                            ("retire",(C,"x")),("request",("borrower-2",{"AST0001":1}))):
            with self.assertRaises(PermissionError):
                self.op(method,*args,actor="reader")
        self.assertEqual(self.debt(),10000)

    def test_19_request_race(self):
        req=self.op("request","borrower-1",{"AST0001":1},actor="reader")
        self.op("decide",req,"APPROVED")
        self.assertEqual(self.val("SELECT sum(available) FROM v_inventory"),80)
        self.loan()
        with self.assertRaises(Conflict):
            self.loan([A],req)
        with self.assertRaises(Conflict):
            self.loan([C],req)
        self.assertEqual(self.val("SELECT status FROM borrow_requests"),"APPROVED")
        self.loan([B],req)
        self.assertEqual(self.val("SELECT status FROM borrow_requests"),"FULFILLED")
        self.assertEqual(self.status(C),"AVAILABLE")

    def test_20_repeat_migration(self):
        # A tiny independent dump, with synthetic identities only.
        sql="\n".join(f"CREATE TABLE {t} (stub int);" for t in TABLES)
        sql+="\nINSERT INTO books (book_id,title,author_id,category_id,total_quantity,available_quantity,book_code) VALUES (7,'Reader''s Book',NULL,NULL,2,2,'EX7');"
        source=Path(self.temp.name)/"v1.sql"
        source.write_text(sql)
        one=convert(read_dump(source))
        two=convert(read_dump(source))
        self.assertEqual(one,two)
        store=FakeStore()
        self.assertEqual(apply_seed(store,one[0]["documents"],2)["created"],4)
        repeat=apply_seed(store,two[0]["documents"],2)
        self.assertEqual((repeat["created"],repeat["verified"]),(0,4))

    def test_21_waiver(self):
        fine=self.charge()
        self.pay(fine,4000)
        self.op("waive",fine,2000,"Policy exception")
        self.assertEqual(self.debt(),4000)
        with self.assertRaises(Conflict):
            self.op("waive",fine,5000,"Exceeds debt")

    def test_22_seed_safety(self):
        seed=read_seed(ROOT/"firebase/seed_data.json")
        self.assertEqual(sum(validate(seed).values()),94)
        for actual,expected in [("IOS-Library-Management","IOS-Library-Management"),("demo-wrong","demo-correct")]:
            with self.assertRaises(ValueError):
                check_project(actual,expected)
        store=FakeStore()
        apply_seed(store,seed["documents"])
        store.data["books/AST0001"]["availableCount"]=-1
        with self.assertRaises(ValueError):
            apply_seed(store,seed["documents"])
        seed["documents"]["borrowers/private"]={"email":"x"}
        with self.assertRaises(ValueError):
            validate(seed)

    def test_23_active_copy_unique_across_tickets(self):
        self.loan([A])
        other=self.loan([B])
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("""INSERT INTO loan_items(id,ticket_id,copy_id,original_due_date,due_on,state)
                VALUES('duplicate',?,?,'2026-02-01','2026-02-01','ACTIVE')""",(other,A))
        self.op("close_item",self.item())
        self.loan([A])
        self.assertEqual(self.val("SELECT count(*) FROM loan_items WHERE copy_id=?",A),2)

    def test_24_uncertain_history(self):
        t={name:{} for name in TABLES}
        t["books"][1]=dict(title="X",book_code="X",total_quantity=2,available_quantity=1,category_id=None,author_id=None)
        t["transactions"][9]=dict(book_id=1)
        seed,_,report=convert(t)
        self.assertEqual((seed["documents"]["books/X"]["availableCount"],len(report["holds"])),(0,2))

    def test_25_once_and_policy(self):
        self.loan()
        key=self.item()
        for _ in range(2):
            with session(self.db,"staff",DAY) as op:
                op.renew(key,"2026-01-15","press-1")
        self.assertEqual(self.val("SELECT renewals FROM loan_items WHERE id=?",key),1)
        with self.assertRaises(Conflict):
            with session(self.db,"staff",DAY) as op:
                op.renew("different","2026-01-15","press-1")
        with self.assertRaises(PermissionError):
            self.op("change_policy",21,10,10,1000,2000)
        self.op("change_policy",21,10,10,1000,2000,actor="admin")
        self.loan([B])
        self.assertEqual(self.val("SELECT due_on FROM loan_items WHERE copy_id=?",B),"2026-01-22")

    def test_26_multi_return_rollback_and_lost(self):
        self.loan([A,B])
        with self.assertRaises(Conflict):
            with session(self.db,"staff",DAY) as op:
                op.close_item(self.item(A))
                op.close_item("missing")
        self.assertEqual(self.status(A),"BORROWED")
        with session(self.db,"staff",DAY) as op:
            op.close_item(self.item(A))
            op.close_item(self.item(B),lost=True)
            op.assess(self.item(B),"LOST_BOOK",25000,"Documented replacement")
        self.assertEqual((self.status(A),self.status(B),self.debt()),("AVAILABLE","LOST",25000))

    def test_27_review_reproduction(self):
        self.loan()
        item = self.item()
        day = date(2026,1,21)
        for _ in range(2):
            with self.assertRaisesRegex(Conflict,"overdue"):
                self.op("renew",item,"2026-01-15","late",day=day)
        row = self.db.execute("SELECT original_due_date,due_on,renewals FROM loan_items").fetchone()
        self.assertEqual(tuple(row),("2026-01-15","2026-01-15",0))
        self.assertEqual(self.val("SELECT count(*) FROM audit_logs WHERE action='RENEW'"),0)
        self.op("close_item",item,day=day)
        self.assertEqual(self.debt(),6000)
        with self.assertRaises(Conflict):
            self.op("close_item",item,day=day)
        self.assertEqual(self.val("SELECT count(*) FROM fines"),1)

    def test_28_history_boundary_and_replay(self):
        self.loan()
        item = self.item()
        for day in (date(2026,1,15), date(2026,2,1)):
            self.assertEqual(self.op("renew",item,"2026-01-15","once",day=day),"2026-01-22")
        with self.assertRaisesRegex(Conflict,"changed"):
            self.op("renew",item,"2026-01-15","different",day=date(2026,1,16))
        self.op("renew",item,"2026-01-22","second",day=date(2026,1,22))
        events = [json.loads(r[0]) for r in self.db.execute(
            "SELECT detail FROM audit_logs WHERE action='RENEW' ORDER BY rowid")]
        self.assertEqual([(e["before"],e["after"]) for e in events],
                         [("2026-01-15","2026-01-22"),("2026-01-22","2026-01-29")])
        self.assertEqual(self.val("SELECT original_due_date FROM loan_items"),"2026-01-15")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE loan_items SET original_due_date='2026-01-14' WHERE id=?",(item,))
        self.op("close_item",item,day=date(2026,1,30))
        self.assertEqual(self.debt(),1000)
        with self.assertRaisesRegex(Conflict,"closed"):
            self.op("renew",item,"2026-01-29","closed",day=date(2026,1,30))

    def test_29_estimate_to_posted(self):
        self.loan([A,B])
        self.op("change_policy",20,10,2,12000,20000,actor="admin")
        for delta, amount in ((14,0),(15,2000),(24,20000),(25,24000)):
            summary = self.op("financial_summary","borrower-1",actor="reader",day=DAY+timedelta(days=delta))
            self.assertEqual((summary["outstandingVnd"],summary["estimatedOverdueVnd"]),(0,amount))
        self.assertEqual(self.val("SELECT count(*) FROM fines"),0)
        late = DAY+timedelta(days=25)
        self.op("close_item",self.item(A),day=late)
        fine = self.val("SELECT id FROM fines")
        self.pay(fine,3000)
        self.op("waive",fine,1000,"approved")
        for _ in range(2):
            self.assertEqual(self.op("financial_summary","borrower-1",day=late),
                             {"asOf":"2026-01-26","outstandingVnd":8000,"estimatedOverdueVnd":12000})
        with self.assertRaises(PermissionError):
            self.op("financial_summary","borrower-2",actor="reader",day=late)
        with self.assertRaises(Conflict):
            self.op("assess",self.item(B),"OVERDUE",1000,"daily job")

    def test_30_concurrent_stale_renewals(self):
        self.loan()
        item = self.item()
        barrier = threading.Barrier(2)
        def attempt(actor):
            with closing(connect(self.path)) as db:
                barrier.wait(timeout=5)
                try:
                    with session(db,actor,DAY) as op:
                        return op.renew(item,"2026-01-15",actor+"-intent")
                except Conflict:
                    return "stale"
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            self.assertCountEqual(pool.map(attempt,["staff","staff2"]),["2026-01-22","stale"])
        self.assertEqual(self.val("SELECT renewals FROM loan_items"),1)

    def test_31_optional_attributes(self):
        self.db.execute("UPDATE book_copies SET barcode='000127',shelf_location='A2' WHERE id=?",(A,))
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE book_copies SET barcode='000127' WHERE id=?",(B,))
        req = self.op("request","borrower-1",{"AST0001":1})
        self.op("decide",req,"REJECTED","Requested title withdrawn")
        self.assertEqual(self.val("SELECT rejection_reason FROM borrow_requests"),"Requested title withdrawn")
        self.assertIsNotNone(self.val("SELECT handled_at FROM borrow_requests"))
        self.op("report_batch",[(A,"Torn cover",None,{"damageType":"Cover","severity":"Minor"})])
        issue = self.val("SELECT id FROM damage_reports")
        self.op("repair",issue,"Rebound",25000)
        self.assertEqual(tuple(self.db.execute("SELECT damage_type,severity,repair_cost FROM damage_reports").fetchone()),
                         ("Cover","Minor",25000))
        self.assertEqual(self.val("SELECT count(*) FROM fines"),0)

    def test_32_unverified_seed(self):
        seed=read_seed(ROOT/"firebase/seed_data.json")
        for path,field,value in (("books/AST0001","publicationYear",1998),
                  ("authors/author-1","portraitUrl","unverified"),("copies/AST0001-001","barcode","guess")):
            seed["documents"][path][field]=value
            with self.assertRaises(ValueError):
                validate(seed)
            seed["documents"][path][field]=None
        self.assertEqual(sum(validate(seed).values()),94)


class FakeStore:
    """Only the create/get surface used by the seeder. No IAM, network or Rules."""
    def __init__(self):
        self.data={}
    def document(self,path):
        class Ref:
            pass
        ref=Ref()
        ref.path=path
        return ref
    def get_all(self,refs):
        class Snapshot:
            def __init__(self,ref,body):
                self.reference,self.body,self.exists=ref,body,body is not None
            def to_dict(self):
                return self.body
        return [Snapshot(r,self.data.get(r.path)) for r in refs]
    def batch(self):
        pending={}
        store=self
        class Batch:
            def create(self,ref,body):
                pending[ref.path]=body.copy()
            def commit(self):
                if pending.keys() & store.data.keys():
                    raise ValueError("exists")
                store.data.update(pending)
        return Batch()
