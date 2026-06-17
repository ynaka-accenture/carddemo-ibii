**FREE
// ===========================================================================
//  Program     : COUSR00C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COUSR00C.cbl  (CICS user list, txn CU00, admin)
//  Function    : List USRSEC users, 10 rows per page, optional start-from User
//                ID, F7/F8 paging, select 'U' to update (COUSR02C) or 'D' to
//                delete (COUSR03C).
//
//  z/OS -> IBM i  (same keyed-paging idiom as COTRN00C / COCRDLIC)
//    STARTBR(USRIDIN)/READNEXT/READPREV -> SQL cursors over SEC_USR_ID
//    BMS 10 occurs rows                 -> subfile USRSFL (SFLPAG 10)
// ===========================================================================

ctl-opt main(COUSR00C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COUSR00 workstn indds(dspInd) sfile(USRSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-pr COUSR02C extpgm('COUSR02C'); ca likeds(cdemo_commarea_t); end-pr;
dcl-pr COUSR03C extpgm('COUSR03C'); ca likeds(cdemo_commarea_t); end-pr;

dcl-proc COUSR00C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
    bkwdKey ind pos(7);
    fwdKey  ind pos(8);
  end-ds;

  dcl-c MAXLINES 10;
  dcl-s rrn      packed(3:0);
  dcl-s page     packed(8:0) inz(1);
  dcl-s firstKey char(8);
  dcl-s lastKey  char(8);
  dcl-s startKey char(8);
  dcl-s hasNext  ind;

  dcl-ds line qualified dim(11);
    usrId char(8);
    fname char(20);
    lname char(20);
    utype char(1);
  end-ds;
  dcl-s cnt int(5);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CU00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (List Users)';
  PGMNAME = 'COUSR00C';

  startKey = *loval;
  load_page('F');

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    PAGENUM = page;
    write_subfile();
    exfmt USRCTL;
    if dspInd.exitKey;
      leave;
    endif;

    select;
    when dspInd.fwdKey;
      if hasNext;
        page += 1;
        startKey = lastKey;
        load_page('A');
      else;
        ERRMSG = 'Already on the last page.';
      endif;
    when dspInd.bkwdKey;
      if page > 1;
        page -= 1;
        load_page('B');
      else;
        ERRMSG = 'Already on the first page.';
      endif;
    other;
      if not handle_select();
        if USRIDIN <> *blanks;
          startKey = USRIDIN;
        else;
          startKey = *loval;
        endif;
        page = 1;
        load_page('F');
      endif;
    endsl;
  enddo;

  return;

  // =========================================================================
  dcl-proc load_page;
    dcl-pi *n; dir char(1) const; end-pi;
    dcl-s i int(5);
    dcl-s anchor char(8);

    cnt = 0; hasNext = *off;

    if dir = 'F' or dir = 'A';
      anchor = startKey;
      if dir = 'F';
        exec sql
          declare uF cursor for
            select SEC_USR_ID, SEC_USR_FNAME, SEC_USR_LNAME, SEC_USR_TYPE
              from CARDDEMO.USRSEC
             where SEC_USR_ID >= :anchor
             order by SEC_USR_ID asc fetch first 11 rows only;
        exec sql open uF;
      else;
        exec sql
          declare uA cursor for
            select SEC_USR_ID, SEC_USR_FNAME, SEC_USR_LNAME, SEC_USR_TYPE
              from CARDDEMO.USRSEC
             where SEC_USR_ID > :anchor
             order by SEC_USR_ID asc fetch first 11 rows only;
        exec sql open uA;
      endif;
      dow cnt < 11;
        if dir = 'F';
          exec sql fetch uF into :line(cnt+1).usrId, :line(cnt+1).fname,
                                 :line(cnt+1).lname, :line(cnt+1).utype;
        else;
          exec sql fetch uA into :line(cnt+1).usrId, :line(cnt+1).fname,
                                 :line(cnt+1).lname, :line(cnt+1).utype;
        endif;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      if dir = 'F'; exec sql close uF; else; exec sql close uA; endif;
      if cnt = 11;
        hasNext = *on;
        cnt = MAXLINES;
      endif;
    else;
      anchor = firstKey;
      exec sql
        declare uB cursor for
          select SEC_USR_ID, SEC_USR_FNAME, SEC_USR_LNAME, SEC_USR_TYPE
            from CARDDEMO.USRSEC
           where SEC_USR_ID < :anchor
           order by SEC_USR_ID desc fetch first 10 rows only;
      exec sql open uB;
      dow cnt < MAXLINES;
        exec sql fetch uB into :line(MAXLINES-cnt).usrId,
                               :line(MAXLINES-cnt).fname,
                               :line(MAXLINES-cnt).lname,
                               :line(MAXLINES-cnt).utype;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close uB;
      if cnt < MAXLINES and cnt > 0;
        for i = 1 to cnt;
          line(i) = line(MAXLINES-cnt+i);
        endfor;
      endif;
      hasNext = *on;
    endif;

    if cnt > 0;
      firstKey = line(1).usrId;
      lastKey  = line(cnt).usrId;
    endif;
  end-proc;

  // =========================================================================
  dcl-proc write_subfile;
    dcl-s i int(5);
    *in30 = *off; *in31 = *off;
    write USRCTL;
    rrn = 0;
    for i = 1 to cnt;
      rrn += 1;
      USRSEL = ' ';
      USRID  = line(i).usrId;
      FNAME  = line(i).fname;
      LNAME  = line(i).lname;
      UTYPE  = line(i).utype;
      write USRSFL;
    endfor;
    *in30 = (rrn > 0);
    *in31 = *on;
    *in32 = hasNext;
    ROW = 1;
  end-proc;

  // =========================================================================
  //  Single-select : 'U' update (COUSR02C) / 'D' delete (COUSR03C)
  // =========================================================================
  dcl-proc handle_select;
    dcl-pi *n ind end-pi;
    dcl-s nSel int(5) inz(0);
    dcl-s selAct char(1);
    dcl-s selUsr char(8);

    rrn = 0;
    dow '1' = '1';
      rrn += 1;
      read USRSFL;
      if %eof(COUSR00);
        leave;
      endif;
      if USRSEL = 'U' or USRSEL = 'u' or USRSEL = 'D' or USRSEL = 'd';
        nSel += 1;
        selAct = %xlate('ud':'UD':USRSEL);
        selUsr = USRID;
      elseif USRSEL <> ' ';
        ERRMSG = 'Invalid selection. Use U to update or D to delete.';
        return *on;
      endif;
    enddo;

    if nSel = 0;
      return *off;
    endif;
    if nSel > 1;
      ERRMSG = 'Please select only one user.';
      return *on;
    endif;

    commarea.fromProgram = 'COUSR00C';
    commarea.selUserId   = selUsr;                 // CDEMO-CU00-USR-SELECTED
    if selAct = 'U';
      commarea.toProgram = 'COUSR02C';
      COUSR02C(commarea);
    else;
      commarea.toProgram = 'COUSR03C';
      COUSR03C(commarea);
    endif;
    return *on;
  end-proc;

end-proc;
