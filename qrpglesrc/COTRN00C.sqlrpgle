**FREE
// ===========================================================================
//  Program     : COTRN00C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COTRN00C.cbl  (CICS transaction list, txn CT00)
//  Function    : Browse TRANSACT, 10 rows per page, optional start-from Tran
//                ID, F7/F8 paging, select 'S' to view a transaction (COTRN01C).
//
//  z/OS -> IBM i
//    STARTBR(TRNIDIN)/READNEXT/READPREV -> keyed SQL cursors over TRAN_ID
//        forward : TRAN_ID >= :startKey ORDER BY TRAN_ID FETCH FIRST 11
//                  (11th row peeked = NEXT-PAGE-YES)
//        backward: TRAN_ID <  :firstKey ORDER BY TRAN_ID DESC FETCH FIRST 10
//    BMS 10 occurs rows -> subfile TRNSFL (SFLPAG 10)
//    Tran date  : first 10 chars of TRAN_ORIG_TS (YYYY-MM-DD)
// ===========================================================================

ctl-opt main(COTRN00C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COTRN00 workstn indds(dspInd) sfile(TRNSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-pr COTRN01C extpgm('COTRN01C'); ca likeds(cdemo_commarea_t); end-pr;

dcl-proc COTRN00C;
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
  dcl-s firstKey char(16);
  dcl-s lastKey  char(16);
  dcl-s startKey char(16);
  dcl-s hasNext  ind;

  dcl-ds line qualified dim(11);
    tranId char(16);
    tdate  char(10);
    tdesc  char(100);
    tamt   packed(11:2);
  end-ds;
  dcl-s cnt int(5);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CT00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Transaction List)';
  PGMNAME = 'COTRN00C';

  startKey = *loval;
  load_page('F');

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    PAGENUM = page;
    write_subfile();
    exfmt TRNCTL;
    if dspInd.exitKey;
      leave;
    endif;

    select;
    when dspInd.fwdKey;
      if hasNext;
        page += 1;
        startKey = lastKey;                       // strictly-after handled below
        load_page('A');                           // after lastKey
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
      // ENTER : a selection, or (re)start the browse from TRNIDIN
      if not handle_select();
        if TRNIDIN <> *blanks;
          startKey = TRNIDIN;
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
  //  Load a page. dir: 'F' from startKey (>=), 'A' after lastKey (>),
  //                     'B' before firstKey (desc)
  // =========================================================================
  dcl-proc load_page;
    dcl-pi *n; dir char(1) const; end-pi;
    dcl-s i int(5);
    dcl-s anchor char(16);

    cnt = 0; hasNext = *off;

    if dir = 'F' or dir = 'A';
      anchor = startKey;
      if dir = 'F';
        exec sql
          declare cF cursor for
            select TRAN_ID, TRAN_ORIG_TS, TRAN_DESC, TRAN_AMT
              from CARDDEMO.TRANSACT
             where TRAN_ID >= :anchor
             order by TRAN_ID asc
             fetch first 11 rows only;
        exec sql open cF;
      else;
        exec sql
          declare cA cursor for
            select TRAN_ID, TRAN_ORIG_TS, TRAN_DESC, TRAN_AMT
              from CARDDEMO.TRANSACT
             where TRAN_ID > :anchor
             order by TRAN_ID asc
             fetch first 11 rows only;
        exec sql open cA;
      endif;

      dow cnt < 11;
        if dir = 'F';
          exec sql fetch cF into :line(cnt+1).tranId, :line(cnt+1).tdate,
                                 :line(cnt+1).tdesc, :line(cnt+1).tamt;
        else;
          exec sql fetch cA into :line(cnt+1).tranId, :line(cnt+1).tdate,
                                 :line(cnt+1).tdesc, :line(cnt+1).tamt;
        endif;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      if dir = 'F'; exec sql close cF; else; exec sql close cA; endif;

      if cnt = 11;
        hasNext = *on;
        cnt = MAXLINES;
      endif;

    else;                                          // 'B' backward
      anchor = firstKey;
      exec sql
        declare cB cursor for
          select TRAN_ID, TRAN_ORIG_TS, TRAN_DESC, TRAN_AMT
            from CARDDEMO.TRANSACT
           where TRAN_ID < :anchor
           order by TRAN_ID desc
           fetch first 10 rows only;
      exec sql open cB;
      dow cnt < MAXLINES;
        exec sql fetch cB into :line(MAXLINES-cnt).tranId,
                               :line(MAXLINES-cnt).tdate,
                               :line(MAXLINES-cnt).tdesc,
                               :line(MAXLINES-cnt).tamt;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close cB;
      if cnt < MAXLINES and cnt > 0;
        for i = 1 to cnt;
          line(i) = line(MAXLINES-cnt+i);
        endfor;
      endif;
      hasNext = *on;
    endif;

    if cnt > 0;
      firstKey = line(1).tranId;
      lastKey  = line(cnt).tranId;
    endif;
  end-proc;

  // =========================================================================
  dcl-proc write_subfile;
    dcl-s i int(5);
    *in30 = *off; *in31 = *off;
    write TRNCTL;
    rrn = 0;
    for i = 1 to cnt;
      rrn += 1;
      TRNSEL = ' ';
      TRNID  = line(i).tranId;
      TDATE  = %subst(line(i).tdate:1:10);
      TDESC  = %subst(line(i).tdesc:1:26);
      TAMT   = %editc(line(i).tamt:'N');
      write TRNSFL;
    endfor;
    *in30 = (rrn > 0);
    *in31 = *on;
    *in32 = hasNext;
    ROW = 1;
  end-proc;

  // =========================================================================
  //  Single-select 'S' -> view transaction (COTRN01C)
  // =========================================================================
  dcl-proc handle_select;
    dcl-pi *n ind end-pi;
    dcl-s nSel int(5) inz(0);
    dcl-s selId char(16);

    rrn = 0;
    dow '1' = '1';
      rrn += 1;
      read TRNSFL;
      if %eof(COTRN00);
        leave;
      endif;
      if TRNSEL = 'S' or TRNSEL = 's';
        nSel += 1;
        selId = TRNID;
      elseif TRNSEL <> ' ';
        ERRMSG = 'Invalid selection. Use S to view.';
        return *on;
      endif;
    enddo;

    if nSel = 0;
      return *off;
    endif;
    if nSel > 1;
      ERRMSG = 'Please select only one transaction to view.';
      return *on;
    endif;

    commarea.fromProgram = 'COTRN00C';
    commarea.toProgram   = 'COTRN01C';
    commarea.selTranId   = selId;                 // CDEMO-CT00-TRN-SELECTED
    COTRN01C(commarea);
    return *on;
  end-proc;

end-proc;
