**FREE
// ===========================================================================
//  Program     : COTRTLIC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-transaction-type-db2/cbl/COTRTLIC.cbl
//  Function    : Transaction Type list (admin menu option 5). List TRANTYPE
//                rows, 7 per page, optional start-from type, F7/F8 paging,
//                select 'U' to update or 'D' to delete via COTRTUPC.
//
//  z/OS -> IBM i  (same keyed-paging idiom as COUSR00C / COTRN00C)
//    DB2 cursor over TRANTYPE  -> SQL cursor ordered by TRAN_TYPE
//    BMS 7 occurs rows         -> subfile TRTSFL (SFLPAG 7)
//    XCTL COTRTUPC             -> dynamic CALLP, selected type via commarea
// ===========================================================================

ctl-opt main(COTRTLIC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COTRTLI workstn indds(dspInd) sfile(TRTSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-pr COTRTUPC extpgm('COTRTUPC'); ca likeds(cdemo_commarea_t); end-pr;

dcl-proc COTRTLIC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
    bkwdKey ind pos(7);
    fwdKey  ind pos(8);
  end-ds;

  dcl-c MAXLINES 7;
  dcl-s rrn      packed(3:0);
  dcl-s page     packed(8:0) inz(1);
  dcl-s firstKey char(2);
  dcl-s lastKey  char(2);
  dcl-s startKey char(2);
  dcl-s hasNext  ind;

  dcl-ds line qualified dim(8);
    typ  char(2);
    desc char(50);
  end-ds;
  dcl-s cnt int(5);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CT4L';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Transaction Type List)';
  PGMNAME = 'COTRTLIC';

  startKey = *loval;
  load_page('F');

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    PAGENO = page;
    write_subfile();
    exfmt TRTCTL;
    if dspInd.exitKey;
      leave;
    endif;

    select;
    when dspInd.fwdKey;
      if hasNext;
        page += 1; startKey = lastKey; load_page('A');
      else;
        ERRMSG = 'Already on the last page.';
      endif;
    when dspInd.bkwdKey;
      if page > 1;
        page -= 1; load_page('B');
      else;
        ERRMSG = 'Already on the first page.';
      endif;
    other;
      if not handle_select();
        if TRTYPE <> *blanks;
          startKey = TRTYPE;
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
    cnt = 0; hasNext = *off;

    if dir = 'F' or dir = 'A';
      if dir = 'F';
        exec sql
          declare tF cursor for
            select TRAN_TYPE, TRAN_TYPE_DESC from CARDDEMO.TRANTYPE
             where TRAN_TYPE >= :startKey
             order by TRAN_TYPE fetch first 8 rows only;
        exec sql open tF;
      else;
        exec sql
          declare tA cursor for
            select TRAN_TYPE, TRAN_TYPE_DESC from CARDDEMO.TRANTYPE
             where TRAN_TYPE > :startKey
             order by TRAN_TYPE fetch first 8 rows only;
        exec sql open tA;
      endif;
      dow cnt < 8;
        if dir = 'F';
          exec sql fetch tF into :line(cnt+1).typ, :line(cnt+1).desc;
        else;
          exec sql fetch tA into :line(cnt+1).typ, :line(cnt+1).desc;
        endif;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      if dir = 'F'; exec sql close tF; else; exec sql close tA; endif;
      if cnt = 8;
        hasNext = *on; cnt = MAXLINES;
      endif;
    else;
      exec sql
        declare tB cursor for
          select TRAN_TYPE, TRAN_TYPE_DESC from CARDDEMO.TRANTYPE
           where TRAN_TYPE < :firstKey
           order by TRAN_TYPE desc fetch first 7 rows only;
      exec sql open tB;
      dow cnt < MAXLINES;
        exec sql fetch tB into :line(MAXLINES-cnt).typ, :line(MAXLINES-cnt).desc;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close tB;
      if cnt < MAXLINES and cnt > 0;
        for i = 1 to cnt;
          line(i) = line(MAXLINES-cnt+i);
        endfor;
      endif;
      hasNext = *on;
    endif;

    if cnt > 0;
      firstKey = line(1).typ;
      lastKey  = line(cnt).typ;
    endif;
  end-proc;

  // =========================================================================
  dcl-proc write_subfile;
    dcl-s i int(5);
    *in30 = *off; *in31 = *off;
    write TRTCTL;
    rrn = 0;
    for i = 1 to cnt;
      rrn += 1;
      TRTSEL = ' ';
      TRTTYP = line(i).typ;
      TRTYPD = line(i).desc;
      write TRTSFL;
    endfor;
    *in30 = (rrn > 0);
    *in31 = *on;
    *in32 = hasNext;
    ROW = 1;
  end-proc;

  // =========================================================================
  dcl-proc handle_select;
    dcl-pi *n ind end-pi;
    dcl-s nSel int(5) inz(0);
    dcl-s selAct char(1);
    dcl-s selTyp char(2);

    rrn = 0;
    dow '1' = '1';
      rrn += 1;
      read TRTSFL;
      if %eof(COTRTLI);
        leave;
      endif;
      if TRTSEL = 'U' or TRTSEL = 'u' or TRTSEL = 'D' or TRTSEL = 'd';
        nSel += 1;
        selAct = %xlate('ud':'UD':TRTSEL);
        selTyp = TRTTYP;
      elseif TRTSEL <> ' ';
        ERRMSG = 'Invalid selection. Use U to update or D to delete.';
        return *on;
      endif;
    enddo;

    if nSel = 0;
      return *off;
    endif;
    if nSel > 1;
      ERRMSG = 'Please select only one type.';
      return *on;
    endif;

    commarea.fromProgram = 'COTRTLIC';
    commarea.selTrtType  = selTyp;
    commarea.toProgram   = 'COTRTUPC';
    if selAct = 'U';
      commarea.pgmContext = 1;                     // update
    else;
      commarea.pgmContext = 2;                     // delete
    endif;
    COTRTUPC(commarea);
    return *on;
  end-proc;

end-proc;
