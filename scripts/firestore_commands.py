"""Trusted service examples, using google-cloud-firestore. No network calls on import.
Caller authenticates a Firebase ID token and passes its VERIFIED uid here.
Do not expose these functions directly with a client-selected actor. All reads precede all writes.
"""
from collections import Counter
from datetime import datetime, timedelta
import re
import hashlib
import json
from loan_policy import calendar_day, renewed_due
from zoneinfo import ZoneInfo


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def key(value):
    require(isinstance(value,str) and re.fullmatch(r"[A-Za-z0-9_-]{1,96}",value),"invalid document key")
    return value


def load(tx,ref):
    snap=ref.get(transaction=tx)
    require(snap.exists,"missing "+ref.path)
    return snap.to_dict()


def staff(tx,db,uid):
    require(isinstance(uid,str) and uid and "/" not in uid,"invalid actor")
    actor=load(tx,db.collection("users").document(uid))
    if actor.get("active") is not True or actor.get("role") not in ("STAFF","ADMIN"):
        raise PermissionError("active staff required")


def checkout(db, uid, borrower, scanned, ticket_id, request_id=None):
    from google.cloud import firestore
    borrower,ticket_id=key(borrower),key(ticket_id)
    if request_id is not None:
        key(request_id)
    require(isinstance(scanned,(list,tuple)) and scanned and len(set(scanned))==len(scanned),"invalid scans")
    ids=sorted(key(s) for s in scanned)
    # A technical bound keeps this atomic command below backend write/request limits.
    require(len(ids)<=100,"checkout command exceeds transaction budget")
    ticket=db.collection("loanTickets").document(ticket_id)
    copies=db.collection("copies")
    now=datetime.now(ZoneInfo("Asia/Ho_Chi_Minh")).date()

    @firestore.transactional
    def work(tx):
        staff(tx,db,uid)
        existing=ticket.get(transaction=tx)
        if existing.exists:
            data=existing.to_dict()
            require((data["borrowerId"],data["issuedBy"],data["requestId"],data["copyIds"])==
                    (borrower,uid,request_id,ids),"conflicting ticket ID")
            return ticket_id
        require(load(tx,db.collection("borrowers").document(borrower))["active"] is True,"inactive borrower")
        policy=load(tx,db.collection("settings").document("default"))
        snapshot={k:policy[k] for k in ("loanDays","renewalDays","tierDays","rateFirst","rateNext")}
        due=(now+timedelta(days=snapshot["loanDays"])).isoformat()
        title_counts=Counter()
        rows=[]
        for copy_id in ids:
            ref=copies.document(copy_id)
            data=load(tx,ref)
            require(data["status"]=="AVAILABLE" and data["activeLoanItemId"] is None and data["openIssues"]==0,
                    "copy unavailable: "+copy_id)
            title_counts[data["bookId"]]+=1
            rows.append((ref,data["bookId"]))
        titles={}
        for title,qty in title_counts.items():
            ref=db.collection("books").document(title)
            data=load(tx,ref)
            require(data["active"] is True and data["availableCount"]>=qty,"title unavailable")
            titles[title]=(ref,data["availableCount"]-qty)
        if request_id:
            req=db.collection("borrowRequests").document(request_id)
            data=load(tx,req)
            require(data["borrowerId"]==borrower and data["status"]=="APPROVED" and
                    data["items"]==dict(title_counts) and data.get("ticketId") is None,"request changed")
        tx.create(ticket,dict(borrowerId=borrower,issuedBy=uid,requestId=request_id,copyIds=ids,
            issuedOn=now.isoformat(),createdAt=firestore.SERVER_TIMESTAMP,policy=snapshot))
        for copy_ref,title in rows:
            item=db.collection("loanItems").document()
            tx.create(item,dict(ticketId=ticket_id,borrowerId=borrower,copyId=copy_ref.id,bookId=title,
                  originalDueDate=due,dueOn=due,state="ACTIVE",returnedOn=None,closedBy=None,renewals=0))
            tx.update(copy_ref,dict(status="BORROWED",activeLoanItemId=item.id))
        for ref,count in titles.values():
            tx.update(ref,{"availableCount":count})
        if request_id:
            tx.update(req,dict(status="FULFILLED",ticketId=ticket_id))
        tx.create(db.collection("auditLogs").document(),dict(action="CHECKOUT",actorUid=uid,
                  targetId=ticket_id,createdAt=firestore.SERVER_TIMESTAMP))
        return ticket_id

    return work(db.transaction())


