-- ============================================================================
-- CardDemo  Authorization extension  ->  IBM i (DB2 for i)
-- Source : app/app-authorization-ims-db2-mq/{cpy,ddl,ims}
--
-- The z/OS original mixes three data stores:
--   IMS HIDAM  DBPAUTP0 : hierarchical pending-authorization DB
--                         root  = PAUTSUM (summary, CIPAUSMY)
--                         child = PAUTDTL (detail,  CIPAUDTY)
--   DB2        AUTHFRDS  : relational fraud-analytics table
--   VSAM       CARDXREF/ACCTDAT/CUSTDAT : reused from the core schema
--
-- IMS -> DB2 for i mapping rule
--   The IMS parent/child hierarchy (summary 1 : N detail) becomes two DB2
--   tables joined by the root key PA_ACCT_ID. DL/I navigation translates as:
--       GU  SEGMENT(PAUTSUM0)            -> SELECT ... FROM PAUTSUM WHERE acct
--       ISRT/REPL summary               -> INSERT / UPDATE PAUTSUM
--       GU/GN/ISRT detail under parent  -> SELECT/INSERT PAUTDTL WHERE acct
--   COMP-3 (packed) -> DECIMAL, COMP (binary halfword) -> SMALLINT.
-- ============================================================================

SET CURRENT SCHEMA = CARDDEMO;

-- ---------------------------------------------------------------------------
-- PAUTSUM : Pending Authorization SUMMARY  (IMS root segment, CIPAUSMY)
--           1 row per account. PA-ACCOUNT-STATUS OCCURS 5 X(2) -> CHAR(10).
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.PAUTSUM (
    PA_ACCT_ID              DECIMAL(11,0)  NOT NULL,
    PA_CUST_ID              DECIMAL(9,0)   NOT NULL DEFAULT 0,
    PA_AUTH_STATUS          CHAR(1)        NOT NULL DEFAULT '',
    PA_ACCOUNT_STATUS       CHAR(10)       NOT NULL DEFAULT '',
    PA_CREDIT_LIMIT         DECIMAL(11,2)  NOT NULL DEFAULT 0,
    PA_CASH_LIMIT           DECIMAL(11,2)  NOT NULL DEFAULT 0,
    PA_CREDIT_BALANCE       DECIMAL(11,2)  NOT NULL DEFAULT 0,
    PA_CASH_BALANCE         DECIMAL(11,2)  NOT NULL DEFAULT 0,
    PA_APPROVED_AUTH_CNT    SMALLINT       NOT NULL DEFAULT 0,
    PA_DECLINED_AUTH_CNT    SMALLINT       NOT NULL DEFAULT 0,
    PA_APPROVED_AUTH_AMT    DECIMAL(11,2)  NOT NULL DEFAULT 0,
    PA_DECLINED_AUTH_AMT    DECIMAL(11,2)  NOT NULL DEFAULT 0,
    PA_SUM_FILLER           CHAR(34)       NOT NULL DEFAULT '',
    PRIMARY KEY (PA_ACCT_ID)
)   RCDFMT PAUTSUMR;

