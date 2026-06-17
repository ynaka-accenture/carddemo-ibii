-- ============================================================================
-- CardDemo  ->  IBM i (DB2 for i) schema
-- Source of truth : aws-mainframe-modernization-carddemo / app/cpy/*.cpy
-- Target          : DB2 for i 7.x , SQL DDL (RUNSQLSTM / ACS Run SQL Scripts)
--
-- Fidelity rules used for the z/OS VSAM -> DB2 mapping:
--   PIC 9(n)        -> DECIMAL(n,0)        (zoned numeric key/value)
--   PIC X(n)        -> CHAR(n)             (fixed, blank padded)
--   PIC S9(p)V99    -> DECIMAL(p+2,2)      (signed packed amount)
--   date  PIC X(10) -> CHAR(10)           kept as 'YYYY-MM-DD' string (no DATE
--                                          cast) so byte-for-byte parity with
--                                          the legacy records is preserved.
--   ts    PIC X(26) -> CHAR(26)           kept as the DB2-format TS string.
--   FILLER          -> *_FILLER CHAR(n)   retained on purpose so RECLN and any
--                                          byte-level export/import stays exact.
-- VSAM KSDS RECORD KEY  -> PRIMARY KEY
-- VSAM ALTERNATE INDEX  -> CREATE INDEX
-- ============================================================================

CREATE SCHEMA CARDDEMO;
SET CURRENT SCHEMA = CARDDEMO;

-- ---------------------------------------------------------------------------
-- ACCTDAT  : Account master           (CVACT01Y, RECLN 300, KEY ACCT-ID)
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.ACCTDAT (
    ACCT_ID                 DECIMAL(11,0)  NOT NULL,
    ACCT_ACTIVE_STATUS      CHAR(1)        NOT NULL DEFAULT '',
    ACCT_CURR_BAL           DECIMAL(12,2)  NOT NULL DEFAULT 0,
    ACCT_CREDIT_LIMIT       DECIMAL(12,2)  NOT NULL DEFAULT 0,
    ACCT_CASH_CREDIT_LIMIT  DECIMAL(12,2)  NOT NULL DEFAULT 0,
    ACCT_OPEN_DATE          CHAR(10)       NOT NULL DEFAULT '',
    ACCT_EXPIRAION_DATE     CHAR(10)       NOT NULL DEFAULT '',
    ACCT_REISSUE_DATE       CHAR(10)       NOT NULL DEFAULT '',
    ACCT_CURR_CYC_CREDIT    DECIMAL(12,2)  NOT NULL DEFAULT 0,
    ACCT_CURR_CYC_DEBIT     DECIMAL(12,2)  NOT NULL DEFAULT 0,
    ACCT_ADDR_ZIP           CHAR(10)       NOT NULL DEFAULT '',
    ACCT_GROUP_ID           CHAR(10)       NOT NULL DEFAULT '',
    ACCT_FILLER             CHAR(178)      NOT NULL DEFAULT '',
    PRIMARY KEY (ACCT_ID)
)   RCDFMT ACCTREC;

-- ---------------------------------------------------------------------------
-- CARDDAT  : Card master              (CVACT02Y, RECLN 150, KEY CARD-NUM)
--            VSAM alternate index on CARD-ACCT-ID  -> CARDAIX
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.CARDDAT (
    CARD_NUM                CHAR(16)       NOT NULL,
    CARD_ACCT_ID            DECIMAL(11,0)  NOT NULL DEFAULT 0,
    CARD_CVV_CD             DECIMAL(3,0)   NOT NULL DEFAULT 0,
    CARD_EMBOSSED_NAME      CHAR(50)       NOT NULL DEFAULT '',
    CARD_EXPIRAION_DATE     CHAR(10)       NOT NULL DEFAULT '',
    CARD_ACTIVE_STATUS      CHAR(1)        NOT NULL DEFAULT '',
    CARD_FILLER             CHAR(59)       NOT NULL DEFAULT '',
    PRIMARY KEY (CARD_NUM)
)   RCDFMT CARDREC;

CREATE INDEX CARDDEMO.CARDAIX ON CARDDEMO.CARDDAT (CARD_ACCT_ID);

-- ---------------------------------------------------------------------------
-- CARDXREF : Card / Account / Customer cross-reference
--            (CVACT03Y, RECLN 50, KEY XREF-CARD-NUM)
--            VSAM alternate index on XREF-ACCT-ID  -> CXACAIX
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.CARDXREF (
    XREF_CARD_NUM           CHAR(16)       NOT NULL,
    XREF_CUST_ID            DECIMAL(9,0)   NOT NULL DEFAULT 0,
    XREF_ACCT_ID            DECIMAL(11,0)  NOT NULL DEFAULT 0,
    XREF_FILLER             CHAR(14)       NOT NULL DEFAULT '',
    PRIMARY KEY (XREF_CARD_NUM)
)   RCDFMT XREFREC;

CREATE INDEX CARDDEMO.CXACAIX ON CARDDEMO.CARDXREF (XREF_ACCT_ID);

-- ---------------------------------------------------------------------------
-- CUSTDAT  : Customer master          (CVCUS01Y, RECLN 500, KEY CUST-ID)
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.CUSTDAT (
    CUST_ID                 DECIMAL(9,0)   NOT NULL,
    CUST_FIRST_NAME         CHAR(25)       NOT NULL DEFAULT '',
    CUST_MIDDLE_NAME        CHAR(25)       NOT NULL DEFAULT '',
    CUST_LAST_NAME          CHAR(25)       NOT NULL DEFAULT '',
    CUST_ADDR_LINE_1        CHAR(50)       NOT NULL DEFAULT '',
    CUST_ADDR_LINE_2        CHAR(50)       NOT NULL DEFAULT '',
    CUST_ADDR_LINE_3        CHAR(50)       NOT NULL DEFAULT '',
    CUST_ADDR_STATE_CD      CHAR(2)        NOT NULL DEFAULT '',
    CUST_ADDR_COUNTRY_CD    CHAR(3)        NOT NULL DEFAULT '',
    CUST_ADDR_ZIP           CHAR(10)       NOT NULL DEFAULT '',
    CUST_PHONE_NUM_1        CHAR(15)       NOT NULL DEFAULT '',
    CUST_PHONE_NUM_2        CHAR(15)       NOT NULL DEFAULT '',
    CUST_SSN                DECIMAL(9,0)   NOT NULL DEFAULT 0,
    CUST_GOVT_ISSUED_ID     CHAR(20)       NOT NULL DEFAULT '',
    CUST_DOB_YYYY_MM_DD     CHAR(10)       NOT NULL DEFAULT '',
    CUST_EFT_ACCOUNT_ID     CHAR(10)       NOT NULL DEFAULT '',
    CUST_PRI_CARD_HOLDER_IND CHAR(1)       NOT NULL DEFAULT '',
    CUST_FICO_CREDIT_SCORE  DECIMAL(3,0)   NOT NULL DEFAULT 0,
    CUST_FILLER             CHAR(168)      NOT NULL DEFAULT '',
    PRIMARY KEY (CUST_ID)
)   RCDFMT CUSTREC;

-- ---------------------------------------------------------------------------
-- TRANSACT : Posted transactions      (CVTRA05Y, RECLN 350, KEY TRAN-ID)
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.TRANSACT (
    TRAN_ID                 CHAR(16)       NOT NULL,
    TRAN_TYPE_CD            CHAR(2)        NOT NULL DEFAULT '',
    TRAN_CAT_CD             DECIMAL(4,0)   NOT NULL DEFAULT 0,
    TRAN_SOURCE             CHAR(10)       NOT NULL DEFAULT '',
    TRAN_DESC               CHAR(100)      NOT NULL DEFAULT '',
    TRAN_AMT                DECIMAL(11,2)  NOT NULL DEFAULT 0,
    TRAN_MERCHANT_ID        DECIMAL(9,0)   NOT NULL DEFAULT 0,
    TRAN_MERCHANT_NAME      CHAR(50)       NOT NULL DEFAULT '',
    TRAN_MERCHANT_CITY      CHAR(50)       NOT NULL DEFAULT '',
    TRAN_MERCHANT_ZIP       CHAR(10)       NOT NULL DEFAULT '',
    TRAN_CARD_NUM           CHAR(16)       NOT NULL DEFAULT '',
    TRAN_ORIG_TS            CHAR(26)       NOT NULL DEFAULT '',
    TRAN_PROC_TS            CHAR(26)       NOT NULL DEFAULT '',
    TRAN_FILLER             CHAR(20)       NOT NULL DEFAULT '',
    PRIMARY KEY (TRAN_ID)
)   RCDFMT TRANREC;

-- ---------------------------------------------------------------------------
-- DALYTRAN : Incoming daily transactions (CVTRA06Y, RECLN 350, KEY DALYTRAN-ID)
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.DALYTRAN (
    DALYTRAN_ID             CHAR(16)       NOT NULL,
    DALYTRAN_TYPE_CD        CHAR(2)        NOT NULL DEFAULT '',
    DALYTRAN_CAT_CD         DECIMAL(4,0)   NOT NULL DEFAULT 0,
    DALYTRAN_SOURCE         CHAR(10)       NOT NULL DEFAULT '',
    DALYTRAN_DESC           CHAR(100)      NOT NULL DEFAULT '',
    DALYTRAN_AMT            DECIMAL(11,2)  NOT NULL DEFAULT 0,
    DALYTRAN_MERCHANT_ID    DECIMAL(9,0)   NOT NULL DEFAULT 0,
    DALYTRAN_MERCHANT_NAME  CHAR(50)       NOT NULL DEFAULT '',
    DALYTRAN_MERCHANT_CITY  CHAR(50)       NOT NULL DEFAULT '',
    DALYTRAN_MERCHANT_ZIP   CHAR(10)       NOT NULL DEFAULT '',
    DALYTRAN_CARD_NUM       CHAR(16)       NOT NULL DEFAULT '',
    DALYTRAN_ORIG_TS        CHAR(26)       NOT NULL DEFAULT '',
    DALYTRAN_PROC_TS        CHAR(26)       NOT NULL DEFAULT '',
    DALYTRAN_FILLER         CHAR(20)       NOT NULL DEFAULT '',
    PRIMARY KEY (DALYTRAN_ID)
)   RCDFMT DLYREC;

-- ---------------------------------------------------------------------------
-- TCATBAL  : Transaction category balance (CVTRA01Y, RECLN 50)
--            KEY = acct + type + category
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.TCATBAL (
    TRANCAT_ACCT_ID         DECIMAL(11,0)  NOT NULL,
    TRANCAT_TYPE_CD         CHAR(2)        NOT NULL,
    TRANCAT_CD              DECIMAL(4,0)   NOT NULL,
    TRAN_CAT_BAL            DECIMAL(11,2)  NOT NULL DEFAULT 0,
    TRAN_CAT_FILLER         CHAR(22)       NOT NULL DEFAULT '',
    PRIMARY KEY (TRANCAT_ACCT_ID, TRANCAT_TYPE_CD, TRANCAT_CD)
)   RCDFMT TCATREC;

-- ---------------------------------------------------------------------------
-- DISCGRP  : Disclosure group / interest rate (CVTRA02Y, RECLN 50)
--            KEY = group-id + type + category ; special group 'DEFAULT'
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.DISCGRP (
    DIS_ACCT_GROUP_ID       CHAR(10)       NOT NULL,
    DIS_TRAN_TYPE_CD        CHAR(2)        NOT NULL,
    DIS_TRAN_CAT_CD         DECIMAL(4,0)   NOT NULL,
    DIS_INT_RATE            DECIMAL(6,2)   NOT NULL DEFAULT 0,
    DIS_FILLER              CHAR(28)       NOT NULL DEFAULT '',
    PRIMARY KEY (DIS_ACCT_GROUP_ID, DIS_TRAN_TYPE_CD, DIS_TRAN_CAT_CD)
)   RCDFMT DISGRPREC;

-- ---------------------------------------------------------------------------
-- TRANTYPE : Transaction type reference (CVTRA03Y, RECLN 60, KEY TRAN-TYPE)
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.TRANTYPE (
    TRAN_TYPE               CHAR(2)        NOT NULL,
    TRAN_TYPE_DESC          CHAR(50)       NOT NULL DEFAULT '',
    TRAN_TYPE_FILLER        CHAR(8)        NOT NULL DEFAULT '',
    PRIMARY KEY (TRAN_TYPE)
)   RCDFMT TTYPREC;

-- ---------------------------------------------------------------------------
-- TRANCATG : Transaction category reference (CVTRA04Y, RECLN 60)
--            KEY = type + category
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.TRANCATG (
    TRAN_TYPE_CD            CHAR(2)        NOT NULL,
    TRAN_CAT_CD             DECIMAL(4,0)   NOT NULL,
    TRAN_CAT_TYPE_DESC      CHAR(50)       NOT NULL DEFAULT '',
    TRAN_CAT_FILLER         CHAR(4)        NOT NULL DEFAULT '',
    PRIMARY KEY (TRAN_TYPE_CD, TRAN_CAT_CD)
)   RCDFMT TCATGREC;

-- ---------------------------------------------------------------------------
-- USRSEC   : Application user security (CSUSR01Y, RECLN 80, KEY SEC-USR-ID)
--            SEC_USR_TYPE : 'A' = admin , 'U' = regular user
-- ---------------------------------------------------------------------------
CREATE TABLE CARDDEMO.USRSEC (
    SEC_USR_ID              CHAR(8)        NOT NULL,
    SEC_USR_FNAME           CHAR(20)       NOT NULL DEFAULT '',
    SEC_USR_LNAME           CHAR(20)       NOT NULL DEFAULT '',
    SEC_USR_PWD             CHAR(8)        NOT NULL DEFAULT '',
    SEC_USR_TYPE            CHAR(1)        NOT NULL DEFAULT '',
    SEC_USR_FILLER          CHAR(23)       NOT NULL DEFAULT '',
    PRIMARY KEY (SEC_USR_ID)
)   RCDFMT USRSECREC;

-- ============================================================================
-- End of schema. 11 base tables + 2 secondary indexes reproduce the complete
-- CardDemo VSAM data model (ACCTDAT, CARDDAT, CARDXREF, CUSTDAT, TRANSACT,
-- DALYTRAN, TCATBAL, DISCGRP, TRANTYPE, TRANCATG, USRSEC).
-- ============================================================================
