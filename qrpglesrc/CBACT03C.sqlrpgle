**FREE
// ===========================================================================
//  Program     : CBACT03C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBACT03C.cbl
//  Function    : Read the card CROSS-REFERENCE sequentially and print it.
// ===========================================================================

ctl-opt main(CBACT03C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBACT03C;
  dcl-pi *n end-pi;

  dcl-s cardNum char(16);
  dcl-s custId  packed(9:0);
  dcl-s acctId  packed(11:0);
  dcl-s cnt     packed(9:0) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;
  put('START OF EXECUTION OF PROGRAM CBACT03C');

  exec sql
    declare cXref cursor for
      select XREF_CARD_NUM, XREF_CUST_ID, XREF_ACCT_ID
        from CARDDEMO.CARDXREF order by XREF_CARD_NUM;
  exec sql open cXref;
  dow '1' = '1';
    exec sql fetch cXref into :cardNum,:custId,:acctId;
    if sqlstate = '02000';
      leave;
    endif;
    cnt += 1;
    put('XREF-CARD-NUM           :' + cardNum);
    put('XREF-CUST-ID            :' + %char(custId));
    put('XREF-ACCT-ID            :' + %char(acctId));
    put('-------------------------------------------------------------');
  enddo;
  exec sql close cXref;

  put('END OF EXECUTION OF PROGRAM CBACT03C  records=' + %char(cnt));
  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