-- ---------------------------------------------------------------------------
-- PAUTDTL : Pending Authorization DETAILS  (IMS child segment, CIPAUDTY)
--           N rows per account, keyed within parent by auth date+time.
--           PA-AUTH-RESP-CODE 88 PA-AUTH-APPROVED '00'
--           PA-MATCH-STATUS   P/D/E/M ; PA-AUTH-FRAUD F/R
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.PAUTDTL (
    PA_ACCT_ID              DECIMAL(11,0)  NOT NULL,      -- FK -> PAUTSUM
    PA_AUTH_DATE_9C         DECIMAL(5,0)   NOT NULL,      -- key part 1
    PA_AUTH_TIME_9C         DECIMAL(9,0)   NOT NULL,      -- key part 2
    PA_AUTH_ORIG_DATE       CHAR(6)        NOT NULL DEFAULT '',
    PA_AUTH_ORIG_TIME       CHAR(6)        NOT NULL DEFAULT '',
    PA_CARD_NUM             CHAR(16)       NOT NULL DEFAULT '',
    PA_AUTH_TYPE            CHAR(4)        NOT NULL DEFAULT '',
    PA_CARD_EXPIRY_DATE     CHAR(4)        NOT NULL DEFAULT '',
    PA_MESSAGE_TYPE         CHAR(6)        NOT NULL DEFAULT '',
    PA_MESSAGE_SOURCE       CHAR(6)        NOT NULL DEFAULT '',
    PA_AUTH_ID_CODE         CHAR(6)        NOT NULL DEFAULT '',
    PA_AUTH_RESP_CODE       CHAR(2)        NOT NULL DEFAULT '',
    PA_AUTH_RESP_REASON     CHAR(4)        NOT NULL DEFAULT '',
    PA_PROCESSING_CODE      DECIMAL(6,0)   NOT NULL DEFAULT 0,
    PA_TRANSACTION_AMT      DECIMAL(12,2)  NOT NULL DEFAULT 0,
    PA_APPROVED_AMT         DECIMAL(12,2)  NOT NULL DEFAULT 0,
    PA_MERCHANT_CAT_CODE    CHAR(4)        NOT NULL DEFAULT '',
    PA_ACQR_COUNTRY_CODE    CHAR(3)        NOT NULL DEFAULT '',
    PA_POS_ENTRY_MODE       DECIMAL(2,0)   NOT NULL DEFAULT 0,
    PA_MERCHANT_ID          CHAR(15)       NOT NULL DEFAULT '',
    PA_MERCHANT_NAME        CHAR(22)       NOT NULL DEFAULT '',
    PA_MERCHANT_CITY        CHAR(13)       NOT NULL DEFAULT '',
    PA_MERCHANT_STATE       CHAR(2)        NOT NULL DEFAULT '',
    PA_MERCHANT_ZIP         CHAR(9)        NOT NULL DEFAULT '',
    PA_TRANSACTION_ID       CHAR(15)       NOT NULL DEFAULT '',
    PA_MATCH_STATUS         CHAR(1)        NOT NULL DEFAULT '',
    PA_AUTH_FRAUD           CHAR(1)        NOT NULL DEFAULT '',
    PA_FRAUD_RPT_DATE       CHAR(8)        NOT NULL DEFAULT '',
    PA_DTL_FILLER           CHAR(17)       NOT NULL DEFAULT '',
    PRIMARY KEY (PA_ACCT_ID, PA_AUTH_DATE_9C, PA_AUTH_TIME_9C),
    CONSTRAINT PAUTDTL_FK FOREIGN KEY (PA_ACCT_ID)
        REFERENCES CARDDEMO.PAUTSUM (PA_ACCT_ID)
)   RCDFMT PAUTDTLR;

-- ---------------------------------------------------------------------------
-- AUTHFRDS : Fraud analytics  (was DB2 on z/OS already; ddl/AUTHFRDS.ddl)
--            z/OS tablespace clauses (IN db.ts / STOGROUP / COPY YES) dropped;
--            otherwise faithful to the original column definitions.
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.AUTHFRDS (
    CARD_NUM                CHAR(16)       NOT NULL,
    AUTH_TS                 TIMESTAMP      NOT NULL,
    AUTH_TYPE               CHAR(4),
    CARD_EXPIRY_DATE        CHAR(4),
    MESSAGE_TYPE            CHAR(6),
    MESSAGE_SOURCE          CHAR(6),
    AUTH_ID_CODE            CHAR(6),
    AUTH_RESP_CODE          CHAR(2),
    AUTH_RESP_REASON        CHAR(4),
    PROCESSING_CODE         CHAR(6),
    TRANSACTION_AMT         DECIMAL(12,2),
    APPROVED_AMT            DECIMAL(12,2),
    MERCHANT_CATAGORY_CODE  CHAR(4),
    ACQR_COUNTRY_CODE       CHAR(3),
    POS_ENTRY_MODE          SMALLINT,
    MERCHANT_ID             CHAR(15),
    MERCHANT_NAME           VARCHAR(22),
    MERCHANT_CITY           CHAR(13),
    MERCHANT_STATE          CHAR(2),
    MERCHANT_ZIP            CHAR(9),
    TRANSACTION_ID          CHAR(15),
    MATCH_STATUS            CHAR(1),
    AUTH_FRAUD              CHAR(1),
    FRAUD_RPT_DATE          DATE,
    ACCT_ID                 DECIMAL(11,0),
    CUST_ID                 DECIMAL(9,0),
    PRIMARY KEY (CARD_NUM, AUTH_TS)
)   RCDFMT AUTHFRDR;

CREATE UNIQUE INDEX CARDDEMO.XAUTHFRD
    ON CARDDEMO.AUTHFRDS (CARD_NUM ASC, AUTH_TS DESC);

-- ============================================================================
-- Authorization data model complete: PAUTSUM + PAUTDTL replace IMS DBPAUTP0,
-- AUTHFRDS + XAUTHFRD reproduce the DB2 fraud store. Combined with the core
-- 11 tables, the full CardDemo + Authorization data model is now on DB2 for i.
-- ============================================================================
