"""Native-only BR-09 check. A local disposable MySQL 8.0.16+ schema, never Firebase."""
import argparse
from datetime import timedelta
from getpass import getpass
from pathlib import Path
import sys
from uuid import uuid4

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"scripts"))
from relational_service import Conflict, Operations


def main():
    import pymysql
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--user",required=True)
    parser.add_argument("--port",default=3306,type=int)
    args=parser.parse_args()
    db=pymysql.connect(host="127.0.0.1",port=args.port,user=args.user,password=getpass(),
        database="library_management_v21",cursorclass=pymysql.cursors.DictCursor,autocommit=False)
    try:
        with db.cursor() as cur:
            cur.execute("SELECT VERSION() AS version")
            version=cur.fetchone()["version"]
            if not version.startswith("8.") or "maria" in version.lower():
                raise RuntimeError("MySQL 8 required")
            uid="native-"+uuid4().hex
            cur.execute("INSERT INTO users(uid,role,display_name) VALUES(%s,'STAFF','Native fixture')",(uid,))
        # One transaction, wholly rolled back. Fixture represents checkout 20 days ago.
        op=Operations(db,uid,None)
        today=op.today
        issued=(today-timedelta(days=20)).isoformat()
        due=(today-timedelta(days=6)).isoformat()
        ticket,item = uuid4().hex,uuid4().hex
        cur=op.run("UPDATE book_copies SET status='BORROWED' WHERE id='AST0001-001' AND status='AVAILABLE'")
        if cur.rowcount != 1:
            raise RuntimeError("Expected freshly seeded reference database")
        op.run("""INSERT INTO loan_tickets(id,borrower_id,issued_by,issued_on,loan_days,renewal_days,
               tier_days,rate_first,rate_next) VALUES(?,'borrower-1',?,?,14,7,10,1000,2000)""",ticket,uid,issued)
        op.run("""INSERT INTO loan_items(id,ticket_id,copy_id,original_due_date,due_on,state)
               VALUES(?,?,'AST0001-001',?,?,'ACTIVE')""",item,ticket,due,due)
        try:
            op.renew(item,due,"late-native")
        except Conflict as e:
            assert "overdue" in str(e)
        else:
            raise AssertionError("overdue renewal succeeded")
        assert op.financial_summary("borrower-1")["estimatedOverdueVnd"]==6000
        op.close_item(item)
        summary=op.financial_summary("borrower-1")
        assert (summary["outstandingVnd"],summary["estimatedOverdueVnd"])==(6000,0)
        print("PASS MySQL",version,"BR-09 and estimate → recorded debt")
    finally:
        db.rollback()
        db.close()


if __name__=="__main__":
    main()
