**FREE
// ===========================================================================
//  Program     : COCRDLIC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COCRDLIC.cbl  (CICS card list, txn CCLI, 7 rows/page)
//  Function    : Browse CARDDAT, optionally filtered by account and/or card
//                number, 7 rows per page, F7/F8 paging, with a select column
//                ('S' view -> COCRDSLC, 'U' update -> COCRDUPC). Only one row
//                may be selected per the COBOL rule.
//
//  z/OS -> IBM i
//    STARTBR / READNEXT / READPREV  -> keyed SQL cursors:
//       forward : CARD_NUM > :lastKey  ORDER BY CARD_NUM  FETCH FIRST 8
//                 (the 8th row peeked = CA-NEXT-PAGE-EXISTS)
//       backward: CARD_NUM < :firstKey ORDER BY CARD_NUM DESC FETCH FIRST 7
//                 then reversed for display (= READPREV)
//    Account filter -> additional predicate via CARDXREF/CARD_ACCT_ID.
//    BMS 7 occurs rows -> subfile CRDSFL (SFLPAG 7).
// ===========================================================================

ctl-opt main(COCRDLIC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COCRDLI workstn indds(dspInd) sfile(CRDSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-pr COCRDSLC extpgm('COCRDSLC'); ca likeds(cdemo_commarea_t); end-pr;
dcl-pr COCRDUPC extpgm('COCRDUPC'); ca likeds(cdemo_commarea_t); end-pr;

dcl-proc COCRDLIC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);                          // F3
    bkwdKey ind pos(7);                          // F7
    fwdKey  ind pos(8);                          // F8
  end-ds;

  dcl-c MAXLINES 7;
  dcl-s rrn      packed(3:0);
  dcl-s page     packed(3:0) inz(1);
  dcl-s firstKey char(16);                       // first card on current page
  dcl-s lastKey  char(16);                       // last card on current page
  dcl-s hasNext  ind;

  // filters
  dcl-s fAcct    packed(11:0);
  dcl-s fAcctOn  ind;
  dcl-s fCard    char(16);
  dcl-s fCardOn  ind;

  // page buffer (so we can capture first/last keys + count)
  dcl-ds line qualified dim(8);
    cardNum char(16);
    acctId  packed(11:0);
    status  char(1);
  end-ds;
  dcl-s cnt int(5);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CCLI';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Card List)';
  PGMNAME = 'COCRDLIC';
  if commarea.acctId > 0;
    ACCTSID = %char(commarea.acctId);
  endif;

  load_page('F');                                // initial forward from start

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    PAGENO  = page;
    write_subfile();
    exfmt CRDCTL;
    if dspInd.exitKey;
      leave;
    endif;

    if not edit_filters();
      iter;                                       // ERRMSG set
    endif;

    select;
    when dspInd.fwdKey;
      if hasNext;
        page += 1;
        load_page('F');
      else;
        INFOMSG = 'Already on the last page.';
      endif;
    when dspInd.bkwdKey;
      if page > 1;
        page -= 1;
        load_page('B');
      else;
        INFOMSG = 'Already on the first page.';
      endif;
    other;
      // ENTER : either a selection, or (re)apply filters from page 1
      if not handle_select();
        page = 1;
        load_page('F');
      endif;
    endsl;
  enddo;

  return;

  // =========================================================================
  //  Validate the account / card filters (blank allowed)
  // =========================================================================
  dcl-proc edit_filters;
    dcl-pi *n ind end-pi;
    fAcctOn = *off; fCardOn = *off;
    if ACCTSID <> *blanks;
      if %check('0123456789':%trim(ACCTSID)) > 0;
        ERRMSG = 'Account filter must be an 11 digit number'; return *off;
      endif;
      fAcct = %dec(ACCTSID:11:0); fAcctOn = *on;
    endif;
    if CARDSID <> *blanks;
      if %check('0123456789':%trim(CARDSID)) > 0
         or %len(%trim(CARDSID)) <> 16;
        ERRMSG = 'Card filter must be a 16 digit number'; return *off;
      endif;
      fCard = CARDSID; fCardOn = *on;
    endif;
    return *on;
  end-proc;

  // =========================================================================
  //  Load one page (dir 'F' forward from lastKey / 'B' backward from firstKey)
  // =========================================================================
  dcl-proc load_page;
    dcl-pi *n; dir char(1) const; end-pi;
    dcl-s i int(5);
    dcl-s anchorF char(16);
    dcl-s anchorB char(16);

    cnt = 0; hasNext = *off;

    if dir = 'F';
      // forward: cards strictly greater than the current page's last key
      if page <= 1;
        anchorF = *loval;                         // start of file (low values)
      else;
        anchorF = lastKey;
      endif;
      exec sql
        declare cF cursor for
          select CARD_NUM, CARD_ACCT_ID, CARD_ACTIVE_STATUS
            from CARDDEMO.CARDDAT
           where CARD_NUM > :anchorF
             and (:fAcctOn = '0' or CARD_ACCT_ID = :fAcct)
             and (:fCardOn = '0' or CARD_NUM     = :fCard)
           order by CARD_NUM asc
           fetch first 8 rows only;
      exec sql open cF;
      dow cnt < 8;
        exec sql fetch cF into :line(cnt+1).cardNum,
                               :line(cnt+1).acctId,
                               :line(cnt+1).status;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close cF;
      if cnt = 8;                                 // 8th row = next page exists
        hasNext = *on;
        cnt = MAXLINES;                           // display only 7
      endif;

    else;
      // backward: cards strictly less than current first key, descending
      anchorB = firstKey;
      exec sql
        declare cB cursor for
          select CARD_NUM, CARD_ACCT_ID, CARD_ACTIVE_STATUS
            from CARDDEMO.CARDDAT
           where CARD_NUM < :anchorB
             and (:fAcctOn = '0' or CARD_ACCT_ID = :fAcct)
             and (:fCardOn = '0' or CARD_NUM     = :fCard)
           order by CARD_NUM desc
           fetch first 7 rows only;
      exec sql open cB;
      dow cnt < MAXLINES;
        exec sql fetch cB into :line(MAXLINES-cnt).cardNum,
                               :line(MAXLINES-cnt).acctId,
                               :line(MAXLINES-cnt).status;
        if sqlstate = '02000'; leave; endif;
        cnt += 1;
      enddo;
      exec sql close cB;
      // shift to the front if fewer than 7 came back
      if cnt < MAXLINES and cnt > 0;
        for i = 1 to cnt;
          line(i) = line(MAXLINES-cnt+i);
        endfor;
      endif;
      hasNext = *on;                              // came from a later page
    endif;

    if cnt > 0;
      firstKey = line(1).cardNum;
      lastKey  = line(cnt).cardNum;
    endif;
  end-proc;

  // =========================================================================
  //  Build the subfile from the page buffer
  // =========================================================================
  dcl-proc write_subfile;
    dcl-s i int(5);
    *in30 = *off; *in31 = *off;
    write CRDCTL;                                 // SFLCLR (N30)
    rrn = 0;
    for i = 1 to cnt;
      rrn += 1;
      CRDSEL = ' ';
      ACCTNO = %char(line(i).acctId);
      CRDNUM = line(i).cardNum;
      CRDSTS = line(i).status;
      write CRDSFL;
    endfor;
    *in30 = (rrn > 0);                            // SFLDSP
    *in31 = *on;                                  // SFLDSPCTL
    *in32 = hasNext;                              // SFLEND(*MORE)
    ROW = 1;
  end-proc;

  // =========================================================================
  //  Read selections back; enforce single-select; route (XCTL)
  //  Returns *on if a selection was actioned (so we don't reload page 1).
  // =========================================================================
  dcl-proc handle_select;
    dcl-pi *n ind end-pi;
    dcl-s i int(5);
    dcl-s nSel int(5) inz(0);
    dcl-s selAct char(1);
    dcl-s selCard char(16);
    dcl-s selAcct packed(11:0);

    rrn = 0;
    dow '1' = '1';
      rrn += 1;
      read CRDSFL;
      if %eof(COCRDLI);
        leave;
      endif;
      if CRDSEL = 'S' or CRDSEL = 's' or CRDSEL = 'U' or CRDSEL = 'u';
        nSel  += 1;
        selAct = %xlate('su':'SU':CRDSEL);
        selCard = CRDNUM;
        selAcct = %dec(ACCTNO:11:0);
      elseif CRDSEL <> ' ';
        ERRMSG = 'Invalid selection. Use S to view or U to update.';
        return *on;
      endif;
    enddo;

    if nSel = 0;
      return *off;                                // no selection -> treat ENTER as filter
    endif;
    if nSel > 1;
      ERRMSG = 'PLEASE SELECT ONLY ONE RECORD TO VIEW OR UPDATE';
      return *on;
    endif;

    commarea.fromProgram = 'COCRDLIC';
    commarea.cardNum = %dec(selCard:16:0);
    commarea.acctId  = selAcct;
    if selAct = 'S';
      commarea.toProgram = 'COCRDSLC';
      COCRDSLC(commarea);
    else;
      commarea.toProgram = 'COCRDUPC';
      COCRDUPC(commarea);
    endif;
    return *on;
  end-proc;

end-proc;
