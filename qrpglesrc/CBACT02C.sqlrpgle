**FREE
// ===========================================================================
//  Program     : CBACT02C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBACT02C.cbl
//  Function    : Read the CARD master sequentially and print each record.
// ===========================================================================

ctl-opt main(CBACT02C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBACT02C;
  dcl-pi *n end-pi;

  dcl-s cardNum char(16);
  dcl-s acctId  packed(11:0);
  dcl-s cvv     packed(3:0);
  dcl-s name    char(50);
  dcl-s expDt   char(10);
  dcl-s status  char(1);
  dcl-s cnt     packed(9:0) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;
  put('START OF EXECUTION OF PROGRAM CBACT02C');

  exec sql
    declare cCard cursor for
      select CARD_NUM, CARD_ACCT_ID, CARD_CVV_CD, CARD_EMBOSSED_NAME,
             CARD_EXPIRAION_DATE, CARD_ACTIVE_STATUS
        from CARDDEMO.CARDDAT order by CARD_NUM;
  exec sql open cCard;
  dow '1' = '1';
    exec sql fetch cCard into :cardNum,:acctId,:cvv,:name,:expDt,:status;
    if sqlstate = '02000';
      leave;
    endif;
    cnt += 1;
    put('CARD-NUM                :' + cardNum);
    put('CARD-ACCT-ID            :' + %char(acctId));
    put('CARD-CVV-CD             :' + %char(cvv));
    put('CARD-EMBOSSED-NAME      :' + name);
    put('CARD-EXPIRAION-DATE     :' + expDt);
    put('CARD-ACTIVE-STATUS      :' + status);
    put('-------------------------------------------------------------');
  enddo;
  exec sql close cCard;

  put('END OF EXECUTION OF PROGRAM CBACT02C  records=' + %char(cnt));
  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
