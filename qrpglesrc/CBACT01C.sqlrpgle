**FREE
// ===========================================================================
//  Program     : CBACT01C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBACT01C.cbl
//  Function    : Read the ACCOUNT master sequentially and print each record.
//                z/OS DISPLAY -> printer file CDPRT (spool).
//  z/OS -> IBM i : sequential VSAM read -> SQL cursor ordered by key.
// ===========================================================================

ctl-opt main(CBACT01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBACT01C;
  dcl-pi *n end-pi;

  dcl-s acctId   packed(11:0);
  dcl-s status   char(1);
  dcl-s currBal  packed(12:2);
  dcl-s credLim  packed(12:2);
  dcl-s cashLim  packed(12:2);
  dcl-s openDt   char(10);
  dcl-s expDt    char(10);
  dcl-s reisDt   char(10);
  dcl-s cycCr    packed(12:2);
  dcl-s cycDb    packed(12:2);
  dcl-s zip      char(10);
  dcl-s grp      char(10);
  dcl-s cnt      packed(9:0) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;

  put('START OF EXECUTION OF PROGRAM CBACT01C');

  exec sql
    declare cAcct cursor for
      select ACCT_ID, ACCT_ACTIVE_STATUS, ACCT_CURR_BAL, ACCT_CREDIT_LIMIT,
             ACCT_CASH_CREDIT_LIMIT, ACCT_OPEN_DATE, ACCT_EXPIRAION_DATE,
             ACCT_REISSUE_DATE, ACCT_CURR_CYC_CREDIT, ACCT_CURR_CYC_DEBIT,
             ACCT_ADDR_ZIP, ACCT_GROUP_ID
        from CARDDEMO.ACCTDAT order by ACCT_ID;
  exec sql open cAcct;
  dow '1' = '1';
    exec sql fetch cAcct into :acctId,:status,:currBal,:credLim,:cashLim,
                              :openDt,:expDt,:reisDt,:cycCr,:cycDb,:zip,:grp;
    if sqlstate = '02000';
      leave;
    endif;
    cnt += 1;
    put('ACCT-ID                 :' + %char(acctId));
    put('ACCT-ACTIVE-STATUS      :' + status);
    put('ACCT-CURR-BAL           :' + %char(currBal));
    put('ACCT-CREDIT-LIMIT       :' + %char(credLim));
    put('ACCT-CASH-CREDIT-LIMIT  :' + %char(cashLim));
    put('ACCT-OPEN-DATE          :' + openDt);
    put('ACCT-EXPIRAION-DATE     :' + expDt);
    put('ACCT-REISSUE-DATE       :' + reisDt);
    put('ACCT-CURR-CYC-CREDIT    :' + %char(cycCr));
    put('ACCT-CURR-CYC-DEBIT     :' + %char(cycDb));
    put('ACCT-ADDR-ZIP           :' + zip);
    put('ACCT-GROUP-ID           :' + grp);
    put('-------------------------------------------------------------');
  enddo;
  exec sql close cAcct;

  put('END OF EXECUTION OF PROGRAM CBACT01C  records=' + %char(cnt));
  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
