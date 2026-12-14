"""Reference business commands. Use session() around one command or a complete basket.
MySQL caller supplies a PyMySQL connection with DictCursor. SQLite is the offline test adapter.
The actor argument comes from an authenticated operator, never from an iOS request body.
"""
from collections import Counter
from contextlib import contextmanager
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo
import hashlib
import json
import sqlite3
from uuid import uuid4


from loan_policy import Conflict, overdue_charge, renewed_due


def need(value, message):
    if not value:
        raise Conflict(message)


def new_id():
    return uuid4().hex


class Operations:
    def __init__(self, db, actor, today):
        self.db = db
        self.local = isinstance(db,sqlite3.Connection)
        self.actor = actor
        self.demo_day = today
        profile = self.one("SELECT role,active FROM users WHERE uid=?",actor,lock=True)
        if not profile["active"]:
            raise PermissionError("inactive account")
        self.role = profile["role"]

    @property
    def today(self):
        return self.demo_day or datetime.now(ZoneInfo("Asia/Ho_Chi_Minh")).date()

    def run(self, query, *args, lock=False):
        cur = self.db.cursor()
        if not self.local:
            query = query.replace("?","%s")
            if lock:
                query += " FOR UPDATE"
        cur.execute(query,args)
        return cur

    def one(self, query, *args, lock=False):
        row = self.run(query,*args,lock=lock).fetchone()
        need(row is not None,"record absent")
        return row

    def permit(self,*roles):
        if self.role not in roles:
            raise PermissionError("role denied")

    def borrower(self, key):
        row = self.one("SELECT active,uid FROM borrowers WHERE id=?",key,lock=True)
        need(row["active"],"inactive borrower")
        if self.role=="BORROWER" and row["uid"]!=self.actor:
            raise PermissionError("another borrower")

    def audit(self, action, target, detail=None):
        self.run("INSERT INTO audit_logs(id,actor_uid,action,target_id,detail) VALUES(?,?,?,?,?)",
                 new_id(),self.actor,action,target,detail)

    def once(self, command_id, action, payload, perform):
        """In this session, run an authorized command once or return its prior result.
        The trusted caller supplies the action and uses the very same payload for execution.
        """
        need(isinstance(command_id,str) and 0<len(command_id)<=128,"invalid command ID")
        event=hashlib.sha256(json.dumps([self.actor,command_id]).encode()).hexdigest()
        signature=hashlib.sha256(json.dumps([action,payload],sort_keys=True,
                                           separators=(",",":")).encode()).hexdigest()
        prior=self.run("SELECT detail FROM audit_logs WHERE id=?",event,lock=True).fetchone()
        if prior:
            receipt=json.loads(prior["detail"])
            need(receipt["signature"]==signature,"command ID reused with different input")
            return receipt["result"]
        result=perform()
        detail=json.dumps(dict(signature=signature,result=result),separators=(",",":"))
        self.run("INSERT INTO audit_logs(id,actor_uid,action,target_id,detail) VALUES(?,?,?,?,?)",
                 event,self.actor,"COMMAND_COMMITTED",command_id,detail)
        return result

    def change_policy(self,loan_days,renewal_days,tier_days,rate_first,rate_next):
        self.permit("ADMIN")
        fields=(loan_days,renewal_days,tier_days,rate_first,rate_next)
        need(all(type(n) is int for n in fields) and min(fields[:3])>0 and min(fields[3:])>=0,"invalid policy")
        old=self.one("SELECT * FROM library_settings WHERE id='default'",lock=True)
        self.run("""UPDATE library_settings SET loan_days=?,renewal_days=?,tier_days=?,rate_first=?,
                 rate_next=?,updated_by=? WHERE id='default'""",*fields,self.actor)
        self.audit("CHANGE_POLICY","default",json.dumps({"before":dict(old),"after":fields}))

    def request(self, borrower, lines):
        self.borrower(borrower)
        need(lines and all(type(q) is int and q>0 for q in lines.values()),"invalid cart")
        key = new_id()
        self.run("INSERT INTO borrow_requests(id,borrower_id,created_by,status) VALUES(?,?,?,'PENDING')",
                 key,borrower,self.actor)
        for book,qty in sorted(lines.items()):
            need(self.one("SELECT active FROM books WHERE id=?",book)["active"],"archived title")
            self.run("INSERT INTO borrow_request_items(request_id,book_id,quantity) VALUES(?,?,?)",key,book,qty)
        self.audit("REQUEST",key)
        return key

    def decide(self, key, decision, rejection_reason=None):
        need(rejection_reason is None or (decision=="REJECTED" and isinstance(rejection_reason,str) and
             0<len(rejection_reason.strip())<=500), "invalid rejection reason")
        req = self.one("SELECT * FROM borrow_requests WHERE id=?",key,lock=True)
        if decision=="CANCELLED":
            self.borrower(req["borrower_id"])
            need(req["status"] in ("PENDING","APPROVED"),"request already closed")
        else:
            self.permit("STAFF","ADMIN")
            need(decision in ("APPROVED","REJECTED") and req["status"]=="PENDING","invalid decision")
        handler = self.actor if decision!="CANCELLED" else req["handled_by"]
        if decision == "CANCELLED":
            self.run("UPDATE borrow_requests SET status=? WHERE id=?", decision, key)
        else:
            self.run("""UPDATE borrow_requests SET status=?,handled_by=?,handled_at=CURRENT_TIMESTAMP,
                     rejection_reason=? WHERE id=?""",decision,handler,rejection_reason,key)
        self.audit(decision,key)

    def checkout(self, borrower, copies, request=None, ticket=None):
        self.permit("STAFF","ADMIN")
        self.borrower(borrower)
        need(copies and len(set(copies))==len(copies),"empty or duplicate scanned copies")
        ticket = ticket or new_id()
        if request:
            req = self.one("SELECT * FROM borrow_requests WHERE id=?",request,lock=True)
            need(req["borrower_id"]==borrower and req["status"]=="APPROVED","request is not eligible")
        policy = self.one("SELECT * FROM library_settings WHERE id='default'",lock=True)
        issued_on = self.today
        snapshot = [policy[k] for k in ("loan_days","renewal_days","tier_days","rate_first","rate_next")]
        self.run("""INSERT INTO loan_tickets(id,request_id,borrower_id,issued_by,issued_on,
                 loan_days,renewal_days,tier_days,rate_first,rate_next) VALUES(?,?,?,?,?,?,?,?,?,?)""",
                 ticket, request, borrower,self.actor,issued_on.isoformat(),*snapshot)
        actual = Counter()
        for copy in sorted(copies):
            c = self.one("SELECT * FROM book_copies WHERE id=?",copy,lock=True)
            need(c["status"]=="AVAILABLE","copy unavailable: "+copy)
            need(self.one("SELECT active FROM books WHERE id=?",c["book_id"],lock=True)["active"],"archived title")
            actual[c["book_id"]] += 1
            due = issued_on+timedelta(days=policy["loan_days"])
            self.run("INSERT INTO loan_items(id,ticket_id,copy_id,original_due_date,due_on,state) VALUES(?,?,?,?,?,'ACTIVE')",
                     new_id(),ticket,copy,due.isoformat(),due.isoformat())
            self.run("UPDATE book_copies SET status='BORROWED' WHERE id=?",copy)
        if request:
            expected = {r["book_id"]:r["quantity"] for r in self.run(
                "SELECT book_id,quantity FROM borrow_request_items WHERE request_id=?",request)}
            need(dict(actual)==expected,"quantities differ from approved request")
            self.run("UPDATE borrow_requests SET status='FULFILLED' WHERE id=?",request)
        self.audit("CHECKOUT",ticket)
        return ticket

    def item(self,key):
        return self.one("""SELECT i.*,t.issued_on,t.renewal_days,t.tier_days,t.rate_first,t.rate_next
            FROM loan_items i JOIN loan_tickets t ON t.id=i.ticket_id WHERE i.id=?""",key,lock=True)

    def renew(self, key, expected_due, command_id):
        """Same intent replays its committed result, even after the due date."""
        self.permit("STAFF","ADMIN")
        expected = date.fromisoformat(str(expected_due)).isoformat()

        def apply():
            item = self.item(key)
            need(item["state"] == "ACTIVE", "loan closed")
            business_day = self.today
            next_due = renewed_due(item["issued_on"], item["due_on"], expected,
                                   business_day, item["renewal_days"])
            self.run("UPDATE loan_items SET due_on=?,renewals=renewals+1 WHERE id=?",next_due,key)
            self.audit("RENEW", key, json.dumps({"before":str(item["due_on"]), "after":next_due,
                        "businessDay":business_day.isoformat(), "commandId":command_id}))
            return next_due

        return self.once(command_id,"RENEW",{"item":key,"expectedDue":expected},apply)

    def financial_summary(self, borrower):
        self.borrower(borrower)
        # One SELECT supplies both parts from the same committed snapshot, even at READ COMMITTED.
        rows = self.run("""SELECT outstanding_vnd AS posted, NULL AS due_on, NULL AS tier_days,
                   NULL AS rate_first, NULL AS rate_next FROM v_fine_balance WHERE borrower_id=?
               UNION ALL
               SELECT 0,i.due_on,t.tier_days,t.rate_first,t.rate_next
               FROM loan_items i JOIN loan_tickets t ON t.id=i.ticket_id
               WHERE t.borrower_id=? AND i.state='ACTIVE'""", borrower, borrower)
        business_day = self.today
        posted = estimated = 0
        for row in rows:
            posted += int(row["posted"])
            if row["due_on"] is not None:
                _, fee = overdue_charge(row["due_on"], business_day, row["tier_days"],
                                        row["rate_first"], row["rate_next"])
                estimated += fee
        return {"asOf":business_day.isoformat(), "outstandingVnd":posted, "estimatedOverdueVnd":estimated}

    def close_item(self,key,damage=None,lost=False):
        self.permit("STAFF","ADMIN")
        item=self.item(key)
        need(item["state"]=="ACTIVE" and not(lost and damage),"invalid close")
        business_day = self.today
        need(business_day>=date.fromisoformat(str(item["issued_on"])),"closure before checkout")
        copy=item["copy_id"]
        self.one("SELECT id FROM book_copies WHERE id=?",copy,lock=True)
        late, fee = overdue_charge(item["due_on"], business_day, item["tier_days"],
                                   item["rate_first"], item["rate_next"])
        self.run("UPDATE loan_items SET state=?,returned_on=?,closed_by=? WHERE id=?",
                 "LOST" if lost else "RETURNED",business_day.isoformat(),self.actor,key)
        self.run("UPDATE book_copies SET status=? WHERE id=?","LOST" if lost else "AVAILABLE",copy)
        if damage:
            self.report_batch([(copy,damage,key)])
        if fee:
            self._record_fine(key,"OVERDUE",fee,f"{late} days past due")
        self.audit("LOST" if lost else "RETURN",key)

    def report_batch(self, reports):
        self.permit("STAFF","ADMIN")
        need(reports,"empty report")
        batch=new_id()
        for entry in sorted(reports,key=lambda r:r[0]):
            copy, reason, item, *extra = entry
            metadata = extra[0] if extra else {}
            need(len(extra)<=1 and isinstance(metadata,dict) and
                 set(metadata)<= {"damageType","severity"}, "invalid damage attributes")
            for field, limit in (("damageType",80),("severity",40)):
                value = metadata.get(field)
                need(value is None or isinstance(value,str) and 0<len(value.strip())<=limit, "invalid "+field)
            state=self.one("SELECT status FROM book_copies WHERE id=?",copy,lock=True)["status"]
            need(state in ("AVAILABLE","DAMAGED","UNDER_REPAIR"),"copy is out of circulation or on loan")
            need(isinstance(reason,str) and reason.strip(),"empty reason")
            self.run("""INSERT INTO damage_reports(id,batch_id,copy_id,loan_item_id,reason,state,reported_by,damage_type,severity)
                VALUES(?,?,?,?,?,'OPEN',?,?,?)""",new_id(),batch,copy,item,reason,self.actor,
                     metadata.get("damageType"),metadata.get("severity"))
            if state=="AVAILABLE":
                self.run("UPDATE book_copies SET status='DAMAGED' WHERE id=?",copy)
        self.audit("REPORT_DAMAGE",batch)
        return batch

    def repair(self,key, resolution=None, repair_cost=None):
        self.permit("STAFF","ADMIN")
        need(repair_cost is None or (resolution is not None and type(repair_cost) is int and repair_cost>=0),
             "invalid repair cost")
        report=self.one("SELECT * FROM damage_reports WHERE id=?",key,lock=True)
        copy=report["copy_id"]
        status=self.one("SELECT status FROM book_copies WHERE id=?",copy,lock=True)["status"]
        if report["state"]=="RESOLVED":
            return False
        if resolution is None:
            if report["state"]=="REPAIRING":
                return False
            self.run("UPDATE damage_reports SET state='REPAIRING' WHERE id=?",key)
        else:
            need(resolution.strip(),"missing resolution")
            self.run("""UPDATE damage_reports SET state='RESOLVED',resolved_by=?,resolved_at=CURRENT_TIMESTAMP,
                     resolution=?,repair_cost=? WHERE id=?""",self.actor,resolution,repair_cost,key)
        if status in ("DAMAGED","UNDER_REPAIR"):
            states={r["state"] for r in self.run("SELECT state FROM damage_reports WHERE copy_id=?",copy)}
            next_state="UNDER_REPAIR" if "REPAIRING" in states else ("DAMAGED" if "OPEN" in states else "AVAILABLE")
            self.run("UPDATE book_copies SET status=? WHERE id=?",next_state,copy)
        self.audit("START_REPAIR" if resolution is None else "RESOLVE",key,resolution)
        return True

    def retire(self,copy,reason):
        self.permit("ADMIN")
        state=self.one("SELECT status FROM book_copies WHERE id=?",copy,lock=True)["status"]
        need(reason.strip() and state not in ("BORROWED","RETIRED"),"cannot retire")
        self.run("UPDATE book_copies SET status='RETIRED' WHERE id=?",copy)
        self.audit("RETIRE",copy,reason)

    def assess(self,item,kind,amount,reason,report=None):
        self.permit("STAFF","ADMIN")
        need(kind in ("DAMAGE","LOST_BOOK"), "overdue fees are assessed only on closing an item")
        return self._record_fine(item,kind,amount,reason,report)

    def _record_fine(self,item,kind,amount,reason,report=None):
        need(type(amount) is int and amount>0 and reason.strip(),"invalid assessment")
        key=new_id()
        self.run("INSERT INTO fines(id,loan_item_id,damage_report_id,kind,reason,original_vnd) VALUES(?,?,?,?,?,?)",
                 key,item,report,kind,reason,amount)
        self.audit("ASSESS",key,reason)
        return key

    def balance(self,key):
        self.one("SELECT id FROM fines WHERE id=?",key,lock=True)
        return self.one("SELECT * FROM v_fine_balance WHERE id=?",key)

    def waive(self,key,amount,reason):
        self.permit("ADMIN","STAFF")
        available=self.balance(key)["outstanding_vnd"]
        need(type(amount) is int and 0<amount<=available and reason.strip(),"invalid waiver")
        self.run("UPDATE fines SET waived_vnd=waived_vnd+? WHERE id=?",amount,key)
        self.audit("WAIVE",key,f"{amount} VND: {reason}")

    def initiate(self,payment,key,amount):
        balance=self.balance(key)
        self.borrower(balance["borrower_id"])
        previous=self.run("SELECT * FROM fine_payments WHERE id=?",payment,lock=True).fetchone()
        if previous:
            need((previous["fine_id"],previous["amount_vnd"],previous["initiated_by"])==(key,amount,self.actor),
                 "payment ID reused for different intent")
            return payment
        need(type(amount) is int and 0<amount<=balance["outstanding_vnd"],"invalid payment amount")
        self.run("""INSERT INTO fine_payments(id,fine_id,amount_vnd,mode,state,initiated_by)
                 VALUES(?,?,?,'SIMULATED','PENDING',?)""",payment,key,amount,self.actor)
        self.audit("INITIATE_PAYMENT",payment)
        return payment

    def confirm(self,payment):
        self.permit("STAFF","ADMIN")
        key=self.one("SELECT fine_id FROM fine_payments WHERE id=?",payment)["fine_id"]
        balance=self.balance(key)
        p=self.one("SELECT * FROM fine_payments WHERE id=?",payment,lock=True)
        if p["state"]=="SUCCESS":
            return False
        need(p["state"]=="PENDING" and p["amount_vnd"]<=balance["outstanding_vnd"],"cannot confirm")
        self.run("""UPDATE fine_payments SET state='SUCCESS',confirmed_by=?,confirmed_at=CURRENT_TIMESTAMP
                 WHERE id=?""",self.actor,payment)
        self.audit("CONFIRM_SIMULATED",payment)
        return True


@contextmanager
def session(db,actor,demo_day=None):
    if isinstance(db,sqlite3.Connection):
        db.execute("BEGIN IMMEDIATE")
    else:
        with db.cursor() as cur:
            cur.execute("SET TRANSACTION ISOLATION LEVEL READ COMMITTED")
        db.begin()
    try:
        # Date injection is exclusively for the offline SQLite demo.
        if demo_day is not None and not isinstance(db,sqlite3.Connection):
            raise ValueError("Demo Clock only available on the offline adapter")
        yield Operations(db, actor, demo_day)
        db.commit()
    except BaseException:
        db.rollback()
        raise
