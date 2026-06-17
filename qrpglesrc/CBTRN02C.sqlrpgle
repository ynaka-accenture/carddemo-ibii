**FREE
// ===========================================================================
//  Program     : CBTRN02C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBTRN02C.cbl   (the core posting batch)
//  Function    : Read DALYTRAN, validate each daily transaction, and for valid
//                ones post to TRANSACT, update the category balance (TCATBAL)
//                and the account balance (ACCTDAT). Invalid ones are rejected
//                with a reason code.
//
//  Validation (faithful 1500):
//    100 INVALID CARD NUMBER FOUND                 (no CARDXREF for card)
//    101 ACCOUNT RECORD NOT FOUND                  (no ACCTDAT for account)
//    102 OVERLIMIT TRANSACTION
//        (cyc-credit - cyc-debit + amt) > credit-limit
//    103 TRANSACTION RECEIVED AFTER ACCT EXPIRATION (exp-date < orig date)
//
//  Post (2000) when valid, as one commit-controlled unit:
//    2900 INSERT TRANSACT (from DALYTRAN, proc-ts = now)
//    2700 TCATBAL upsert : bal += amt  (key acct+type+cat; create if absent)
//    2800 ACCTDAT update : curr-bal += amt ; cyc-credit/debit += amt by sign
//
//  z/OS -> IBM i
//    sequential DALYTRAN read    -> SQL cursor
//    REJECT file (DALYREJS)      -> reject lines to printer CDPRT + count
// ===========================================================================

