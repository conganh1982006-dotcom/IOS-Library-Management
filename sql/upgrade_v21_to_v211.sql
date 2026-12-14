-- Optional one-time upgrade on a quiet, backed-up V2.1 reference DB only.
-- Run with mysql in batch mode, without --force. DDL commits implicitly.
-- The clean installation path is schema_v2.sql; these paths are mutually exclusive.
USE library_management_v21;
CREATE TEMPORARY TABLE v211_preflight(ok INT NOT NULL CHECK(ok=1));
INSERT INTO v211_preflight SELECT COUNT(*)=0 FROM information_schema.columns
 WHERE table_schema=DATABASE() AND table_name='loan_items' AND column_name='original_due_date';
INSERT INTO v211_preflight SELECT COUNT(*)=0 FROM loan_items i JOIN loan_tickets t ON t.id=i.ticket_id
 WHERE DATE_ADD(t.issued_on,INTERVAL t.loan_days DAY)>i.due_on;
INSERT INTO v211_preflight SELECT COUNT(*)=0 FROM (
 SELECT loan_item_id FROM fines WHERE kind='OVERDUE' GROUP BY loan_item_id HAVING COUNT(*)>1
) duplicate_overdue;
ALTER TABLE authors ADD COLUMN nationality VARCHAR(100), ADD COLUMN portrait_url TEXT;
ALTER TABLE books ADD COLUMN publication_year INT CHECK(publication_year BETWEEN 1 AND 9999),
 ADD COLUMN edition VARCHAR(160);
ALTER TABLE book_copies ADD COLUMN shelf_location VARCHAR(120), ADD COLUMN barcode VARCHAR(128) UNIQUE;
ALTER TABLE damage_reports ADD COLUMN damage_type VARCHAR(80), ADD COLUMN severity VARCHAR(40),
 ADD COLUMN repair_cost BIGINT CHECK(repair_cost>=0);
ALTER TABLE borrow_requests ADD COLUMN handled_at TIMESTAMP NULL DEFAULT NULL,
 ADD COLUMN rejection_reason VARCHAR(500), ADD CHECK(rejection_reason IS NULL OR status='REJECTED');
ALTER TABLE loan_items ADD COLUMN original_due_date DATE;
UPDATE loan_items i JOIN loan_tickets t ON t.id=i.ticket_id
 SET i.original_due_date=DATE_ADD(t.issued_on,INTERVAL t.loan_days DAY);
ALTER TABLE loan_items MODIFY COLUMN original_due_date DATE NOT NULL, ADD CHECK(due_on>=original_due_date);
ALTER TABLE fines ADD COLUMN overdue_item VARCHAR(64) GENERATED ALWAYS AS
 (CASE WHEN kind='OVERDUE' THEN loan_item_id ELSE NULL END) STORED UNIQUE;
CREATE TRIGGER preserve_original_due BEFORE UPDATE ON loan_items
FOR EACH ROW SET NEW.original_due_date = OLD.original_due_date;
-- Retain and review historic renewals, especially late processing. Do not adjust debt on inference alone.
SELECT i.id,i.original_due_date,i.due_on,i.renewals,i.returned_on,l.created_at,l.detail
FROM loan_items i LEFT JOIN audit_logs l ON l.action='RENEW' AND l.target_id=i.id
WHERE i.renewals>0 ORDER BY i.id,l.created_at;
