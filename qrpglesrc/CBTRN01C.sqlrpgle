**FREE
// ===========================================================================
//  Program     : CBTRN01C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBTRN01C.cbl
//  Function    : Verification pass over DALYTRAN. For each daily transaction,
//                resolve the card via CARDXREF and then read the account,
//                printing success/diagnostic messages. No posting is done
//                (that is CBTRN02C); this is the read-and-verify pass.
//
//  z/OS -> IBM i : sequential reads + keyed lookups -> SQL cursor + selects;
//                  DISPLAY -> printer file CDPRT.
// ===========================================================================

ctl-opt main(CBTRN01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBTRN01C;
  dcl-pi *n end-pi;

  dcl-s dId    char(16);
  dcl-s dCard  char(16);
  dcl-s dAmt   packed(11:2);
  dcl-s acctId packed(11:0);
  dcl-s custId packed(9:0);
  dcl-s dummy  packed(12:2);
  dcl-s cnt    packed(9:0) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;

  put('START OF EXECUTION OF PROGRAM CBTRN01C');

  exec sql
    declare cDaly cursor for
      select DALYTRAN_ID, DALYTRAN_CARD_NUM, DALYTRAN_AMT
        from CARDDEMO.DALYTRAN order by DALYTRAN_ID;
  exec sql open cDaly;

  dow '1' = '1';
    exec sql fetch cDaly into :dId, :dCard, :dAmt;
    if sqlstate = '02000';
      leave;
    endif;
    cnt += 1;
    put('DALYTRAN ID: ' + dId + '  CARD: ' + dCard
      + '  AMT: ' + %char(dAmt));

    // 2000-LOOKUP-XREF
    exec sql
      select XREF_ACCT_ID, XREF_CUST_ID into :acctId, :custId
        from CARDDEMO.CARDXREF where XREF_CARD_NUM = :dCard;
    if sqlstate = '02000';
      put('CARD NUMBER ' + dCard
        + ' COULD NOT BE VERIFIED. SKIPPING TRANSACTION ID-' + dId);
      iter;
    endif;
    put('SUCCESSFUL READ OF XREF  ACCOUNT ID : ' + %char(acctId)
      + '  CUSTOMER ID: ' + %char(custId));

    // 3000-READ-ACCOUNT
    exec sql
      select ACCT_CURR_BAL into :dummy
        from CARDDEMO.ACCTDAT where ACCT_ID = :acctId;
    if sqlstate = '02000';
      put('ACCOUNT ' + %char(acctId) + ' NOT FOUND');
    else;
      put('SUCCESSFUL READ OF ACCOUNT FILE  ACCOUNT ' + %char(acctId));
    endif;
  enddo;
  exec sql close cDaly;

  put('END OF EXECUTION OF PROGRAM CBTRN01C  records=' + %char(cnt));
  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