ctl-opt main(CBTRN02C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBTRN02C;
  dcl-pi *n end-pi;

  // DALYTRAN row
  dcl-s dId     char(16);
  dcl-s dType   char(2);
  dcl-s dCat    packed(4:0);
  dcl-s dSource char(10);
  dcl-s dDesc   char(100);
  dcl-s dAmt    packed(11:2);
  dcl-s dMid    packed(9:0);
  dcl-s dMname  char(50);
  dcl-s dMcity  char(50);
  dcl-s dMzip   char(10);
  dcl-s dCard   char(16);
  dcl-s dOrig   char(26);

  // looked-up account facts
  dcl-s acctId   packed(11:0);
  dcl-s credLim  packed(12:2);
  dcl-s cycCr    packed(12:2);
  dcl-s cycDb    packed(12:2);
  dcl-s expDate  char(10);

  dcl-s reason   packed(4:0);
  dcl-s reasonDsc char(76);
  dcl-s rejectCnt packed(9:0) inz(0);
  dcl-s postCnt   packed(9:0) inz(0);
  dcl-s ts        char(26);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  put('START OF EXECUTION OF PROGRAM CBTRN02C');

  exec sql
    declare cDaly cursor for
      select DALYTRAN_ID, DALYTRAN_TYPE_CD, DALYTRAN_CAT_CD, DALYTRAN_SOURCE,
             DALYTRAN_DESC, DALYTRAN_AMT, DALYTRAN_MERCHANT_ID,
             DALYTRAN_MERCHANT_NAME, DALYTRAN_MERCHANT_CITY,
             DALYTRAN_MERCHANT_ZIP, DALYTRAN_CARD_NUM, DALYTRAN_ORIG_TS
        from CARDDEMO.DALYTRAN order by DALYTRAN_ID;
  exec sql open cDaly;

  dow '1' = '1';
    exec sql fetch cDaly into :dId,:dType,:dCat,:dSource,:dDesc,:dAmt,
                              :dMid,:dMname,:dMcity,:dMzip,:dCard,:dOrig;
    if sqlstate = '02000';
      leave;
    endif;

    reason = 0; reasonDsc = ' ';
    validate_tran();

    if reason = 0;
      post_transaction();
    else;
      rejectCnt += 1;
      put('REJECT ' + dId + ' reason=' + %char(reason) + ' ' + %trim(reasonDsc));
    endif;
  enddo;
  exec sql close cDaly;

  put('TRANSACTIONS POSTED    :' + %char(postCnt));
  put('TRANSACTIONS REJECTED  :' + %char(rejectCnt));
  put('END OF EXECUTION OF PROGRAM CBTRN02C');

  *inlr = *on;
  return;

  // =========================================================================
  //  1500-VALIDATE-TRAN
  // =========================================================================
  dcl-proc validate_tran;
    // 1500-A : card -> xref -> account id
    exec sql
      select XREF_ACCT_ID into :acctId
        from CARDDEMO.CARDXREF where XREF_CARD_NUM = :dCard;
    if sqlstate = '02000';
      reason = 100; reasonDsc = 'INVALID CARD NUMBER FOUND'; return;
    endif;

    // 1500-B : account record + overlimit + expiry
    exec sql
      select ACCT_CREDIT_LIMIT, ACCT_CURR_CYC_CREDIT, ACCT_CURR_CYC_DEBIT,
             ACCT_EXPIRAION_DATE
        into :credLim, :cycCr, :cycDb, :expDate
        from CARDDEMO.ACCTDAT where ACCT_ID = :acctId;
    if sqlstate = '02000';
      reason = 101; reasonDsc = 'ACCOUNT RECORD NOT FOUND'; return;
    endif;

    if credLim < (cycCr - cycDb + dAmt);
      reason = 102; reasonDsc = 'OVERLIMIT TRANSACTION'; return;
    endif;

    if expDate < %subst(dOrig:1:10);
      reason = 103;
      reasonDsc = 'TRANSACTION RECEIVED AFTER ACCT EXPIRATION';
      return;
    endif;
  end-proc;

  // =========================================================================
  //  2000-POST-TRANSACTION  (commit-controlled unit)
  // =========================================================================
  dcl-proc post_transaction;
    dcl-s rows int(10);
    ts = %char(%timestamp() : *iso0);

    // 2900 : insert into TRANSACT
    exec sql
      insert into CARDDEMO.TRANSACT
        ( TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC,
          TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
          TRAN_MERCHANT_ZIP, TRAN_CARD_NUM, TRAN_ORIG_TS, TRAN_PROC_TS,
          TRAN_FILLER )
      values
        ( :dId, :dType, :dCat, :dSource, :dDesc, :dAmt, :dMid, :dMname,
          :dMcity, :dMzip, :dCard, :dOrig, :ts, '' );
    if sqlstate >= '02000' and sqlstate <> '23505';
      exec sql rollback;
      reject_post('TRANSACT insert failed'); return;
    endif;

    // 2700 : TCATBAL upsert  (bal += amt ; create if absent)
    exec sql
      update CARDDEMO.TCATBAL
         set TRAN_CAT_BAL = TRAN_CAT_BAL + :dAmt
       where TRANCAT_ACCT_ID = :acctId
         and TRANCAT_TYPE_CD = :dType
         and TRANCAT_CD      = :dCat;
    rows = sqler3;
    if rows = 0;
      exec sql
        insert into CARDDEMO.TCATBAL
          ( TRANCAT_ACCT_ID, TRANCAT_TYPE_CD, TRANCAT_CD, TRAN_CAT_BAL,
            TRAN_CAT_FILLER )
        values ( :acctId, :dType, :dCat, :dAmt, '' );
      if sqlstate >= '02000';
        exec sql rollback;
        reject_post('TCATBAL upsert failed'); return;
      endif;
    endif;

    // 2800 : account balance + cycle buckets by sign
    if dAmt >= 0;
      exec sql
        update CARDDEMO.ACCTDAT
           set ACCT_CURR_BAL        = ACCT_CURR_BAL + :dAmt,
               ACCT_CURR_CYC_CREDIT = ACCT_CURR_CYC_CREDIT + :dAmt
         where ACCT_ID = :acctId;
    else;
      exec sql
        update CARDDEMO.ACCTDAT
           set ACCT_CURR_BAL       = ACCT_CURR_BAL + :dAmt,
               ACCT_CURR_CYC_DEBIT = ACCT_CURR_CYC_DEBIT + :dAmt
         where ACCT_ID = :acctId;
    endif;
    rows = sqler3;
    if rows = 0;                                 // 109 ACCOUNT RECORD NOT FOUND
      exec sql rollback;
      reject_post('ACCOUNT RECORD NOT FOUND'); return;
    endif;

    exec sql commit;
    postCnt += 1;
  end-proc;

  dcl-proc reject_post;
    dcl-pi *n; why varchar(76) const; end-pi;
    rejectCnt += 1;
    put('REJECT ' + dId + ' ' + %trim(why));
  end-proc;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
