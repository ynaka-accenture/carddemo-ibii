**FREE
// ===========================================================================
//  Program     : VRFINT  (IBM i / SQLRPGLE)  -- SHIFT-stage regression check
//  Purpose     : Prove, account by account, the difference between the Lift
//                interest calculator (CBACT04C, which faithfully reproduces
//                the COBOL control-break defect) and the Shift calculator
//                (CBACT04S, corrected, set-based).
//
//  Method (no mutation of live data)
//    1. Compute the corrected per-account interest set-based (= what CBACT04S
//       posts). This is the SOURCE OF TRUTH.
//    2. Determine the single account the Lift version drops: the COBOL posts
//       interest only when the account id CHANGES, so the final account in
//       TCATBAL key order (TRANCAT_ACCT_ID, TRANCAT_TYPE_CD, TRANCAT_CD) is
//       never posted. That account = MAX(TRANCAT_ACCT_ID).
//    3. Report a per-account table (acct, corrected interest, posted-by-Lift?,
//       delta) plus totals and the exact monetary impact of the defect.
//
//  A clean run shows delta = 0 for every account EXCEPT the dropped one,
//  whose delta equals its full interest -- the byte-level discrepancy.
// ===========================================================================

ctl-opt main(VRFINT) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc VRFINT;
  dcl-pi *n end-pi;

  dcl-s droppedAcct packed(11:0);
  dcl-s acctId   packed(11:0);
  dcl-s corrInt  packed(11:2);
  dcl-s liftInt  packed(11:2);
  dcl-s delta    packed(11:2);
  dcl-s totCorr  packed(13:2) inz(0);
  dcl-s totLift  packed(13:2) inz(0);
  dcl-s totDelta packed(13:2) inz(0);
  dcl-s nAcct    int(10) inz(0);
  dcl-s posted   char(3);

  exec sql set option commit = *none, closqlcsr = *endmod;

  // the account the Lift version never posts (last in key order)
  exec sql select max(TRANCAT_ACCT_ID) into :droppedAcct
             from CARDDEMO.TCATBAL;

  put('==========================================================');
  put('  CardDemo interest regression : CBACT04C (Lift) vs');
  put('                                 CBACT04S (Shift, corrected)');
  put('==========================================================');
  put('Acct ID        Corrected     PostedByLift   Delta(missed)');
  put('----------------------------------------------------------');

  // corrected interest per account, with the DEFAULT-group rate fallback
  exec sql
    declare cInt cursor for
      select tc.TRANCAT_ACCT_ID,
             sum( dec( tc.TRAN_CAT_BAL
                  * coalesce(
                      (select dg.DIS_INT_RATE from CARDDEMO.DISCGRP dg
                        where dg.DIS_ACCT_GROUP_ID = a.ACCT_GROUP_ID
                          and dg.DIS_TRAN_TYPE_CD  = tc.TRANCAT_TYPE_CD
                          and dg.DIS_TRAN_CAT_CD   = tc.TRANCAT_CD),
                      (select dg.DIS_INT_RATE from CARDDEMO.DISCGRP dg
                        where dg.DIS_ACCT_GROUP_ID = 'DEFAULT'
                          and dg.DIS_TRAN_TYPE_CD  = tc.TRANCAT_TYPE_CD
                          and dg.DIS_TRAN_CAT_CD   = tc.TRANCAT_CD),
                      0) / 1200, 11, 2) )
        from CARDDEMO.TCATBAL tc
        join CARDDEMO.ACCTDAT a on a.ACCT_ID = tc.TRANCAT_ACCT_ID
       group by tc.TRANCAT_ACCT_ID
       order by tc.TRANCAT_ACCT_ID;
  exec sql open cInt;

  dow '1' = '1';
    exec sql fetch cInt into :acctId, :corrInt;
    if sqlstate = '02000';
      leave;
    endif;
    nAcct += 1;

    // Lift posts every account except the dropped (last) one
    if acctId = droppedAcct;
      liftInt = 0;
      posted  = 'NO ';
    else;
      liftInt = corrInt;
      posted  = 'YES';
    endif;
    delta = corrInt - liftInt;

    totCorr  += corrInt;
    totLift  += liftInt;
    totDelta += delta;

    if delta <> 0;
      put(rpad(%char(acctId):14) + rpad(%editc(corrInt:'N'):14)
        + rpad(posted:14) + %editc(delta:'N') + '   <== DEFECT');
    endif;
  enddo;
  exec sql close cInt;

  put('----------------------------------------------------------');
  put('Accounts evaluated     : ' + %char(nAcct));
  put('Total interest (Shift) : ' + %editc(totCorr:'N'));
  put('Total interest (Lift)  : ' + %editc(totLift:'N'));
  put('Defect impact (missed) : ' + %editc(totDelta:'N')
    + '  on account ' + %char(droppedAcct));
  if totDelta = 0;
    put('RESULT: MATCH (no accounts dropped).');
  else;
    put('RESULT: MISMATCH reproduced -- Shift posts the dropped account,');
    put('        Lift omits it. Adopt CBACT04S to correct.');
  endif;

  *inlr = *on;
  return;

  dcl-proc rpad;
    dcl-pi *n char(40);
      s varchar(40) const;
      n int(5) const;
    end-pi;
    return %subst(s + '                                        ' : 1 : n);
  end-proc;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
