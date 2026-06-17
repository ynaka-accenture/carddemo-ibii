**FREE
// ===========================================================================
//  Program     : COBIL00C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COBIL00C.cbl  (CICS bill payment, txn CB00)
//  Function    : Pay the full current balance of an account. Read & display
//                the balance; on confirmation, write a payment transaction
//                (type '02', the full balance) and reduce ACCTDAT balance to
//                zero. Balance must be > 0 to pay.
//
//  z/OS -> IBM i  (combines the INSERT and UPDATE patterns atomically)
//    READ ACCTDAT UPDATE + REWRITE   -> optimistic UPDATE ... WHERE balance
//    STARTBR/READPREV/+1             -> SELECT MAX(TRAN_ID)+1 (retry on dup)
//    WRITE TRANSACT                  -> INSERT  (all under one commit)
//    READ CXACAIX                    -> CARDXREF by account for card number
//
//  Payment transaction (faithful constants):
//    TYPE '02'  CAT 2  SOURCE 'POS TERM'  DESC 'BILL PAYMENT - ONLINE'
//    AMT = current balance  MERCHANT 999999999 'BILL PAYMENT' 'N/A'/'N/A'
// ===========================================================================

ctl-opt main(COBIL00C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COBIL00 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COBIL00C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
  end-ds;

  dcl-s acctNum   packed(11:0);
  dcl-s currBal   packed(12:2);
  dcl-s shownBal  packed(12:2);
  dcl-s haveBal   ind;
  dcl-s cardNum   char(16);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CB00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Bill Payment)';
  PGMNAME = 'COBIL00C';
  if commarea.acctId > 0;
    ACTIDIN = %char(commarea.acctId);
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt COBIL0A;
    if dspInd.exitKey;
      leave;
    endif;

    // ----- account id edit ------------------------------------------------
    if ACTIDIN = *blanks or %check('0123456789':%trim(ACTIDIN)) > 0;
      ERRMSG = 'Account ID must be a non-zero 11 digit number';
      haveBal = *off; iter;
    endif;
    acctNum = %dec(ACTIDIN:11:0);
    if acctNum = 0;
      ERRMSG = 'Account ID must be a non-zero 11 digit number';
      haveBal = *off; iter;
    endif;

    // ----- READ-ACCTDAT-FILE : show current balance -----------------------
    exec sql
      select ACCT_CURR_BAL into :currBal
        from CARDDEMO.ACCTDAT where ACCT_ID = :acctNum;
    if sqlstate = '02000';
      ERRMSG = 'Account ' + %char(acctNum) + ' not found.';
      CURBAL = ' '; haveBal = *off; iter;
    endif;
    CURBAL = %editc(currBal:'N');

    // first ENTER just fetches and shows the balance for confirmation
    if not haveBal or shownBal <> currBal;
      shownBal = currBal;
      haveBal  = *on;
      INFOMSG = 'Balance shown. Enter Y in Confirm to pay the full balance.';
      iter;
    endif;

    // ----- confirmation ---------------------------------------------------
    select;
    when CONFIRM = 'N' or CONFIRM = 'n';
      INFOMSG = 'Payment cancelled.';
      haveBal = *off;
      iter;
    when CONFIRM <> 'Y' and CONFIRM <> 'y';
      ERRMSG = 'Enter Y to confirm or N to cancel.';
      iter;
    endsl;

    // ----- balance must be > 0 --------------------------------------------
    if currBal <= 0;
      ERRMSG = 'You have nothing to pay. Balance is zero or credit.';
      haveBal = *off; iter;
    endif;

    pay_balance();
    haveBal = *off;
  enddo;

  return;

  // =========================================================================
  //  Pay full balance : xref -> card, insert payment tran, reduce balance
  //  All under one commit; the balance UPDATE is optimistic (WHERE = shown).
  // =========================================================================
  dcl-proc pay_balance;
    dcl-s maxId  char(16);
    dcl-s newIdN packed(16:0);
    dcl-s newId  char(16);
    dcl-s payAmt packed(11:2);
    dcl-s ts     char(26);
    dcl-s rows   int(10);
    dcl-s tries  int(5) inz(0);

    payAmt = currBal;
    ts = %char(%timestamp() : *iso0);

    // READ-CXACAIX-FILE : card number for the account
    exec sql
      select XREF_CARD_NUM into :cardNum
        from CARDDEMO.CARDXREF
       where XREF_ACCT_ID = :acctNum fetch first 1 row only;
    if sqlstate = '02000';
      ERRMSG = 'No card cross-reference for account ' + %char(acctNum);
      return;
    endif;

    dow tries < 5;
      tries += 1;
      exec sql select max(TRAN_ID) into :maxId from CARDDEMO.TRANSACT;
      if sqlstate = '02000' or maxId = *blanks;
        newIdN = 1;
      else;
        newIdN = %dec(maxId:16:0) + 1;
      endif;
      newId = %editc(newIdN:'X');

      // WRITE-TRANSACT-FILE
      exec sql
        insert into CARDDEMO.TRANSACT
          ( TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC,
            TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
            TRAN_MERCHANT_ZIP, TRAN_CARD_NUM, TRAN_ORIG_TS, TRAN_PROC_TS,
            TRAN_FILLER )
        values
          ( :newId, '02', 2, 'POS TERM', 'BILL PAYMENT - ONLINE',
            :payAmt, 999999999, 'BILL PAYMENT', 'N/A',
            'N/A', :cardNum, :ts, :ts, '' );
      if sqlstate = '23505';
        iter;                                       // dup id -> regenerate
      endif;
      if sqlstate >= '02000';
        exec sql rollback;
        ERRMSG = 'Unable to write payment transaction. SQLSTATE=' + sqlstate;
        return;
      endif;
      leave;
    enddo;

    // UPDATE-ACCTDAT-FILE : balance = balance - payment (optimistic on shown)
    exec sql
      update CARDDEMO.ACCTDAT
         set ACCT_CURR_BAL = ACCT_CURR_BAL - :payAmt
       where ACCT_ID       = :acctNum
         and ACCT_CURR_BAL = :shownBal;
    rows = sqler3;

    if rows = 0;
      exec sql rollback;                            // balance changed since shown
      ERRMSG = 'Balance changed since shown. Re-fetch and try again.';
      return;
    endif;

    exec sql commit;
    CURBAL = %editc(currBal - payAmt : 'N');
    INFOMSG = 'Payment of ' + %trim(%editc(payAmt:'N'))
            + ' posted. Tran ' + %trim(newId) + '.';
    commarea.acctId    = acctNum;
    commarea.selTranId = newId;
  end-proc;

end-proc;
