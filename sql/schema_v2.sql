-- MySQL 8.0.16+ / InnoDB. Run once on a fresh schema. A name collision is an error.
CREATE DATABASE library_management_v21 CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
USE library_management_v21;
SET default_storage_engine = InnoDB;

CREATE TABLE users (
    uid VARCHAR(128) PRIMARY KEY,
    role VARCHAR(12) NOT NULL CHECK (role IN ('BORROWER','STAFF','ADMIN')),
    display_name VARCHAR(255) NOT NULL,
    active SMALLINT NOT NULL DEFAULT 1 CHECK (active IN (0,1))
);
CREATE TABLE borrowers (
    id VARCHAR(64) PRIMARY KEY,
    uid VARCHAR(128) UNIQUE,
    display_name VARCHAR(255) NOT NULL,
    email VARCHAR(254) UNIQUE,
    phone VARCHAR(32),
    active SMALLINT NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
    FOREIGN KEY (uid) REFERENCES users(uid)
);
CREATE TABLE authors (
    id VARCHAR(64) PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    birth_year INT,
    biography TEXT,
    nationality VARCHAR(100),
    portrait_url TEXT,
    active SMALLINT NOT NULL DEFAULT 1 CHECK (active IN (0,1))
);
CREATE TABLE categories (
    id VARCHAR(64) PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    active SMALLINT NOT NULL DEFAULT 1 CHECK (active IN (0,1))
);
CREATE TABLE books (
    id VARCHAR(64) PRIMARY KEY,
    title VARCHAR(255) NOT NULL,
    category_id VARCHAR(64),
    publication_year INT CHECK (publication_year BETWEEN 1 AND 9999),
    edition VARCHAR(160),
    isbn VARCHAR(17) UNIQUE,
    page_count INT CHECK (page_count > 0),
    synopsis TEXT,
    cover_url TEXT,
    publisher VARCHAR(255),
    language_code VARCHAR(35),
    active SMALLINT NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
    FOREIGN KEY (category_id) REFERENCES categories(id)
);
CREATE INDEX ix_books_title ON books(title);
CREATE TABLE book_authors (
    book_id VARCHAR(64) NOT NULL,
    author_id VARCHAR(64) NOT NULL,
    PRIMARY KEY (book_id,author_id),
    FOREIGN KEY (book_id) REFERENCES books(id),
    FOREIGN KEY (author_id) REFERENCES authors(id)
);
CREATE INDEX ix_authors_books ON book_authors(author_id,book_id);
CREATE TABLE book_copies (
    id VARCHAR(96) PRIMARY KEY,
    book_id VARCHAR(64) NOT NULL,
    status VARCHAR(16) NOT NULL CHECK (status IN ('AVAILABLE','BORROWED','DAMAGED','UNDER_REPAIR','LOST','RETIRED')),
    shelf_location VARCHAR(120),
    barcode VARCHAR(128) UNIQUE,
    condition_grade VARCHAR(6) CHECK (condition_grade IN ('NEW','GOOD','FAIR','POOR')),
    FOREIGN KEY (book_id) REFERENCES books(id)
);
CREATE INDEX ix_copy_status ON book_copies(status,book_id);
CREATE INDEX ix_title_status ON book_copies(book_id,status);
CREATE TABLE library_settings (
    id VARCHAR(64) PRIMARY KEY,
    loan_days INT NOT NULL CHECK (loan_days > 0),
    renewal_days INT NOT NULL CHECK (renewal_days > 0),
    tier_days INT NOT NULL CHECK (tier_days > 0),
    rate_first BIGINT NOT NULL CHECK (rate_first >= 0),
    rate_next BIGINT NOT NULL CHECK (rate_next >= 0),
    updated_by VARCHAR(128),
    FOREIGN KEY (updated_by) REFERENCES users(uid)
);
CREATE TABLE borrow_requests (
    id VARCHAR(64) PRIMARY KEY,
    borrower_id VARCHAR(64) NOT NULL,
    created_by VARCHAR(128) NOT NULL,
    handled_by VARCHAR(128),
    handled_at TIMESTAMP NULL DEFAULT NULL,
    rejection_reason VARCHAR(500),
    status VARCHAR(12) NOT NULL CHECK (status IN ('PENDING','APPROVED','FULFILLED','REJECTED','CANCELLED')),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (borrower_id) REFERENCES borrowers(id),
    CHECK (rejection_reason IS NULL OR status='REJECTED'),
    FOREIGN KEY (created_by) REFERENCES users(uid),
    FOREIGN KEY (handled_by) REFERENCES users(uid),
    UNIQUE (id,borrower_id),
    CHECK (status NOT IN ('APPROVED','FULFILLED','REJECTED') OR handled_by IS NOT NULL)
);
CREATE INDEX ix_req_queue ON borrow_requests(status,created_at);
CREATE TABLE borrow_request_items (
    request_id VARCHAR(64) NOT NULL,
    book_id VARCHAR(64) NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (request_id,book_id),
    FOREIGN KEY (request_id) REFERENCES borrow_requests(id),
    FOREIGN KEY (book_id) REFERENCES books(id)
);
CREATE TABLE loan_tickets (
    id VARCHAR(64) PRIMARY KEY,
    request_id VARCHAR(64) UNIQUE,
    borrower_id VARCHAR(64) NOT NULL,
    issued_by VARCHAR(128) NOT NULL,
    issued_on DATE NOT NULL,
    loan_days INT NOT NULL CHECK (loan_days > 0),
    renewal_days INT NOT NULL CHECK (renewal_days > 0),
    tier_days INT NOT NULL CHECK (tier_days > 0),
    rate_first BIGINT NOT NULL CHECK (rate_first >= 0),
    rate_next BIGINT NOT NULL CHECK (rate_next >= 0),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (request_id,borrower_id) REFERENCES borrow_requests(id,borrower_id),
    FOREIGN KEY (borrower_id) REFERENCES borrowers(id),
    FOREIGN KEY (issued_by) REFERENCES users(uid)
);
CREATE TABLE loan_items (
    id VARCHAR(64) PRIMARY KEY,
    ticket_id VARCHAR(64) NOT NULL,
    copy_id VARCHAR(96) NOT NULL,
    original_due_date DATE NOT NULL,
    due_on DATE NOT NULL,
    state VARCHAR(12) NOT NULL CHECK (state IN ('ACTIVE','RETURNED','LOST')),
    returned_on DATE,
    closed_by VARCHAR(128),
    renewals INT NOT NULL DEFAULT 0 CHECK (renewals >= 0),
    active_copy VARCHAR(96) GENERATED ALWAYS AS (CASE WHEN state='ACTIVE' THEN copy_id ELSE NULL END) STORED UNIQUE,
    CHECK (due_on >= original_due_date),
    FOREIGN KEY (ticket_id) REFERENCES loan_tickets(id),
    FOREIGN KEY (copy_id) REFERENCES book_copies(id),
    FOREIGN KEY (closed_by) REFERENCES users(uid),
    UNIQUE (id,copy_id),
    UNIQUE (ticket_id,copy_id),
    CHECK ((state='ACTIVE' AND returned_on IS NULL AND closed_by IS NULL)
        OR (state IN ('RETURNED','LOST') AND returned_on IS NOT NULL AND closed_by IS NOT NULL))
);
CREATE INDEX ix_item_due ON loan_items(state,due_on);
CREATE TABLE damage_reports (
    id VARCHAR(64) PRIMARY KEY,
    batch_id VARCHAR(64) NOT NULL,
    copy_id VARCHAR(96) NOT NULL,
    loan_item_id VARCHAR(64),
    reason VARCHAR(500) NOT NULL CHECK (CHAR_LENGTH(TRIM(reason)) > 0),
    state VARCHAR(12) NOT NULL CHECK (state IN ('OPEN','REPAIRING','RESOLVED')),
    damage_type VARCHAR(80),
    severity VARCHAR(40),
    repair_cost BIGINT CHECK (repair_cost >= 0),
    reported_by VARCHAR(128) NOT NULL,
    reported_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_by VARCHAR(128),
    resolved_at TIMESTAMP NULL DEFAULT NULL,
    resolution VARCHAR(500),
    FOREIGN KEY (copy_id) REFERENCES book_copies(id),
    FOREIGN KEY (loan_item_id,copy_id) REFERENCES loan_items(id,copy_id),
    FOREIGN KEY (reported_by) REFERENCES users(uid),
    FOREIGN KEY (resolved_by) REFERENCES users(uid),
    UNIQUE (id,loan_item_id),
    CHECK ((state='RESOLVED' AND resolved_by IS NOT NULL AND resolved_at IS NOT NULL AND resolution IS NOT NULL)
        OR (state<>'RESOLVED' AND resolved_by IS NULL AND resolved_at IS NULL AND resolution IS NULL))
);
CREATE INDEX ix_damage_copy ON damage_reports(copy_id,state);
CREATE INDEX ix_damage_batch ON damage_reports(batch_id);
CREATE TABLE fines (
    id VARCHAR(64) PRIMARY KEY,
    loan_item_id VARCHAR(64) NOT NULL,
    damage_report_id VARCHAR(64),
    kind VARCHAR(12) NOT NULL CHECK (kind IN ('OVERDUE','DAMAGE','LOST_BOOK')),
    reason VARCHAR(500) NOT NULL,
    original_vnd BIGINT NOT NULL CHECK (original_vnd > 0),
    overdue_item VARCHAR(64) GENERATED ALWAYS AS (CASE WHEN kind='OVERDUE' THEN loan_item_id ELSE NULL END) STORED UNIQUE,
    waived_vnd BIGINT NOT NULL DEFAULT 0 CHECK (waived_vnd >= 0 AND waived_vnd <= original_vnd),
    assessed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (loan_item_id) REFERENCES loan_items(id),
    FOREIGN KEY (damage_report_id,loan_item_id) REFERENCES damage_reports(id,loan_item_id),
    CHECK (damage_report_id IS NULL OR kind='DAMAGE')
);
CREATE TABLE fine_payments (
    id VARCHAR(64) PRIMARY KEY,
    fine_id VARCHAR(64) NOT NULL,
    amount_vnd BIGINT NOT NULL CHECK (amount_vnd > 0),
    mode VARCHAR(12) NOT NULL CHECK (mode='SIMULATED'),
    state VARCHAR(12) NOT NULL CHECK (state IN ('PENDING','SUCCESS','FAILED')),
    initiated_by VARCHAR(128) NOT NULL,
    confirmed_by VARCHAR(128),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    confirmed_at TIMESTAMP NULL DEFAULT NULL,
    FOREIGN KEY (fine_id) REFERENCES fines(id),
    FOREIGN KEY (initiated_by) REFERENCES users(uid),
    FOREIGN KEY (confirmed_by) REFERENCES users(uid),
    CHECK ((state='SUCCESS' AND confirmed_by IS NOT NULL AND confirmed_at IS NOT NULL)
        OR (state<>'SUCCESS' AND confirmed_by IS NULL AND confirmed_at IS NULL))
);
CREATE INDEX ix_payments_fine ON fine_payments(fine_id,state);
CREATE TABLE audit_logs (
    id VARCHAR(64) PRIMARY KEY,
    actor_uid VARCHAR(128) NOT NULL,
    action VARCHAR(48) NOT NULL,
    target_id VARCHAR(128) NOT NULL,
    detail TEXT,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (actor_uid) REFERENCES users(uid)
);
CREATE INDEX ix_audit_time ON audit_logs(created_at);
CREATE VIEW v_inventory AS
SELECT b.id AS book_id, COUNT(c.id) AS copies,
       SUM(CASE WHEN c.status='AVAILABLE' THEN 1 ELSE 0 END) AS available,
       SUM(CASE WHEN c.status IN ('DAMAGED','UNDER_REPAIR') THEN 1 ELSE 0 END) AS damaged
FROM books b LEFT JOIN book_copies c ON c.book_id=b.id GROUP BY b.id;
CREATE VIEW v_fine_balance AS
SELECT f.id, t.borrower_id, f.original_vnd, f.waived_vnd,
       COALESCE(SUM(CASE WHEN p.state='SUCCESS' THEN p.amount_vnd ELSE 0 END),0) AS paid_vnd,
       f.original_vnd-f.waived_vnd-COALESCE(SUM(CASE WHEN p.state='SUCCESS' THEN p.amount_vnd ELSE 0 END),0) AS outstanding_vnd
FROM fines f JOIN loan_items i ON i.id=f.loan_item_id JOIN loan_tickets t ON t.id=i.ticket_id
LEFT JOIN fine_payments p ON p.fine_id=f.id GROUP BY f.id,t.borrower_id,f.original_vnd,f.waived_vnd;

-- Enforce the initial contractual date even for a direct UPDATE by the SQL writer.
CREATE TRIGGER preserve_original_due BEFORE UPDATE ON loan_items
FOR EACH ROW SET NEW.original_due_date = OLD.original_due_date;