def confirm_simulated(db,uid,payment_id):
    from google.cloud import firestore
    ref=db.collection("finePayments").document(key(payment_id))

    @firestore.transactional
    def work(tx):
        staff(tx,db,uid)
        p=load(tx,ref)
        require(p["mode"]=="SIMULATED","unsupported payment channel")
        if p["state"]=="SUCCESS":
            return False
        require(p["state"]=="PENDING","payment closed")
        fine_ref=db.collection("fines").document(key(p["fineId"]))
        fine=load(tx,fine_ref)
        balance=fine["originalVnd"]-fine["waivedVnd"]-fine["paidVnd"]
        amount=p["amountVnd"]
        require(fine["borrowerId"]==p["borrowerId"] and type(amount) is int and 0<amount<=balance,
                "invalid balance or ownership")
        tx.update(fine_ref,{"paidVnd":fine["paidVnd"]+amount})
        tx.update(ref,dict(state="SUCCESS",confirmedBy=uid,confirmedAt=firestore.SERVER_TIMESTAMP))
        tx.create(db.collection("auditLogs").document(),dict(actorUid=uid,action="CONFIRM_SIMULATED",
                  targetId=payment_id,createdAt=firestore.SERVER_TIMESTAMP))
        return True

    return work(db.transaction())

def renew(db, uid, item_id, expected_due, command_id):
    """Reference command in the existing trusted adapter; no deployment or new endpoint."""
    from google.cloud import firestore
    item_ref = db.collection("loanItems").document(key(item_id))
    expected = calendar_day(expected_due).isoformat()
    require(isinstance(command_id,str) and 0 < len(command_id) <= 128, "invalid command ID")
    receipt_id = hashlib.sha256(json.dumps([uid,command_id]).encode()).hexdigest()
    receipt = db.collection("auditLogs").document(receipt_id)

    @firestore.transactional
    def work(tx):
        staff(tx,db,uid)
        prior = receipt.get(transaction=tx)
        if prior.exists:
            event = prior.to_dict()
            require((event.get("action"),event.get("targetId"),event.get("before")) ==
                    ("RENEW",item_id,expected), "command ID reused with different intent")
            return event["after"]
        item = load(tx,item_ref)
        require(item["state"]=="ACTIVE", "loan closed")
        ticket = load(tx,db.collection("loanTickets").document(key(item["ticketId"])))
        copy = load(tx,db.collection("copies").document(key(item["copyId"])))
        require(copy["status"]=="BORROWED" and copy["activeLoanItemId"]==item_id and
                item["borrowerId"]==ticket["borrowerId"], "inconsistent active loan")
        # The clock is read again if the transaction is retried across midnight.
        day = datetime.now(ZoneInfo("Asia/Ho_Chi_Minh")).date()
        due = renewed_due(ticket["issuedOn"],item["dueOn"],expected,day,ticket["policy"]["renewalDays"])
        updates = {"dueOn":due, "renewals":item["renewals"]+1}
        if "originalDueDate" not in item:
            # Pre-correction ticket snapshot is immutable and contains its initial loan term.
            original = calendar_day(ticket["issuedOn"]) + timedelta(days=ticket["policy"]["loanDays"])
            require(original <= calendar_day(item["dueOn"]), "original date needs reconciliation")
            updates["originalDueDate"] = original.isoformat()
        tx.update(item_ref,updates)
        tx.create(receipt,dict(action="RENEW",actorUid=uid,targetId=item_id,before=expected,
                  after=due,businessDay=day.isoformat(),createdAt=firestore.SERVER_TIMESTAMP))
        return due

    return work(db.transaction())
