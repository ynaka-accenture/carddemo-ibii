**FREE
// ===========================================================================
//  Program     : CSUTLDTC  (IBM i / RPGLE faithful port)
//  Source COBOL: app/cbl/CSUTLDTC.cbl   (LE CEEDAYS date-validation utility)
//  Function    : Callable utility. Validate a date string against a format and
//                return a descriptive result. Interface preserved:
//                  P1  date    char(10)  (in)   e.g. '2024-01-31'
//                  P2  format  char(10)  (in)   e.g. 'YYYY-MM-DD'
//                  P3  result  char(80)  (out)  severity+msgno+text+date+fmt
//
//  z/OS -> IBM i
//    CEEDAYS + feedback code  ->  %date(...) under monitor, with light reason
//                                 analysis to reproduce the COBOL result texts.
//    Result text values are kept identical ('Date is valid', 'Invalid month',
//    'Nonnumeric data', 'Date is invalid', ...).
// ===========================================================================

ctl-opt option(*srcstmt:*nodebugio) dftactgrp(*no) actgrp('CARDDEMO');

dcl-pr CSUTLDTC extpgm('CSUTLDTC');
  inDate   char(10) const;
  inFormat char(10) const;
  outResult char(80);
end-pr;

dcl-proc CSUTLDTC;
  dcl-pi *n;
    inDate    char(10) const;
    inFormat  char(10) const;
    outResult char(80);
  end-pi;

  dcl-ds msg qualified;
    severity char(4) inz('0000');
    msgNo    char(4) inz('0000');
    result   char(15);
    dateTxt  char(10);
    fmtTxt   char(10);
  end-ds;

  dcl-s yyyy int(5);
  dcl-s mm   int(5);
  dcl-s dd   int(5);
  dcl-s isoStr char(10);
  dcl-s d    date;

  msg.dateTxt = inDate;
  msg.fmtTxt  = inFormat;

  // ----- map the format picture to YYYY MM DD positions ------------------
  // Supported pictures: YYYY-MM-DD, YYYY/MM/DD, MM/DD/YYYY, DD/MM/YYYY,
  // YYYYMMDD (the set CardDemo uses). Default assumes YYYY-MM-DD.
  select;
  when %scan('YYYY-MM-DD':inFormat) = 1 or %scan('YYYY/MM/DD':inFormat) = 1;
    yyyy = num(%subst(inDate:1:4));
    mm   = num(%subst(inDate:6:2));
    dd   = num(%subst(inDate:9:2));
  when %scan('MM/DD/YYYY':inFormat) = 1 or %scan('MM-DD-YYYY':inFormat) = 1;
    mm   = num(%subst(inDate:1:2));
    dd   = num(%subst(inDate:4:2));
    yyyy = num(%subst(inDate:7:4));
  when %scan('DD/MM/YYYY':inFormat) = 1 or %scan('DD-MM-YYYY':inFormat) = 1;
    dd   = num(%subst(inDate:1:2));
    mm   = num(%subst(inDate:4:2));
    yyyy = num(%subst(inDate:7:4));
  when %scan('YYYYMMDD':inFormat) = 1;
    yyyy = num(%subst(inDate:1:4));
    mm   = num(%subst(inDate:5:2));
    dd   = num(%subst(inDate:7:2));
  other;
    msg.result = 'Bad Pic String ';
    fail();
    return;
  endsl;

  // ----- nonnumeric / range checks (reproduce CEEDAYS reason texts) -------
  if yyyy < 0 or mm < 0 or dd < 0;
    msg.result = 'Nonnumeric data'; fail(); return;
  endif;
  if mm < 1 or mm > 12;
    msg.result = 'Invalid month  '; fail(); return;
  endif;
  if yyyy = 0;
    msg.result = 'YearInEra is 0 '; fail(); return;
  endif;

  // ----- full validity via %date (catches day-in-month, leap years) -------
  isoStr = %right('0000' + %char(yyyy) : 4) + '-'
         + %right('00' + %char(mm) : 2) + '-'
         + %right('00' + %char(dd) : 2);
  monitor;
    d = %date(isoStr:*iso);
    msg.severity = '0000';
    msg.result   = 'Date is valid';
  on-error;
    msg.result = 'Date is invalid';
    fail();
    return;
  endmonitor;

  outResult = msg;
  return;

  // numeric parse with blank/space tolerance; -1 marks nonnumeric
  dcl-proc num;
    dcl-pi *n int(5); s char(4) const; end-pi;
    dcl-s t char(4);
    t = %xlate(' ':'0':s);
    if %check('0123456789':%trim(s)) > 0;
      return -1;
    endif;
    return %int(t);
  end-proc;

  dcl-proc fail;
    msg.severity = '0012';
    msg.msgNo    = '0000';
    outResult = msg;
  end-proc;

end-proc;
