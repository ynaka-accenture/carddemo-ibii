**FREE
// ===========================================================================
//  Program     : CBEXPORT  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBEXPORT.cbl
//  Function    : Export Customer Data for Branch Migration. Writes a single
//                export file containing type-tagged records for customers (C),
//                accounts (A), cross-references (X), transactions (T) and
//                cards (D), bracketed by a header (H) and trailer (E) with a
//                timestamp and record counts.
//
//  z/OS -> IBM i
//    QSAM EXPORT-OUTPUT (1 file, type-prefixed records) -> IFS stream file
//        /home/carddemo/EXPORT.DAT , one pipe-delimited line per record.
//    Column lists mirror the masters and align 1:1 with CBIMPORT's inserts.
// ===========================================================================

ctl-opt main(CBEXPORT) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-pr ifsOpen int(10) extproc('open');
  path pointer value options(*string);
  oflag int(10) value;
  mode  uns(10) value options(*nopass);
end-pr;
dcl-pr ifsWrite int(10) extproc('write');
  fd int(10) value; buf pointer value; len uns(10) value;
end-pr;
dcl-pr ifsClose int(10) extproc('close');
  fd int(10) value;
end-pr;
dcl-c O_WRCREATETRUNC 74;
dcl-c MODE_RW 438;

dcl-proc CBEXPORT;
  dcl-pi *n end-pi;

  dcl-s fd int(10);
  dcl-s cCust packed(9:0) inz(0);
  dcl-s cAcct packed(9:0) inz(0);
  dcl-s cXref packed(9:0) inz(0);
  dcl-s cTran packed(9:0) inz(0);
  dcl-s cCard packed(9:0) inz(0);
  dcl-s line  varchar(1000);

  exec sql set option commit = *none, closqlcsr = *endmod;

  fd = ifsOpen('/home/carddemo/EXPORT.DAT' : O_WRCREATETRUNC : MODE_RW);
  if fd < 0;
    return;
  endif;
  put(fd : 'H|' + %char(%date():*iso) + '|' + %char(%time():*hms));

  // ---- C : customers ----------------------------------------------------
  exec sql declare xC cursor for
    select 'C|' concat strip(char(CUST_ID)) concat '|' concat
           strip(CUST_FIRST_NAME) concat '|' concat strip(CUST_LAST_NAME)
           concat '|' concat strip(CUST_ADDR_LINE_1) concat '|' concat
           strip(CUST_ADDR_STATE_CD) concat '|' concat
           strip(CUST_ADDR_ZIP) concat '|' concat strip(CUST_PHONE_NUM_1)
           concat '|' concat strip(char(CUST_SSN)) concat '|' concat
           strip(CUST_DOB_YYYY_MM_DD) concat '|' concat
           strip(char(CUST_FICO_CREDIT_SCORE))
      from CARDDEMO.CUSTDAT order by CUST_ID;
  cCust = dump_cursor(fd);

  // ---- A : accounts -----------------------------------------------------
  exec sql declare xA cursor for
    select 'A|' concat strip(char(ACCT_ID)) concat '|' concat
           ACCT_ACTIVE_STATUS concat '|' concat strip(char(ACCT_CURR_BAL))
           concat '|' concat strip(char(ACCT_CREDIT_LIMIT)) concat '|' concat
           strip(char(ACCT_CASH_CREDIT_LIMIT)) concat '|' concat
           strip(ACCT_OPEN_DATE) concat '|' concat strip(ACCT_EXPIRAION_DATE)
           concat '|' concat strip(char(ACCT_CURR_CYC_CREDIT)) concat '|'
           concat strip(char(ACCT_CURR_CYC_DEBIT)) concat '|' concat
           strip(ACCT_GROUP_ID)
      from CARDDEMO.ACCTDAT order by ACCT_ID;
  cAcct = dump_cursor2(fd);

  // ---- X : cross-references --------------------------------------------
  exec sql declare xX cursor for
    select 'X|' concat strip(XREF_CARD_NUM) concat '|' concat
           strip(char(XREF_CUST_ID)) concat '|' concat
           strip(char(XREF_ACCT_ID))
      from CARDDEMO.CARDXREF order by XREF_CARD_NUM;
  cXref = dump_cursor3(fd);

  // ---- T : transactions -------------------------------------------------
  exec sql declare xT cursor for
    select 'T|' concat strip(TRAN_ID) concat '|' concat TRAN_TYPE_CD concat
           '|' concat strip(char(TRAN_CAT_CD)) concat '|' concat
           strip(char(TRAN_AMT)) concat '|' concat strip(TRAN_CARD_NUM)
           concat '|' concat strip(TRAN_SOURCE) concat '|' concat
           strip(TRAN_PROC_TS)
      from CARDDEMO.TRANSACT order by TRAN_ID;
  cTran = dump_cursor4(fd);

  // ---- D : cards --------------------------------------------------------
  exec sql declare xD cursor for
    select 'D|' concat strip(CARD_NUM) concat '|' concat
           strip(char(CARD_ACCT_ID)) concat '|' concat
           strip(char(CARD_CVV_CD)) concat '|' concat
           strip(CARD_EMBOSSED_NAME) concat '|' concat
           strip(CARD_EXPIRAION_DATE) concat '|' concat CARD_ACTIVE_STATUS
      from CARDDEMO.CARDDAT order by CARD_NUM;
  cCard = dump_cursor5(fd);

  put(fd : 'E|' + %char(cCust) + '|' + %char(cAcct) + '|' + %char(cXref)
         + '|' + %char(cTran) + '|' + %char(cCard));
  ifsClose(fd);
  *inlr = *on;
  return;

  // one fetch/emit loop per cursor (RPG needs a distinct cursor name each)
  dcl-proc dump_cursor;
    dcl-pi *n packed(9:0); f int(10) value; end-pi;
    dcl-s n packed(9:0) inz(0); dcl-s s varchar(1000);
    exec sql open xC;
    dow '1'='1'; exec sql fetch xC into :s; if sqlstate='02000'; leave; endif;
      put(f:s); n+=1; enddo;
    exec sql close xC; return n;
  end-proc;
  dcl-proc dump_cursor2;
    dcl-pi *n packed(9:0); f int(10) value; end-pi;
    dcl-s n packed(9:0) inz(0); dcl-s s varchar(1000);
    exec sql open xA;
    dow '1'='1'; exec sql fetch xA into :s; if sqlstate='02000'; leave; endif;
      put(f:s); n+=1; enddo;
    exec sql close xA; return n;
  end-proc;
  dcl-proc dump_cursor3;
    dcl-pi *n packed(9:0); f int(10) value; end-pi;
    dcl-s n packed(9:0) inz(0); dcl-s s varchar(1000);
    exec sql open xX;
    dow '1'='1'; exec sql fetch xX into :s; if sqlstate='02000'; leave; endif;
      put(f:s); n+=1; enddo;
    exec sql close xX; return n;
  end-proc;
  dcl-proc dump_cursor4;
    dcl-pi *n packed(9:0); f int(10) value; end-pi;
    dcl-s n packed(9:0) inz(0); dcl-s s varchar(1000);
    exec sql open xT;
    dow '1'='1'; exec sql fetch xT into :s; if sqlstate='02000'; leave; endif;
      put(f:s); n+=1; enddo;
    exec sql close xT; return n;
  end-proc;
  dcl-proc dump_cursor5;
    dcl-pi *n packed(9:0); f int(10) value; end-pi;
    dcl-s n packed(9:0) inz(0); dcl-s s varchar(1000);
    exec sql open xD;
    dow '1'='1'; exec sql fetch xD into :s; if sqlstate='02000'; leave; endif;
      put(f:s); n+=1; enddo;
    exec sql close xD; return n;
  end-proc;

  dcl-proc put;
    dcl-pi *n; f int(10) value; text varchar(1000) const; end-pi;
    dcl-s buf varchar(1002);
    buf = %trimr(text) + x'25';
    ifsWrite(f : %addr(buf) + 2 : %len(buf));
  end-proc;

end-proc;
