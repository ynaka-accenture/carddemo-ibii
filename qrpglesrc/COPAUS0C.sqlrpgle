**FREE
// ===========================================================================
//  Program     : COPAUS0C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-authorization-ims-db2-mq/cbl/COPAUS0C.cbl
//  Function    : Summary view of authorization messages. Enter an account id;
//                list its pending authorization detail rows (PAUTDTL under the
//                PAUTSUM root), 5 per page, with F7/F8 paging. Select 'S' to
//                drill into the detail view (COPAUS1C).
//
//  z/OS -> IBM i
//    IMS DL/I GU/GN over PAUTDTL child segs  -> SQL cursor over PAUTDTL
//        ordered by the composite key (date_9c, time_9c)
//    BMS 5 occurs rows + saved-key paging    -> subfile (SFLPAG 5), keyed
//        forward/backward paging on the composite key
//    XCTL COPAUS1C                            -> dynamic CALLP, key in commarea
// ===========================================================================

ctl-opt main(COPAUS0C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COPAUS0 workstn indds(dspInd) sfile(PAUSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-pr COPAUS1C extpgm('COPAUS1C'); ca likeds(cdemo_commarea_t); end-pr;

dcl-proc COPAUS0C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
    bkwdKey ind pos(7);
    fwdKey  ind pos(8);
  end-ds;

  dcl-c MAXLINES 5;
  dcl-s rrn   packed(3:0);
  dcl-s page  packed(8:0) inz(0);
  dcl-s acctNum packed(11:0);
  dcl-s hasNext ind;
  // composite-key anchors (date_9c, time_9c)
  dcl-s firstD packed(5:0); dcl-s firstT packed(9:0);
  dcl-s lastD  packed(5:0); dcl-s lastT  packed(9:0);
  dcl-s anchorD packed(5:0); dcl-s anchorT packed(9:0);

  dcl-ds line qualified dim(6);
    d9   packed(5:0);
    t9   packed(9:0);
    amt  packed(12:2);
    resp char(2);
    matc char(1);
    frd  char(1);
    odt  char(6);
    otm  char(6);
  end-ds;
  dcl-s cnt int(5) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CP00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Pending Auth Summary)';
  PGMNAME = 'COPAUS0C';
  if commarea.acctId > 0;
    ACCTID  = %char(commarea.acctId);
    acctNum = commarea.acctId;
    page = 1; anchorD = 0; anchorT = 0;
    load_page('F');
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    PAGENUM = page;
    ERRMSG = ' ';
    write_subfile();
    exfmt PAUCTL;
    if dspInd.exitKey;
      leave;
    endif;

    select;
    when dspInd.fwdKey;
      if acctNum = 0;
        ERRMSG = 'Enter an account id and press Enter first.';
      elseif hasNext;
        page += 1; anchorD = lastD; anchorT = lastT; load_page('A');
      else;
        ERRMSG = 'You are already at the bottom of the page...';
      endif;
    when dspInd.bkwdKey;
      if page > 1;
        page -= 1; load_page('B');
      else;
        ERRMSG = 'You are already at the top of the page...';
      endif;
    other;
      if not handle_select();
        if ACCTID = *blanks or %check('0123456789':%trim(ACCTID)) > 0;
          ERRMSG = 'Account ID must be numeric.';
        else;
          acctNum = %dec(ACCTID:11:0);
          page = 1; anchorD = 0; anchorT = 0;
          load_page('F');
          if cnt = 0;
            ERRMSG = 'No pending authorizations for this account.';
          endif;
        endif;
      endif;
    endsl;
  enddo;

  return;

  // =========================================================================
  dcl-proc load_page;
    dcl-pi *n; dir char(1) const; end-pi;
    dcl-s i int(5);
    cnt = 0; hasNext = *off;

    if dir = 'F' or dir = 'A';
      exec sql
        declare pF cursor for
          select PA_AUTH_DATE_9C, PA_AUTH_TIME_9C, PA_APPROVED_AMT,
                 PA_AUTH_RESP_CODE, PA_MATCH_STATUS, PA_AUTH_FRAUD,
                 PA_AUTH_ORIG_DATE, PA_AUTH_ORIG_TIME
            from CARDDEMO.PAUTDTL
           where PA_ACCT_ID = :acctNum
             and ( PA_AUTH_DATE_9C > :anchorD
                or (PA_AUTH_DATE_9C = :anchorD
                    and PA_AUTH_TIME_9C > :anchorT) )
           order by PA_AUTH_DATE_9C, PA_AUTH_TIME_9C
           fetch first 6 rows only;
      exec sql open pF;
      dow cnt < 6;
        exec sql fetch pF into :line(cnt+1).d9, :line(cnt+1).t9,
              :line(cnt+1).amt, :line(cnt+1).resp, :line(cnt+1).matc,
              :line(cnt+1).frd, :line(cnt+1).odt, :line(cnt+1).otm;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close pF;
      if cnt = 6;
        hasNext = *on; cnt = MAXLINES;
      endif;
    else;                                          // backward from firstKey
      exec sql
        declare pB cursor for
          select PA_AUTH_DATE_9C, PA_AUTH_TIME_9C, PA_APPROVED_AMT,
                 PA_AUTH_RESP_CODE, PA_MATCH_STATUS, PA_AUTH_FRAUD,
                 PA_AUTH_ORIG_DATE, PA_AUTH_ORIG_TIME
            from CARDDEMO.PAUTDTL
           where PA_ACCT_ID = :acctNum
             and ( PA_AUTH_DATE_9C < :firstD
                or (PA_AUTH_DATE_9C = :firstD
                    and PA_AUTH_TIME_9C < :firstT) )
           order by PA_AUTH_DATE_9C desc, PA_AUTH_TIME_9C desc
           fetch first 5 rows only;
      exec sql open pB;
      dow cnt < MAXLINES;
        exec sql fetch pB into :line(MAXLINES-cnt).d9, :line(MAXLINES-cnt).t9,
              :line(MAXLINES-cnt).amt, :line(MAXLINES-cnt).resp,
              :line(MAXLINES-cnt).matc, :line(MAXLINES-cnt).frd,
              :line(MAXLINES-cnt).odt, :line(MAXLINES-cnt).otm;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close pB;
      if cnt < MAXLINES and cnt > 0;
        for i = 1 to cnt;
          line(i) = line(MAXLINES-cnt+i);
        endfor;
      endif;
      hasNext = *on;
    endif;

    if cnt > 0;
      firstD = line(1).d9;   firstT = line(1).t9;
      lastD  = line(cnt).d9; lastT  = line(cnt).t9;
    endif;
  end-proc;

  // =========================================================================
  dcl-proc write_subfile;
    dcl-s i int(5);
    *in30 = *off; *in31 = *off;
    write PAUCTL;
    rrn = 0;
    for i = 1 to cnt;
      rrn += 1;
      PSEL = ' ';
      PAUDATE = %char(line(i).d9);
      PAUTIME = %char(line(i).t9);
      PAUAMT  = %editc(line(i).amt:'N');
      PAURESP = line(i).resp;
      PAUMATCH = line(i).matc;
      PAUFRAUD = line(i).frd;
      write PAUSFL;
    endfor;
    *in30 = (rrn > 0);
    *in31 = *on;
    *in32 = hasNext;
    ROW = 1;
  end-proc;

  // =========================================================================
  //  'S' select -> COPAUS1C detail (carry the composite key via commarea)
  // =========================================================================
  dcl-proc handle_select;
    dcl-pi *n ind end-pi;
    dcl-s nSel int(5) inz(0);
    dcl-s selIx int(5);
    dcl-s i int(5);

    rrn = 0;
    for i = 1 to cnt;
      rrn += 1;
      read PAUSFL;
      if %eof(COPAUS0);
        leave;
      endif;
      if PSEL = 'S' or PSEL = 's';
        nSel += 1; selIx = i;
      elseif PSEL <> ' ';
        ERRMSG = 'Invalid selection. Use S to view detail.';
        return *on;
      endif;
    endfor;

    if nSel = 0;
      return *off;
    endif;
    if nSel > 1;
      ERRMSG = 'Please select only one authorization.';
      return *on;
    endif;

    commarea.fromProgram = 'COPAUS0C';
    commarea.acctId      = acctNum;
    commarea.selAuthDate = line(selIx).d9;
    commarea.selAuthTime = line(selIx).t9;
    commarea.toProgram   = 'COPAUS1C';
    COPAUS1C(commarea);
    return *on;
  end-proc;

end-proc;
