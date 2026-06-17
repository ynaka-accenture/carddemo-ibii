**FREE
// ===========================================================================
//  Program     : VRFTRN  (IBM i / SQLRPGLE)  -- SHIFT-stage regression check
//  Purpose     : Establish the EXPECTED posting profile for a DALYTRAN batch,
//                so CBTRN02C (Lift, row-by-row) and CBTRN02S (Shift, set-based)
//                can both be checked against the same independent baseline.
//                Read-only: it classifies the daily file but posts nothing.
//
//  Reports
//    - count of postings and of each reject reason (100/101/102/103)
//    - total posted amount
//    - per-account expected balance delta (sum of valid amounts) and the
//      sign-split cycle credit / debit deltas
//
//  Both implementations are correct iff they reproduce these numbers:
//    posted count, reason histogram, and every per-account delta.
// ===========================================================================

ctl-opt main(VRFTRN) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc VRFTRN;
  dcl-pi *n end-pi;

  dcl-s nPost  int(10);
  dcl-s n100   int(10);
  dcl-s n101   int(10);
  dcl-s n102   int(10);
  dcl-s n103   int(10);
  dcl-s totAmt packed(15:2);
  dcl-s acctId packed(11:0);
  dcl-s dBal   packed(13:2);
  dcl-s dCr    packed(13:2);
  dcl-s dDb    packed(13:2);

  exec sql set option commit = *none, closqlcsr = *endmod;

  // same classification CBTRN02S uses, computed independently here
  exec sql
    declare global temporary table SESSION.VT as (
      select x.XREF_ACCT_ID as ACCT_ID, d.DALYTRAN_AMT as AMT,
             case
               when x.XREF_ACCT_ID is null then 100
               when a.ACCT_ID       is null then 101
               when (a.ACCT_CURR_CYC_CREDIT - a.ACCT_CURR_CYC_DEBIT
                     + d.DALYTRAN_AMT) > a.ACCT_CREDIT_LIMIT then 102
               when a.ACCT_EXPIRAION_DATE < substr(d.DALYTRAN_ORIG_TS,1,10)
                    then 103
               else 0
             end as REASON
        from CARDDEMO.DALYTRAN d
        left join CARDDEMO.CARDXREF x on x.XREF_CARD_NUM = d.DALYTRAN_CARD_NUM
        left join CARDDEMO.ACCTDAT  a on a.ACCT_ID       = x.XREF_ACCT_ID
    ) with data with replace;

  exec sql
    select
      coalesce(sum(case when REASON=0   then 1 else 0 end),0),
      coalesce(sum(case when REASON=100 then 1 else 0 end),0),
      coalesce(sum(case when REASON=101 then 1 else 0 end),0),
      coalesce(sum(case when REASON=102 then 1 else 0 end),0),
      coalesce(sum(case when REASON=103 then 1 else 0 end),0),
      coalesce(sum(case when REASON=0 then AMT else 0 end),0)
      into :nPost,:n100,:n101,:n102,:n103,:totAmt
      from SESSION.VT;

  put('==========================================================');
  put('  CardDemo daily posting : expected profile (VRFTRN)');
  put('  baseline for CBTRN02C (Lift) and CBTRN02S (Shift)');
  put('==========================================================');
  put('Postings (REASON=0)    : ' + %char(nPost));
  put('Total posted amount    : ' + %editc(totAmt:'N'));
  put('Reject 100 (card)      : ' + %char(n100));
  put('Reject 101 (account)   : ' + %char(n101));
  put('Reject 102 (overlimit) : ' + %char(n102));
  put('Reject 103 (expired)   : ' + %char(n103));
  put('----------------------------------------------------------');
  put('Per-account expected deltas (valid rows only):');
  put('Acct ID        d(CurrBal)     d(CycCredit)   d(CycDebit)');

  exec sql
    declare cAcc cursor for
      select ACCT_ID,
             sum(AMT),
             sum(case when AMT >= 0 then AMT else 0 end),
             sum(case when AMT <  0 then AMT else 0 end)
        from SESSION.VT where REASON = 0
       group by ACCT_ID order by ACCT_ID;
  exec sql open cAcc;
  dow '1' = '1';
    exec sql fetch cAcc into :acctId, :dBal, :dCr, :dDb;
    if sqlstate = '02000';
      leave;
    endif;
    put(rpad(%char(acctId):14) + rpad(%editc(dBal:'N'):14)
      + rpad(%editc(dCr:'N'):14) + %editc(dDb:'N'));
  enddo;
  exec sql close cAcc;

  put('----------------------------------------------------------');
  put('Run CBTRN02C or CBTRN02S, then confirm posted count, reason');
  put('histogram and each per-account delta match the above.');

  *inlr = *on;
  return;

  dcl-proc rpad;
    dcl-pi *n char(40); s varchar(40) const; n int(5) const; end-pi;
    return %subst(s + '                                        ' : 1 : n);
  end-proc;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
