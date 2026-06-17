**FREE
// ===========================================================================
//  Program     : CBACT04S  (IBM i / SQLRPGLE)  -- SHIFT-stage optimization
//  Replaces    : CBACT04C (faithful Lift port of app/cbl/CBACT04C.cbl)
//  Function    : Monthly interest calculator, re-expressed as set-based SQL.
//                Computes interest per account/category, posts interest
//                transactions, and updates account balances -- all in a few
//                set operations instead of a row-by-row VSAM-style cursor.
//
//  Why a Shift version
//    1. CORRECTNESS: the Lift port faithfully reproduces the COBOL control-
//       break defect where the LAST account's interest is never posted
//       (unreachable ELSE at end-of-file). Set-based processing has no
//       control break, so every account -- including the last -- is included
//       by construction. This is the formal fix.
//    2. PERFORMANCE: one INSERT...SELECT + one UPDATE replace N singleton
//       SELECTs and INSERTs, letting DB2 optimize the whole job.
//
//  Business arithmetic preserved exactly:
//      monthly interest = TRAN_CAT_BAL * DIS_INT_RATE / 1200
//      rate resolution  = account's group, else 'DEFAULT' group (fallback)
// ===========================================================================

ctl-opt main(CBACT04S) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-pr CBACT04S extpgm('CBACT04S');
  inParmDate char(10) const;
end-pr;

dcl-proc CBACT04S;
  dcl-pi *n;
    inParmDate char(10) const;
  end-pi;

  dcl-s baseId   packed(16:0);
  dcl-s maxId    char(16);
  dcl-s ts       char(26);
  dcl-s nTran    int(10);
  dcl-s nAcct    int(10);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  ts = %char(%timestamp() : *iso0);

  // base for generated transaction ids (MAX + ROW_NUMBER)
  exec sql select max(TRAN_ID) into :maxId from CARDDEMO.TRANSACT;
  if sqlstate = '02000' or maxId = *blanks;
    baseId = 0;
  else;
    baseId = %dec(maxId:16:0);
  endif;

  // ---- a reusable view of interest per qualifying category ------------
  //  rate resolved against the account group, else the DEFAULT group.
  exec sql
    declare global temporary table SESSION.INT_CALC as (
      select tc.TRANCAT_ACCT_ID                      as ACCT_ID,
             tc.TRANCAT_TYPE_CD                       as TYPE_CD,
             tc.TRANCAT_CD                            as CAT_CD,
             x.XREF_CARD_NUM                          as CARD_NUM,
             dec( tc.TRAN_CAT_BAL
                  * coalesce(
                      (select dg.DIS_INT_RATE from CARDDEMO.DISCGRP dg
                        where dg.DIS_ACCT_GROUP_ID = a.ACCT_GROUP_ID
                          and dg.DIS_TRAN_TYPE_CD  = tc.TRANCAT_TYPE_CD
                          and dg.DIS_TRAN_CAT_CD   = tc.TRANCAT_CD),
                      (select dg.DIS_INT_RATE from CARDDEMO.DISCGRP dg
                        where dg.DIS_ACCT_GROUP_ID = 'DEFAULT'
                          and dg.DIS_TRAN_TYPE_CD  = tc.TRANCAT_TYPE_CD
                          and dg.DIS_TRAN_CAT_CD   = tc.TRANCAT_CD),
                      0 )
                  / 1200 , 11, 2)                     as INT_AMT
        from CARDDEMO.TCATBAL tc
        join CARDDEMO.CARDXREF x on x.XREF_ACCT_ID = tc.TRANCAT_ACCT_ID
        join CARDDEMO.ACCTDAT  a on a.ACCT_ID      = tc.TRANCAT_ACCT_ID
    ) with data with replace;

  // ---- 1. post interest transactions in bulk (corrected: all accounts) -
  exec sql
    insert into CARDDEMO.TRANSACT
      ( TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC,
        TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
        TRAN_MERCHANT_ZIP, TRAN_CARD_NUM, TRAN_ORIG_TS, TRAN_PROC_TS,
        TRAN_FILLER )
    select
      digits( dec( :baseId
              + row_number() over (order by ACCT_ID, TYPE_CD, CAT_CD), 16, 0) ),
      '01', CAT_CD, 'System', 'Interest',
      INT_AMT, 0, 'Monthly Interest', 'N/A', 'N/A',
      CARD_NUM, :ts, :ts, ''
      from SESSION.INT_CALC
     where INT_AMT <> 0;
  nTran = sqler3;

  // ---- 2. update account balances in bulk (sum of posted interest) -----
  exec sql
    update CARDDEMO.ACCTDAT a
       set ACCT_CURR_BAL = ACCT_CURR_BAL
             + ( select coalesce(sum(c.INT_AMT),0) from SESSION.INT_CALC c
                  where c.ACCT_ID = a.ACCT_ID ),
           ACCT_CURR_CYC_CREDIT = ACCT_CURR_CYC_CREDIT
             + ( select coalesce(sum(c.INT_AMT),0) from SESSION.INT_CALC c
                  where c.ACCT_ID = a.ACCT_ID )
     where a.ACCT_ID in (select distinct ACCT_ID from SESSION.INT_CALC
                          where INT_AMT <> 0);
  nAcct = sqler3;

  exec sql commit;

  put('START OF EXECUTION OF PROGRAM CBACT04S (set-based, corrected)');
  put('PARM DATE             :' + inParmDate);
  put('INTEREST TRANS POSTED :' + %char(nTran));
  put('ACCOUNTS UPDATED      :' + %char(nAcct));
  put('END OF EXECUTION OF PROGRAM CBACT04S');

  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
