**FREE
// ===========================================================================
//  Program     : COCRDSLC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COCRDSLC.cbl  (CICS card view, txn CCDL)
//  Function    : Read a single CARDDAT record by card number and display name,
//                active status and expiry month/year. Optional account filter;
//                mandatory 16-digit card number.
//
//  z/OS -> IBM i
//    BMS COCRDSL                    -> DDS COCRDSL (EXFMT)
//    READ CARDDAT by card num       -> SELECT by CARD_NUM
//    Selection carried from COCRDLIC -> commarea.cardNum prefilled, auto-read
//    2210-EDIT-ACCOUNT / 2220-EDIT-CARD validation reproduced.
// ===========================================================================

ctl-opt main(COCRDSLC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COCRDSL workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COCRDSLC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
  end-ds;

  dcl-s acctNum  packed(11:0);
  dcl-s acctOn   ind;
  dcl-s cardNum  char(16);
  dcl-s autoRead ind;

  dcl-s dName    char(50);
  dcl-s dStatus  char(1);
  dcl-s dExpiry  char(10);
  dcl-s dAcctId  packed(11:0);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CCDL';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (View Card)';
  PGMNAME = 'COCRDSLC';
  FKEYS   = 'ENTER=Fetch  F3=Exit';

  // arriving from the card list with a selection -> prefill and auto-fetch
  if commarea.cardNum > 0;
    CARDSID = %editc(commarea.cardNum : 'X');
    if commarea.acctId > 0;
      ACCTSID = %char(commarea.acctId);
    endif;
    autoRead = *on;
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    if not autoRead;
      exfmt CCRDSLA;
      if dspInd.exitKey;
        leave;
      endif;
    endif;
    autoRead = *off;

    // ----- 2210-EDIT-ACCOUNT : optional, 11 digit if supplied -------------
    acctOn = *off;
    if ACCTSID <> *blanks and ACCTSID <> '*';
      if %check('0123456789':%trim(ACCTSID)) > 0;
        ERRMSG = 'ACCOUNT FILTER, IF SUPPLIED MUST BE A 11 DIGIT NUMBER';
        iter;
      endif;
      acctNum = %dec(ACCTSID:11:0);
      acctOn = *on;
    endif;

    // ----- 2220-EDIT-CARD : mandatory, 16 digit, non-zero -----------------
    if CARDSID = *blanks or CARDSID = '*';
      ERRMSG = 'Please enter a Card Number to view';
      iter;
    endif;
    if %check('0123456789':%trim(CARDSID)) > 0 or %len(%trim(CARDSID)) <> 16;
      ERRMSG = 'CARD ID FILTER, IF SUPPLIED MUST BE A 16 DIGIT NUMBER';
      iter;
    endif;
    cardNum = CARDSID;

    // ----- 9100-GETCARD-BYACCTCARD ----------------------------------------
    exec sql
      select CARD_EMBOSSED_NAME, CARD_ACTIVE_STATUS,
             CARD_EXPIRAION_DATE, CARD_ACCT_ID
        into :dName, :dStatus, :dExpiry, :dAcctId
        from CARDDEMO.CARDDAT
       where CARD_NUM = :cardNum;
    if sqlstate = '02000';
      clear_detail();
      ERRMSG = 'Card ' + %trim(cardNum) + ' not found.';
      iter;
    endif;

    // if an account filter was supplied it must match the card's account
    if acctOn and dAcctId <> acctNum;
      clear_detail();
      ERRMSG = 'Card ' + %trim(cardNum) + ' does not belong to account '
             + %char(acctNum);
      iter;
    endif;

    // ----- populate -------------------------------------------------------
    CRDNAME = dName;
    CRDSTCD = dStatus;
    EXPYEAR = %subst(dExpiry:1:4);
    EXPMON  = %subst(dExpiry:6:2);
    commarea.cardNum = %dec(cardNum:16:0);
    commarea.acctId  = dAcctId;
    INFOMSG = 'Card details shown. F3 to exit.';
  enddo;

  return;

  dcl-proc clear_detail;
    CRDNAME = ' '; CRDSTCD = ' '; EXPMON = ' '; EXPYEAR = ' ';
  end-proc;

end-proc;
