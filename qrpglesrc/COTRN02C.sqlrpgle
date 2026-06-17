**FREE
// ===========================================================================
//  Program     : COTRN02C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COTRN02C.cbl  (CICS transaction add, txn CT02)
//  Function    : Add a new TRANSACT record. Enter account id OR card number
//                (the other is resolved via CARDXREF), supply the transaction
//                data fields, then confirm (Y) to write. Tran ID is generated
//                as the current maximum + 1 (COBOL: STARTBR HIGH-VALUES /
//                READPREV / +1). F4 copies the last transaction's data.
//
//  z/OS -> IBM i
//    STARTBR(HIGH-VALUES)+READPREV+1   -> SELECT MAX(TRAN_ID)+1 (retry on dup)
//    WRITE TRANSACT                    -> INSERT under commitment control
//    XREF account<->card resolution    -> CARDXREF lookups
// ===========================================================================

ctl-opt main(COTRN02C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COTRN02 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COTRN02C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
    copyKey ind pos(4);
  end-ds;

  dcl-s acctNum packed(11:0);
  dcl-s cardNum char(16);
  dcl-s tranAmt packed(11:2);
  dcl-s merchId packed(9:0);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CT02';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Add Transaction)';
  PGMNAME = 'COTRN02C';
  if commarea.acctId > 0;  ACTIDIN = %char(commarea.acctId);  endif;
  if commarea.cardNum > 0; CARDNIN = %editc(commarea.cardNum:'X'); endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' ';
    exfmt COTRN2A;
    if dspInd.exitKey;
      leave;
    endif;

    if dspInd.copyKey;                            // F4 = COPY-LAST-TRAN-DATA
      if resolve_keys();
        copy_last();
      endif;
      iter;
    endif;

    // ENTER : validate keys + data, then act on CONFIRM
    if not resolve_keys();
      iter;
    endif;
    if not validate_data();
      iter;
    endif;

    select;
    when CONFIRM = 'Y' or CONFIRM = 'y';
      add_transaction();
    when CONFIRM = 'N' or CONFIRM = 'n';
      ERRMSG = 'Add cancelled. Adjust fields or F3 to exit.';
    other;
      ERRMSG = 'Fields valid. Enter Y in Confirm to add the transaction.';
    endsl;
  enddo;

  return;

  // =========================================================================
  //  VALIDATE-INPUT-KEY-FIELDS : account OR card, resolve the other via XREF
  // =========================================================================
  dcl-proc resolve_keys;
    dcl-pi *n ind end-pi;
    if ACTIDIN <> *blanks;
      if %check('0123456789':%trim(ACTIDIN)) > 0;
        ERRMSG = 'Account ID must be numeric'; return *off;
      endif;
      acctNum = %dec(ACTIDIN:11:0);
      exec sql
        select XREF_CARD_NUM into :cardNum
          from CARDDEMO.CARDXREF
         where XREF_ACCT_ID = :acctNum fetch first 1 row only;
      if sqlstate = '02000';
        ERRMSG = 'Account ID not found in card xref'; return *off;
      endif;
      CARDNIN = cardNum;
    elseif CARDNIN <> *blanks;
      if %check('0123456789':%trim(CARDNIN)) > 0 or %len(%trim(CARDNIN)) <> 16;
        ERRMSG = 'Card number must be a 16 digit number'; return *off;
      endif;
      cardNum = CARDNIN;
      exec sql
        select XREF_ACCT_ID into :acctNum
          from CARDDEMO.CARDXREF
         where XREF_CARD_NUM = :cardNum;
      if sqlstate = '02000';
        ERRMSG = 'Card number not found in card xref'; return *off;
      endif;
      ACTIDIN = %char(acctNum);
    else;
      ERRMSG = 'Enter an Account ID or a Card Number'; return *off;
    endif;
    return *on;
  end-proc;

  // =========================================================================
  //  VALIDATE-INPUT-DATA-FIELDS
  // =========================================================================
  dcl-proc validate_data;
    dcl-pi *n ind end-pi;
    if %check('0123456789':%trim(TTYPCD)) > 0 or TTYPCD = *blanks;
      ERRMSG = 'Type CD must be numeric'; return *off;
    endif;
    if %check('0123456789':%trim(TCATCD)) > 0 or TCATCD = *blanks;
      ERRMSG = 'Category CD must be numeric'; return *off;
    endif;
    monitor;
      tranAmt = %dec(%xlate('+ ':'':%trim(TRNAMT)):11:2);
    on-error;
      ERRMSG = 'Amount must be -99999999.99 format'; return *off;
    endmonitor;
    if not validTs(TORIGDT);
      ERRMSG = 'Origin date must be a valid YYYY-MM-DD timestamp'; return *off;
    endif;
    if not validTs(TPROCDT);
      ERRMSG = 'Process date must be a valid YYYY-MM-DD timestamp'; return *off;
    endif;
    if MID <> *blanks and %check('0123456789':%trim(MID)) > 0;
      ERRMSG = 'Merchant ID must be numeric'; return *off;
    endif;
    monitor; merchId = %dec(%trim(MID):9:0); on-error; merchId = 0; endmonitor;
    return *on;
  end-proc;

  // =========================================================================
  //  ADD-TRANSACTION : generate id (MAX+1) and INSERT (retry on duplicate)
  // =========================================================================
  dcl-proc add_transaction;
    dcl-s maxId  char(16);
    dcl-s newIdN packed(16:0);
    dcl-s newId  char(16);
    dcl-s tries  int(5) inz(0);

    dow tries < 5;
      tries += 1;
      exec sql select max(TRAN_ID) into :maxId from CARDDEMO.TRANSACT;
      if sqlstate = '02000' or maxId = *blanks;
        newIdN = 1;
      else;
        newIdN = %dec(maxId:16:0) + 1;
      endif;
      newId = %editc(newIdN:'X');

      exec sql
        insert into CARDDEMO.TRANSACT
          ( TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC,
            TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
            TRAN_MERCHANT_ZIP, TRAN_CARD_NUM, TRAN_ORIG_TS, TRAN_PROC_TS,
            TRAN_FILLER )
        values
          ( :newId, :TTYPCD, :TCATCD, :TRNSRC, :TDESC,
            :tranAmt, :merchId, :MNAME, :MCITY,
            :MZIP, :cardNum, :TORIGDT, :TPROCDT, '' );

      if sqlstate = '23505';                       // duplicate key -> regenerate
        iter;
      endif;
      if sqlstate >= '02000';
        exec sql rollback;
        ERRMSG = 'Unable to add transaction. SQLSTATE=' + sqlstate;
        return;
      endif;
      exec sql commit;
      ERRMSG = 'Transaction ' + %trim(newId) + ' added successfully.';
      commarea.selTranId = newId;
      clear_data();
      return;
    enddo;
    exec sql rollback;
    ERRMSG = 'Unable to allocate a unique transaction id. Try again.';
  end-proc;

  // =========================================================================
  //  COPY-LAST-TRAN-DATA (F4) : prefill from the last transaction
  // =========================================================================
  dcl-proc copy_last;
    dcl-s maxId char(16);
    dcl-s lType char(2);
    dcl-s lCat  packed(4:0);
    dcl-s lSrc  char(10);
    dcl-s lDesc char(100);
    dcl-s lAmt  packed(11:2);
    dcl-s lMid  packed(9:0);
    dcl-s lMnm  char(50);
    dcl-s lMct  char(50);
    dcl-s lMzp  char(10);
    dcl-s lOrig char(26);
    dcl-s lProc char(26);

    exec sql select max(TRAN_ID) into :maxId from CARDDEMO.TRANSACT;
    if sqlstate = '02000' or maxId = *blanks;
      ERRMSG = 'No prior transaction to copy.'; return;
    endif;
    exec sql
      select TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC, TRAN_AMT,
             TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
             TRAN_MERCHANT_ZIP, TRAN_ORIG_TS, TRAN_PROC_TS
        into :lType,:lCat,:lSrc,:lDesc,:lAmt,:lMid,:lMnm,:lMct,:lMzp,
             :lOrig,:lProc
        from CARDDEMO.TRANSACT where TRAN_ID = :maxId;
    TTYPCD=lType; TCATCD=%char(lCat); TRNSRC=lSrc; TDESC=lDesc;
    TRNAMT=%editc(lAmt:'N'); MID=%char(lMid); MNAME=lMnm; MCITY=lMct;
    MZIP=lMzp; TORIGDT=lOrig; TPROCDT=lProc;
    ERRMSG = 'Last transaction copied. Review, then Confirm Y to add.';
  end-proc;

  dcl-proc clear_data;
    TTYPCD=' '; TCATCD=' '; TRNSRC=' '; TRNAMT=' '; TDESC=' ';
    TORIGDT=' '; TPROCDT=' '; MID=' '; MNAME=' '; MCITY=' '; MZIP=' ';
    CONFIRM=' ';
  end-proc;

  // YYYY-MM-DD... validate the date part of a 26-char timestamp string
  dcl-proc validTs;
    dcl-pi *n ind; s char(26) const; end-pi;
    dcl-s d date;
    monitor;
      d = %date(%subst(%trim(s)+'          ':1:10):*iso);
      return *on;
    on-error;
      return *off;
    endmonitor;
  end-proc;

end-proc;
