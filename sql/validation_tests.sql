-- Fresh, disposable V2.1 schema after seed_v2.sql. One session, stop on first error.
USE library_management_v21;
CREATE TEMPORARY TABLE v21_assert (label VARCHAR(64) NOT NULL, ok INT NOT NULL CHECK (ok=1));
START TRANSACTION;
INSERT INTO v21_assert SELECT 'seed: 80 available', SUM(available)=80 FROM v_inventory;
INSERT INTO v21_assert SELECT 'seed: five titles', COUNT(*)=5 FROM books;
INSERT INTO v21_assert SELECT 'no negative debt', COUNT(*)=0 FROM v_fine_balance WHERE outstanding_vnd<0;
INSERT INTO users(uid,role,display_name) VALUES ('validation-staff','STAFF','SQL test');
INSERT INTO loan_tickets(id,borrower_id,issued_by,issued_on,loan_days,renewal_days,tier_days,rate_first,rate_next)
SELECT 'validation-ticket','borrower-1','validation-staff','2026-01-01',loan_days,renewal_days,tier_days,rate_first,rate_next
FROM library_settings WHERE id='default';
SELECT id,status FROM book_copies WHERE id='AST0001-001' FOR UPDATE;
UPDATE book_copies SET status='BORROWED' WHERE id='AST0001-001' AND status='AVAILABLE';
INSERT INTO v21_assert VALUES ('checkout changed one copy',ROW_COUNT()=1);
INSERT INTO loan_items(id,ticket_id,copy_id,original_due_date,due_on,state)
VALUES ('validation-item','validation-ticket','AST0001-001','2026-01-15','2026-01-15','ACTIVE');
UPDATE loan_items SET original_due_date='2026-01-14' WHERE id='validation-item';
INSERT INTO v21_assert SELECT 'original due retained',original_due_date='2026-01-15'
FROM loan_items WHERE id='validation-item';
INSERT INTO audit_logs(id,actor_uid,action,target_id)
VALUES ('validation-event','validation-staff','CHECKOUT','validation-ticket');
INSERT INTO v21_assert SELECT 'generated active key',active_copy=copy_id FROM loan_items WHERE id='validation-item';
INSERT INTO v21_assert SELECT 'one item in circulation',SUM(available)=79 FROM v_inventory;
INSERT INTO fines(id,loan_item_id,kind,reason,original_vnd)
VALUES ('validation-fine','validation-item','DAMAGE','Synthetic assessment',10000);
INSERT INTO fine_payments(id,fine_id,amount_vnd,mode,state,initiated_by,confirmed_by,confirmed_at)
VALUES ('validation-payment','validation-fine',4000,'SIMULATED','SUCCESS','validation-staff','validation-staff',CURRENT_TIMESTAMP);
INSERT INTO v21_assert SELECT 'partial balance',outstanding_vnd=6000 FROM v_fine_balance WHERE id='validation-fine';
SELECT label,'PASS' AS result FROM v21_assert;
ROLLBACK;
INSERT INTO v21_assert SELECT 'rollback restored stock',SUM(available)=80 FROM v_inventory;
INSERT INTO v21_assert SELECT 'rollback removed loan',COUNT(*)=0 FROM loan_tickets WHERE id='validation-ticket';
SELECT label,'PASS' AS result FROM v21_assert;
DROP TEMPORARY TABLE v21_assert;
