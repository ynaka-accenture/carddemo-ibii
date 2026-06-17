**FREE
// ===========================================================================
//  Program     : CBPAUP0C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-authorization-ims-db2-mq/cbl/CBPAUP0C.cbl
//  Function    : Delete expired pending authorization messages. For every
//                PAUTSUM (summary) account, find PAUTDTL (detail) rows older
//                than the expiry window, roll their counts/amounts back out of
//                the summary (restoring the held credit), delete the expired
//                details, and delete the summary once it is empty.
//
//  Parameter   : expiry days (PIC 9(02)); default 5.
//  Expired test : days(current date) - days(orig date) >= expiry days
//  Approved vs declined : PA_AUTH_RESP_CODE = '00' is approved (else declined)
//
//  z/OS -> IBM i
//    IMS GN PAUTSUM / GNP PAUTDTL loops -> SQL cursor + set-based aggregate,
//    REPL summary counters -> UPDATE PAUTSUM, DLET -> DELETE.
// ===========================================================================

ctl-opt main(CBPAUP0C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-pr CBPAUP0C extpgm('CBPAUP0C');
  pExpiry char(2) const options(*nopass);
end-pr;

dcl-proc CBPAUP0C;
  dcl-pi *n;
    pExpiry char(2) const options(*nopass);
  end-pi;

  dcl-s expiryDays int(5) inz(5);
  dcl-s acctNum  packed(11:0);
  dcl-s appCnt   int(10);
  dcl-s appAmt   packed(12:2);
  dcl-s decCnt   int(10);
  dcl-s remApp   int(10);
  dcl-s remDec   int(10);
  dcl-s dtlDeleted packed(9:0) inz(0);
  dcl-s sumDeleted packed(9:0) inz(0);
  dcl-s rows int(10);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  if %parms >= 1 and %check('0123456789':pExpiry) = 0 and pExpiry <> '  ';
    expiryDays = %int(pExpiry);
  endif;

  put('START OF EXECUTION OF PROGRAM CBPAUP0C');
  put('EXPIRY DAYS            :' + %char(expiryDays));

  // iterate the summary roots
  exec sql
    declare cSum cursor for
      select PA_ACCT_ID from CARDDEMO.PAUTSUM order by PA_ACCT_ID;
  exec sql open cSum;

  dow '1' = '1';
    exec sql fetch cSum into :acctNum;
    if sqlstate = '02000';
      leave;
    endif;

    // ---- aggregate the expired details for this account ----------------
    exec sql
      select coalesce(sum(case when PA_AUTH_RESP_CODE = '00'
                               then 1 else 0 end),0),
             coalesce(sum(case when PA_AUTH_RESP_CODE = '00'
                               then PA_APPROVED_AMT else 0 end),0),
             coalesce(sum(case when PA_AUTH_RESP_CODE <> '00'
                               then 1 else 0 end),0)
        into :appCnt, :appAmt, :decCnt
        from CARDDEMO.PAUTDTL
       where PA_ACCT_ID = :acctNum
         and days(current date)
             - days(date('20' concat substr(PA_AUTH_ORIG_DATE,1,2)
                    concat '-' concat substr(PA_AUTH_ORIG_DATE,3,2)
                    concat '-' concat substr(PA_AUTH_ORIG_DATE,5,2)))
             >= :expiryDays;

    if appCnt = 0 and decCnt = 0;
      iter;                                        // nothing expired here
    endif;

    // ---- roll the expired counts/amounts back out of the summary -------
    //      (restores the previously held authorization credit)
    exec sql
      update CARDDEMO.PAUTSUM
         set PA_APPROVED_AUTH_CNT = PA_APPROVED_AUTH_CNT - :appCnt,
             PA_APPROVED_AUTH_AMT = PA_APPROVED_AUTH_AMT - :appAmt,
             PA_DECLINED_AUTH_CNT = PA_DECLINED_AUTH_CNT - :decCnt
       where PA_ACCT_ID = :acctNum;

    // ---- delete the expired detail rows -------------------------------
    exec sql
      delete from CARDDEMO.PAUTDTL
       where PA_ACCT_ID = :acctNum
         and days(current date)
             - days(date('20' concat substr(PA_AUTH_ORIG_DATE,1,2)
                    concat '-' concat substr(PA_AUTH_ORIG_DATE,3,2)
                    concat '-' concat substr(PA_AUTH_ORIG_DATE,5,2)))
             >= :expiryDays;
    rows = sqler3;
    dtlDeleted += rows;

    // ---- delete the summary if it is now empty ------------------------
    exec sql
      select PA_APPROVED_AUTH_CNT, PA_DECLINED_AUTH_CNT
        into :remApp, :remDec
        from CARDDEMO.PAUTSUM where PA_ACCT_ID = :acctNum;
    if remApp <= 0 and remDec <= 0;
      exec sql delete from CARDDEMO.PAUTSUM where PA_ACCT_ID = :acctNum;
      sumDeleted += 1;
    endif;

    exec sql commit;
  enddo;
  exec sql close cSum;

  put('# SUMMARY REC DELETED  :' + %char(sumDeleted));
  put('# DETAILS REC DELETED  :' + %char(dtlDeleted));
  put('END OF EXECUTION OF PROGRAM CBPAUP0C');

  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
