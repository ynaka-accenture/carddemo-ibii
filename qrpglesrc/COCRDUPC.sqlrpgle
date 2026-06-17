**FREE
// ===========================================================================
//  Program     : COCRDUPC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COCRDUPC.cbl  (CICS card update, txn CCUP)
//  Function    : Fetch a card, let the user edit the embossed name, active
//                status and expiry (month/day/year), validate, then on F5
//                update CARDDAT under optimistic concurrency control.
//
//  Reuses the COACTUPC pattern: state machine + atomic optimistic UPDATE
//  (WHERE key AND <all OLD values> = COBOL 9700 change check) on one table.
//
//  Validations (faithful):
//    name   : alpha + spaces, mandatory       (WS-NAME-MUST-BE-ALPHA)
//    status : Y / N                           (CARD-STATUS-MUST-BE-YES-NO)
//    month  : 1..12                           (VALID-MONTH)
//    day    : 1..31
//    year   : 1950..2099                      (VALID-YEAR)
// ===========================================================================

ctl-opt main(COCRDUPC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COCRDUP workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COCRDUPC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey   ind pos(3);
    saveKey   ind pos(5);
    cancelKey ind pos(12);
  end-ds;

  dcl-c ST_NOTFETCHED ' ';
  dcl-c ST_SHOW       'S';
  dcl-c ST_OKUNCONF   'N';
  dcl-c ST_DONE       'C';
  dcl-s action char(1) inz(ST_NOTFETCHED);

  dcl-s acctNum packed(11:0);
  dcl-s acctOn  ind;
  dcl-s cardNum char(16);

  // OLD snapshot (basis for concurrency check)
  dcl-ds old qualified;
    name   char(50);
    status char(1);
    expiry char(10);
    acctId packed(11:0);
  end-ds;
  // NEW values
  dcl-ds new qualified;
    name   char(50);
    status char(1);
    expiry char(10);
  end-ds;

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CCUP';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Update Card)';
  PGMNAME = 'COCRDUPC';
  FKEYS   = 'ENTER=Process F3=Exit F5=Save F12=Cancel';

  if commarea.cardNum > 0;
    CARDSID = %editc(commarea.cardNum : 'X');
    if commarea.acctId > 0;
      ACCTSID = %char(commarea.acctId);
    endif;
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt CCRDUPA;

    select;
    when dspInd.exitKey;
      leave;
    when dspInd.cancelKey;
      action = ST_NOTFETCHED;
      INFOMSG = 'Edits cancelled.';
      iter;
    endsl;

    if not valid_keys();
      iter;
    endif;

    // ---- F5 = save -------------------------------------------------------
    if dspInd.saveKey;
      if action <> ST_OKUNCONF;
        ERRMSG = 'Press ENTER to validate changes before F5=Save.';
        iter;
      endif;
      parse_screen();
      do_update();
      iter;
    endif;

    // ---- ENTER -----------------------------------------------------------
    if action = ST_NOTFETCHED or action = ST_DONE;
      fetch_card();
    else;
      parse_screen();
      if validate_all();
        action = ST_OKUNCONF;
        INFOMSG = 'Changes validated. Press F5 to save.';
      endif;
    endif;
  enddo;

  return;

  // =========================================================================
  dcl-proc valid_keys;
    dcl-pi *n ind end-pi;
    acctOn = *off;
    if ACCTSID <> *blanks and ACCTSID <> '*';
      if %check('0123456789':%trim(ACCTSID)) > 0;
        ERRMSG = 'Account number, if supplied, must be 11 digits';
        return *off;
      endif;
      acctNum = %dec(ACCTSID:11:0); acctOn = *on;
    endif;
    if CARDSID = *blanks or %check('0123456789':%trim(CARDSID)) > 0
       or %len(%trim(CARDSID)) <> 16;
      ERRMSG = 'Card number must be a 16 digit number';
      return *off;
    endif;
    cardNum = CARDSID;
    return *on;
  end-proc;

  // =========================================================================
  dcl-proc fetch_card;
    exec sql
      select CARD_EMBOSSED_NAME, CARD_ACTIVE_STATUS,
             CARD_EXPIRAION_DATE, CARD_ACCT_ID
        into :old.name, :old.status, :old.expiry, :old.acctId
        from CARDDEMO.CARDDAT where CARD_NUM = :cardNum;
    if sqlstate = '02000';
      ERRMSG = 'Card ' + %trim(cardNum) + ' not found.';
      action = ST_NOTFETCHED; return;
    endif;
    if acctOn and old.acctId <> acctNum;
      ERRMSG = 'Card ' + %trim(cardNum) + ' does not belong to account '
             + %char(acctNum);
      action = ST_NOTFETCHED; return;
    endif;
    CRDNAME = old.name;
    CRDSTCD = old.status;
    EXPYEAR = %subst(old.expiry:1:4);
    EXPMON  = %subst(old.expiry:6:2);
    EXPDAY  = %subst(old.expiry:9:2);
    action = ST_SHOW;
    INFOMSG = 'Card fetched. Edit fields then ENTER to validate.';
  end-proc;

  // =========================================================================
  dcl-proc parse_screen;
    new.name   = CRDNAME;
    new.status = %xlate('yn':'YN':CRDSTCD);
    new.expiry = EXPYEAR + '-' + EXPMON + '-' + EXPDAY;
  end-proc;

  // =========================================================================
  dcl-proc validate_all;
    dcl-pi *n ind end-pi;
    dcl-s mon int(5);
    dcl-s day int(5);
    dcl-s yr  int(5);
    // name : mandatory, alpha + spaces
    if %trim(new.name) = '';
      ERRMSG = 'Card name is mandatory'; return *off;
    endif;
    if %check('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz '
             :%trim(new.name)) > 0;
      ERRMSG = 'Card name must be alphabetic'; return *off;
    endif;
    // status Y/N
    if new.status <> 'Y' and new.status <> 'N';
      ERRMSG = 'Card status must be Y or N'; return *off;
    endif;
    // month 1..12
    if %check('0123456789':%trim(EXPMON)) > 0;
      ERRMSG = 'Expiry month must be numeric'; return *off;
    endif;
    mon = %int(%dec(EXPMON:2:0));
    if mon < 1 or mon > 12;
      ERRMSG = 'Expiry month must be between 1 and 12'; return *off;
    endif;
    // day 1..31
    if %check('0123456789':%trim(EXPDAY)) > 0;
      ERRMSG = 'Expiry day must be numeric'; return *off;
    endif;
    day = %int(%dec(EXPDAY:2:0));
    if day < 1 or day > 31;
      ERRMSG = 'Expiry day must be between 1 and 31'; return *off;
    endif;
    // year 1950..2099
    if %check('0123456789':%trim(EXPYEAR)) > 0;
      ERRMSG = 'Expiry year must be numeric'; return *off;
    endif;
    yr = %int(%dec(EXPYEAR:4:0));
    if yr < 1950 or yr > 2099;
      ERRMSG = 'Expiry year must be between 1950 and 2099'; return *off;
    endif;
    return *on;
  end-proc;

  // =========================================================================
  //  9600 write-processing : atomic optimistic update of CARDDAT
  // =========================================================================
  dcl-proc do_update;
    dcl-s rows int(10);
    exec sql
      update CARDDEMO.CARDDAT
         set CARD_EMBOSSED_NAME   = :new.name,
             CARD_ACTIVE_STATUS   = :new.status,
             CARD_EXPIRAION_DATE  = :new.expiry
       where CARD_NUM             = :cardNum
         and CARD_EMBOSSED_NAME   = :old.name
         and CARD_ACTIVE_STATUS   = :old.status
         and CARD_EXPIRAION_DATE  = :old.expiry;
    rows = sqler3;
    if rows = 0;
      exec sql rollback;                          // DATA-WAS-CHANGED-BEFORE-UPDATE
      ERRMSG = 'Record changed by another user since fetch. Re-fetch (ENTER).';
      action = ST_NOTFETCHED;
      return;
    endif;
    exec sql commit;
    action = ST_DONE;
    INFOMSG = 'Card ' + %trim(cardNum) + ' updated successfully.';
    commarea.cardNum = %dec(cardNum:16:0);
  end-proc;

end-proc;
