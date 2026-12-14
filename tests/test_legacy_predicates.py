"""V1 SQL predicate reproductions on a disposable SQLite fixture, not the Java GUI."""
import sqlite3
import unittest


class LegacyPredicates(unittest.TestCase):
    def setUp(self):
        self.db=sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.db.executescript("""
          CREATE TABLE books(book_code TEXT UNIQUE,available_quantity INT CHECK(available_quantity BETWEEN 0 AND 3));
          INSERT INTO books VALUES('AST0001',1),('AST0003',1);
          CREATE TABLE damaged_books(issue_id INTEGER PRIMARY KEY,status TEXT);
          INSERT INTO damaged_books VALUES(5,'UNFIXED');
          CREATE TABLE transactions(tns_id INTEGER PRIMARY KEY,borrower_id INT,book_id INT,
              due_date TEXT,status TEXT,total_fee INT DEFAULT 0,return_date TEXT);
          INSERT INTO transactions(tns_id,borrower_id,book_id,due_date,status) VALUES
            (1,4,7,'2026-01-08','BORROWED'),(2,4,7,'2026-01-15','BORROWED');
        """)

    def test_count_code_collision(self):
        n=self.db.execute("SELECT COUNT(*) FROM books WHERE book_code LIKE 'AST%'").fetchone()[0]
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("INSERT INTO books VALUES(?,1)",(f"AST{n+1:04d}",))

    def test_renewal_affects_two_items(self):
        # SQLite date arithmetic replaces only MySQL DATE_ADD.
        cur=self.db.execute("""UPDATE transactions SET due_date=date(due_date,'+7 day')
             WHERE borrower_id=4 AND book_id=7 AND status='BORROWED'""")
        self.assertEqual(cur.rowcount,2)

    def test_repair_increases_twice(self):
        for _ in range(2):
            self.db.execute("UPDATE damaged_books SET status='REPAIRED' WHERE issue_id=5")
            self.db.execute("UPDATE books SET available_quantity=available_quantity+1 WHERE book_code='AST0001'")
        self.assertEqual(self.db.execute("SELECT available_quantity FROM books WHERE book_code='AST0001'").fetchone()[0],3)

    def test_return_does_not_store_fee(self):
        # Unique borrower/book pair in this case, so LIMIT 1 is immaterial.
        self.db.execute("DELETE FROM transactions WHERE tns_id=2")
        self.db.execute("""UPDATE transactions SET status='RETURNED',return_date='2026-02-01'
             WHERE borrower_id=4 AND book_id=7 AND status='BORROWED'""")
        self.assertEqual(self.db.execute("SELECT total_fee FROM transactions").fetchone()[0],0)
