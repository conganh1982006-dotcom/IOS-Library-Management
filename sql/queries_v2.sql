USE library_management_v21;

-- Supply the title/reader you are inspecting on the reference DB.
SET @book = 'AST0001', @reader = 'borrower-1';
SELECT book_id, copies, available, damaged FROM v_inventory ORDER BY book_id;
SELECT COALESCE(SUM(damaged),0) AS damaged_copies FROM v_inventory;
SELECT c.id, c.status, d.id AS report_id, d.batch_id, d.reason, d.state, d.resolution,
       d.reported_at, d.reported_by, d.resolved_at, d.resolved_by
FROM book_copies c JOIN damage_reports d ON d.copy_id=c.id
WHERE c.book_id=@book ORDER BY c.id,d.reported_at,d.id;

SELECT t.id AS ticket, i.id AS loan_item, i.copy_id, i.due_on, i.renewals,
       GREATEST(0,DATEDIFF(DATE(UTC_TIMESTAMP() + INTERVAL 7 HOUR),i.due_on)) AS days_overdue
FROM loan_tickets t JOIN loan_items i ON i.ticket_id=t.id
WHERE t.borrower_id=@reader AND i.state='ACTIVE' ORDER BY i.due_on,i.id;
SELECT b.*, f.kind, f.reason FROM v_fine_balance b JOIN fines f ON f.id=b.id
WHERE b.borrower_id=@reader;
SELECT COALESCE(SUM(outstanding_vnd),0) AS debt_vnd FROM v_fine_balance WHERE borrower_id=@reader;
SELECT p.* FROM fine_payments p JOIN v_fine_balance b ON b.id=p.fine_id
WHERE b.borrower_id=@reader ORDER BY p.created_at,p.id;
SELECT t.id, COUNT(*) AS items, SUM(CASE WHEN i.state='ACTIVE' THEN 1 ELSE 0 END) AS still_out
FROM loan_tickets t JOIN loan_items i ON i.ticket_id=t.id
WHERE t.borrower_id=@reader GROUP BY t.id;
-- Atomic multi-copy checkout, partial return, payment confirmation and waiver examples:
-- scripts/relational_service.py implements these with bound SQL and rollback on exceptions.

-- Two balances from one consistent read. Local calendar day is explicit, independent of session TZ.
SET @as_of = DATE(UTC_TIMESTAMP() + INTERVAL 7 HOUR);
SELECT @as_of AS as_of,
    (SELECT COALESCE(SUM(outstanding_vnd),0) FROM v_fine_balance WHERE borrower_id=@reader) AS outstanding_vnd,
    (SELECT COALESCE(SUM(
        LEAST(DATEDIFF(@as_of,i.due_on),t.tier_days)*t.rate_first
        + GREATEST(DATEDIFF(@as_of,i.due_on)-t.tier_days,0)*t.rate_next),0)
     FROM loan_items i JOIN loan_tickets t ON t.id=i.ticket_id
     WHERE t.borrower_id=@reader AND i.state='ACTIVE' AND i.due_on<@as_of) AS estimated_overdue_vnd;
