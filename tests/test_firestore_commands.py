"""Run only with a loopback Firestore emulator and google-cloud-firestore installed."""
import os
import unittest
from uuid import uuid4

from test_foundation import ROOT
from firestore_commands import checkout, confirm_simulated, renew
from validate_data import read_seed


@unittest.skipUnless(os.environ.get("LMS_RUN_V211_REFERENCE")=="1" and os.environ.get("FIRESTORE_EMULATOR_HOST")=="127.0.0.1:8080","historical server-SDK fixture; excluded from direct-client acceptance")
class FirestoreCommands(unittest.TestCase):
    def test_checkout_and_payment_replay(self):
        from google.cloud import firestore
        from google.auth.credentials import AnonymousCredentials
        db=firestore.Client(project="demo-v211-reference",credentials=AnonymousCredentials())
        uid,borrower,book,copy,ticket,req,fine,pay=[uuid4().hex for _ in range(8)]
        seed=read_seed(ROOT/"firebase/seed_data.json")["documents"]
        fixtures={"users/"+uid:dict(active=True,role="STAFF"),"borrowers/"+borrower:dict(active=True),
                  "books/"+book:dict(active=True,availableCount=1),
                  "copies/"+copy:{**seed["copies/AST0001-001"],"bookId":book},
                  "settings/default":seed["settings/default"],
                  "borrowRequests/"+req:dict(status="APPROVED",borrowerId=borrower,items={book:1}),
                  "fines/"+fine:dict(borrowerId=borrower,originalVnd=5000,waivedVnd=0,paidVnd=0),
                  "finePayments/"+pay:dict(fineId=fine,borrowerId=borrower,state="PENDING",mode="SIMULATED",amountVnd=5000)}
        batch=db.batch()
        for path,data in fixtures.items():
            batch.set(db.document(path),data)
        batch.commit()
        for _ in range(2):
            self.assertEqual(checkout(db,uid,borrower,[copy],ticket,req),ticket)
        self.assertEqual(db.document("books/"+book).get().to_dict()["availableCount"],0)
        self.assertEqual(db.document("borrowRequests/"+req).get().to_dict()["status"],"FULFILLED")
        from datetime import date, timedelta
        item_id = db.document("copies/"+copy).get().to_dict()["activeLoanItemId"]
        item_ref = db.document("loanItems/"+item_id)
        initial = item_ref.get().to_dict()["dueOn"]
        expected = (date.fromisoformat(initial) + timedelta(days=7)).isoformat()
        for _ in range(2):
            self.assertEqual(renew(db,uid,item_id,initial,"same-"+item_id),expected)
        item = item_ref.get().to_dict()
        self.assertEqual((item["renewals"],item["originalDueDate"]),(1,initial))
        with self.assertRaises(ValueError):
            renew(db,uid,item_id,initial,"other-"+item_id)
        # Separate historical fixture, so the emulator test never needs a client-controlled clock.
        past_ticket,past_item,past_copy = uuid4().hex,uuid4().hex,uuid4().hex
        db.document("copies/"+past_copy).set({"status":"BORROWED","activeLoanItemId":past_item})
        db.document("loanTickets/"+past_ticket).set({"borrowerId":borrower,"issuedOn":"2026-01-01","policy":{"renewalDays":7}})
        db.document("loanItems/"+past_item).set({"state":"ACTIVE","ticketId":past_ticket,"copyId":past_copy,"borrowerId":borrower,
            "originalDueDate":"2026-01-15","dueOn":"2026-01-15","renewals":0})
        with self.assertRaisesRegex(ValueError,"overdue"):
            renew(db,uid,past_item,"2026-01-15","late-"+past_item)
        self.assertEqual(db.document("loanItems/"+past_item).get().to_dict()["dueOn"],"2026-01-15")
        self.assertTrue(confirm_simulated(db,uid,pay))
        self.assertFalse(confirm_simulated(db,uid,pay))
        self.assertEqual(db.document("fines/"+fine).get().to_dict()["paidVnd"],5000)
