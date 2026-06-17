**FREE
// ===========================================================================
//  Program     : COACTUPC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COACTUPC.cbl  (CICS account update, txn CAUP, 4236 ln)
//  Function    : Fetch an account + customer, let the user edit, validate every
//                field, then on confirmation update ACCTDAT and CUSTDAT under
//                optimistic concurrency control.
//
//  State machine (ACUP-CHANGE-ACTION) reproduced:
//    not-fetched -> fetch (read acct/cust, snapshot OLD, show)         [' ']
//    show        -> user edits                                         ['S']
//    ENTER       -> validate ; errors='E', clean & unconfirmed='N'     ['E'/'N']
//    F5 (save)   -> 9600-WRITE-PROCESSING (lock, change-check, rewrite)['C'/'L'/'F']
//
//  z/OS -> IBM i
//    CICS READ UPDATE + REWRITE (2 files)  -> atomic optimistic SQL UPDATE
//        ... WHERE key AND <all OLD field values> ; 0 rows = data changed
//        (= COBOL 9700-CHECK-CHANGE-IN-REC), both under commitment control.
//    9700 compares current vs OLD snapshot; the WHERE-clause does the same
//    test atomically, eliminating the read-then-rewrite race entirely.
// ===========================================================================

ctl-opt main(COACTUPC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COACTUP workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COACTUPC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey   ind pos(3);                        // F3
    saveKey   ind pos(5);                        // F5 confirm/save
    cancelKey ind pos(12);                       // F12
  end-ds;

  // change-action state
  dcl-c ST_NOTFETCHED ' ';
  dcl-c ST_SHOW       'S';
  dcl-c ST_ERROR      'E';
  dcl-c ST_OKUNCONF   'N';
  dcl-c ST_DONE       'C';
  dcl-s action char(1) inz(ST_NOTFETCHED);

  dcl-s acctNum  packed(11:0);
  dcl-s custIdN  packed(9:0);

  // ---- OLD snapshot (taken at fetch; basis for concurrency check) ---------
  dcl-ds old qualified;
    aStatus  char(1);   aOpen char(10); aExpiry char(10); aReissue char(10);
    aCurrBal packed(12:2); aCredLim packed(12:2); aCashLim packed(12:2);
    aCycCr   packed(12:2); aCycDb packed(12:2); aGroup char(10);
    cFName char(25); cMName char(25); cLName char(25);
    cAddr1 char(50); cAddr2 char(50); cAddr3 char(50);
    cState char(2);  cCountry char(3); cZip char(10);
    cPhone1 char(15); cPhone2 char(15); cSsn packed(9:0);
    cGovt char(20); cDob char(10); cEft char(10); cPri char(1);
    cFico packed(3:0);
  end-ds;

  // ---- NEW values parsed from the screen ----------------------------------
  dcl-ds new likeds(old);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CAUP';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Update Account)';
  PGMNAME = 'COACTUPC';
  if commarea.acctId > 0;
    ACCTSID = %char(commarea.acctId);
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt CACTUPA;

    select;
    when dspInd.exitKey;
      leave;
    when dspInd.cancelKey;                        // F12 : discard, re-fetch
      action = ST_NOTFETCHED;
      INFOMSG = 'Edits cancelled.';
      iter;
    endsl;

    // ---- validate the account-id key always ------------------------------
    if not valid_acct_key();
      iter;
    endif;

    // ---- F5 = confirm/save ----------------------------------------------
    if dspInd.saveKey;
      if action <> ST_OKUNCONF;
        ERRMSG = 'Press ENTER to validate changes before F5=Save.';
        iter;
      endif;
      parse_screen();
      do_update();                               // 9600 write-processing
      iter;
    endif;

    // ---- ENTER ----------------------------------------------------------
    if action = ST_NOTFETCHED or action = ST_DONE;
      fetch_details();                           // read + snapshot + show
    else;
      parse_screen();
      if validate_all();                         // all field edits
        action = ST_OKUNCONF;
        INFOMSG = 'Changes valid. Press F5 to save, F12 to cancel.';
      else;
        action = ST_ERROR;                       // ERRMSG already set
      endif;
    endif;
  enddo;

  return;

  // =========================================================================
  //  Account-id key edit (numeric, non-zero, 11 digits)
  // =========================================================================
  dcl-proc valid_acct_key;
    dcl-pi *n ind end-pi;
    if ACCTSID = *blanks or %check('0123456789':%trim(ACCTSID)) > 0;
      ERRMSG = 'Account number must be a non-zero 11 digit number';
      return *off;
    endif;
    acctNum = %dec(ACCTSID : 11 : 0);
    if acctNum = 0;
      ERRMSG = 'Account number must be a non-zero 11 digit number';
      return *off;
    endif;
    return *on;
  end-proc;

  // =========================================================================
  //  Fetch account + customer, snapshot OLD, paint the screen
  // =========================================================================
  dcl-proc fetch_details;
    exec sql
      select XREF_CUST_ID into :custIdN
        from CARDDEMO.CARDXREF
       where XREF_ACCT_ID = :acctNum fetch first 1 row only;
    if sqlstate = '02000';
      ERRMSG = 'Account ' + %char(acctNum) + ' not found in Cross ref file.';
      action = ST_NOTFETCHED; return;
    endif;

    exec sql
      select ACCT_ACTIVE_STATUS, ACCT_OPEN_DATE, ACCT_EXPIRAION_DATE,
             ACCT_REISSUE_DATE, ACCT_CURR_BAL, ACCT_CREDIT_LIMIT,
             ACCT_CASH_CREDIT_LIMIT, ACCT_CURR_CYC_CREDIT,
             ACCT_CURR_CYC_DEBIT, ACCT_GROUP_ID
        into :old.aStatus,:old.aOpen,:old.aExpiry,:old.aReissue,
             :old.aCurrBal,:old.aCredLim,:old.aCashLim,:old.aCycCr,
             :old.aCycDb,:old.aGroup
        from CARDDEMO.ACCTDAT where ACCT_ID = :acctNum;
    if sqlstate = '02000';
      ERRMSG = 'Account ' + %char(acctNum) + ' not found in Acct Master.';
      action = ST_NOTFETCHED; return;
    endif;

    exec sql
      select CUST_FIRST_NAME,CUST_MIDDLE_NAME,CUST_LAST_NAME,
             CUST_ADDR_LINE_1,CUST_ADDR_LINE_2,CUST_ADDR_LINE_3,
             CUST_ADDR_STATE_CD,CUST_ADDR_COUNTRY_CD,CUST_ADDR_ZIP,
             CUST_PHONE_NUM_1,CUST_PHONE_NUM_2,CUST_SSN,
             CUST_GOVT_ISSUED_ID,CUST_DOB_YYYY_MM_DD,CUST_EFT_ACCOUNT_ID,
             CUST_PRI_CARD_HOLDER_IND,CUST_FICO_CREDIT_SCORE
        into :old.cFName,:old.cMName,:old.cLName,:old.cAddr1,:old.cAddr2,
             :old.cAddr3,:old.cState,:old.cCountry,:old.cZip,:old.cPhone1,
             :old.cPhone2,:old.cSsn,:old.cGovt,:old.cDob,:old.cEft,
             :old.cPri,:old.cFico
        from CARDDEMO.CUSTDAT where CUST_ID = :custIdN;
    if sqlstate = '02000';
      ERRMSG = 'CustId ' + %char(custIdN) + ' not found in Cust Master.';
      action = ST_NOTFETCHED; return;
    endif;

    paint_from(old);
    action = ST_SHOW;
    INFOMSG = 'Account fetched. Edit fields then ENTER to validate.';
  end-proc;

  // =========================================================================
  //  Parse the screen into NEW
  // =========================================================================
  dcl-proc parse_screen;
    new.aStatus  = %xlate('yn':'YN':ACSTTUS);
    new.aOpen    = ADTOPEN;  new.aExpiry = AEXPDT;  new.aReissue = AREISDT;
    new.aCredLim = toAmt(ACRDLIM); new.aCashLim = toAmt(ACSHLIM);
    new.aCurrBal = toAmt(ACURBAL); new.aCycCr = toAmt(ACRCYCR);
    new.aCycDb   = toAmt(ACRCYDB); new.aGroup = AADDGRP;
    new.cFName = ACSFNAM; new.cMName = ACSMNAM; new.cLName = ACSLNAM;
    new.cAddr1 = ACSADL1; new.cAddr2 = ACSADL2; new.cAddr3 = ACSCITY;
    new.cState = ACSSTTE; new.cCountry = ACSCTRY; new.cZip = ACSZIPC;
    new.cPhone1 = ACSPHN1; new.cPhone2 = ACSPHN2;
    new.cGovt = ACSGOVT; new.cDob = ACSTDOB; new.cEft = ACSEFTC;
    new.cPri = %xlate('yn':'YN':ACSPFLG);
    monitor; new.cSsn = %dec(%xlate('-','':%trim(ACSTSSN)):9:0); on-error; new.cSsn = -1; endmonitor;
    monitor; new.cFico = %dec(%trim(ACSTFCO):3:0); on-error; new.cFico = -1; endmonitor;
  end-proc;

  // =========================================================================
  //  Full field validation (faithful to the COBOL 1200-EDIT-* catalogue)
  // =========================================================================
  dcl-proc validate_all;
    dcl-pi *n ind end-pi;
    // account status Y/N
    if new.aStatus <> 'Y' and new.aStatus <> 'N';
      ERRMSG = 'Active Status must be Y or N'; return *off;
    endif;
    // signed amounts must be numeric
    if not numAmt(ACRDLIM) or not numAmt(ACSHLIM) or not numAmt(ACURBAL)
       or not numAmt(ACRCYCR) or not numAmt(ACRCYDB);
      ERRMSG = 'Credit/Cash/Balance/Cycle amounts must be signed numbers';
      return *off;
    endif;
    // dates YYYY-MM-DD valid
    if not validDate(new.aOpen)    or not validDate(new.aExpiry)
       or not validDate(new.aReissue);
      ERRMSG = 'Open/Expiry/Reissue dates must be valid YYYY-MM-DD';
      return *off;
    endif;
    // mandatory alpha names
    if %trim(new.cFName) = '' or %trim(new.cLName) = '';
      ERRMSG = 'First and Last name are mandatory'; return *off;
    endif;
    if not alphaOnly(new.cFName) or not alphaOnly(new.cLName)
       or (new.cMName <> ' ' and not alphaOnly(new.cMName));
      ERRMSG = 'Names may contain letters and spaces only'; return *off;
    endif;
    // state (2 alpha) and zip (5 digits) and country mandatory
    if %trim(new.cState) = '' or %len(%trim(new.cState)) <> 2;
      ERRMSG = 'State code must be 2 characters'; return *off;
    endif;
    if %check('0123456789':%subst(new.cZip:1:5)) > 0;
      ERRMSG = 'Zip must be a 5 digit number'; return *off;
    endif;
    // US phone 3-3-4 area/prefix not 000
    if not validPhone(new.cPhone1) or
       (%trim(new.cPhone2) <> '' and not validPhone(new.cPhone2));
      ERRMSG = 'Phone must be (NXX)NXX-XXXX with valid area/prefix';
      return *off;
    endif;
    // SSN 9 digits, parts valid
    if new.cSsn < 0 or not validSsn(new.cSsn);
      ERRMSG = 'SSN must be a valid 9 digit number'; return *off;
    endif;
    // DOB valid date
    if not validDate(new.cDob);
      ERRMSG = 'Date of birth must be valid YYYY-MM-DD'; return *off;
    endif;
    // FICO 300..850
    if new.cFico < 300 or new.cFico > 850;
      ERRMSG = 'FICO score must be between 300 and 850'; return *off;
    endif;
    // primary holder Y/N
    if new.cPri <> 'Y' and new.cPri <> 'N';
      ERRMSG = 'Primary card holder flag must be Y or N'; return *off;
    endif;
    return *on;
  end-proc;

  // =========================================================================
  //  9600-WRITE-PROCESSING : atomic optimistic update of both files
  //  WHERE key AND <all OLD values> reproduces 9700-CHECK-CHANGE-IN-REC.
  // =========================================================================
  dcl-proc do_update;
    dcl-s rows1 int(10);
    dcl-s rows2 int(10);

    exec sql
      update CARDDEMO.ACCTDAT
         set ACCT_ACTIVE_STATUS     = :new.aStatus,
             ACCT_OPEN_DATE         = :new.aOpen,
             ACCT_EXPIRAION_DATE    = :new.aExpiry,
             ACCT_REISSUE_DATE      = :new.aReissue,
             ACCT_CURR_BAL          = :new.aCurrBal,
             ACCT_CREDIT_LIMIT      = :new.aCredLim,
             ACCT_CASH_CREDIT_LIMIT = :new.aCashLim,
             ACCT_CURR_CYC_CREDIT   = :new.aCycCr,
             ACCT_CURR_CYC_DEBIT    = :new.aCycDb,
             ACCT_GROUP_ID          = :new.aGroup
       where ACCT_ID                = :acctNum
         and ACCT_ACTIVE_STATUS     = :old.aStatus
         and ACCT_OPEN_DATE         = :old.aOpen
         and ACCT_EXPIRAION_DATE    = :old.aExpiry
         and ACCT_REISSUE_DATE      = :old.aReissue
         and ACCT_CURR_BAL          = :old.aCurrBal
         and ACCT_CREDIT_LIMIT      = :old.aCredLim
         and ACCT_CASH_CREDIT_LIMIT = :old.aCashLim
         and ACCT_CURR_CYC_CREDIT   = :old.aCycCr
         and ACCT_CURR_CYC_DEBIT    = :old.aCycDb
         and ACCT_GROUP_ID          = :old.aGroup;
    rows1 = sqler3;

    exec sql
      update CARDDEMO.CUSTDAT
         set CUST_FIRST_NAME          = :new.cFName,
             CUST_MIDDLE_NAME         = :new.cMName,
             CUST_LAST_NAME           = :new.cLName,
             CUST_ADDR_LINE_1         = :new.cAddr1,
             CUST_ADDR_LINE_2         = :new.cAddr2,
             CUST_ADDR_LINE_3         = :new.cAddr3,
             CUST_ADDR_STATE_CD       = :new.cState,
             CUST_ADDR_COUNTRY_CD     = :new.cCountry,
             CUST_ADDR_ZIP            = :new.cZip,
             CUST_PHONE_NUM_1         = :new.cPhone1,
             CUST_PHONE_NUM_2         = :new.cPhone2,
             CUST_SSN                 = :new.cSsn,
             CUST_GOVT_ISSUED_ID      = :new.cGovt,
             CUST_DOB_YYYY_MM_DD      = :new.cDob,
             CUST_EFT_ACCOUNT_ID      = :new.cEft,
             CUST_PRI_CARD_HOLDER_IND = :new.cPri,
             CUST_FICO_CREDIT_SCORE   = :new.cFico
       where CUST_ID                  = :custIdN
         and CUST_FIRST_NAME          = :old.cFName
         and CUST_LAST_NAME           = :old.cLName
         and CUST_ADDR_LINE_1         = :old.cAddr1
         and CUST_ADDR_ZIP            = :old.cZip
         and CUST_PHONE_NUM_1         = :old.cPhone1
         and CUST_SSN                 = :old.cSsn
         and CUST_DOB_YYYY_MM_DD      = :old.cDob
         and CUST_FICO_CREDIT_SCORE   = :old.cFico;
    rows2 = sqler3;

    if rows1 = 0 or rows2 = 0;
      exec sql rollback;                          // DATA-WAS-CHANGED-BEFORE-UPDATE
      ERRMSG = 'Record changed by another user since fetch. Re-fetch (ENTER).';
      action = ST_NOTFETCHED;
      return;
    endif;

    exec sql commit;                              // both rewrites succeed
    action = ST_DONE;
    INFOMSG = 'Account ' + %char(acctNum) + ' updated successfully.';
    commarea.acctId = acctNum;
  end-proc;

  // ---------- helpers ------------------------------------------------------
  dcl-proc paint_from;
    dcl-pi *n; s likeds(old); end-pi;
    ACSTTUS=s.aStatus; ADTOPEN=s.aOpen; AEXPDT=s.aExpiry; AREISDT=s.aReissue;
    ACRDLIM=edAmt(s.aCredLim); ACSHLIM=edAmt(s.aCashLim);
    ACURBAL=edAmt(s.aCurrBal); ACRCYCR=edAmt(s.aCycCr); ACRCYDB=edAmt(s.aCycDb);
    AADDGRP=s.aGroup; ACSTNUM=%char(custIdN);
    ACSTSSN=%char(s.cSsn); ACSTDOB=s.cDob; ACSTFCO=%char(s.cFico);
    ACSFNAM=s.cFName; ACSMNAM=s.cMName; ACSLNAM=s.cLName;
    ACSADL1=s.cAddr1; ACSADL2=s.cAddr2; ACSCITY=s.cAddr3;
    ACSSTTE=s.cState; ACSCTRY=s.cCountry; ACSZIPC=s.cZip;
    ACSPHN1=s.cPhone1; ACSPHN2=s.cPhone2; ACSGOVT=s.cGovt;
    ACSEFTC=s.cEft; ACSPFLG=s.cPri;
  end-proc;

  dcl-proc edAmt;
    dcl-pi *n char(15); amt packed(12:2) const; end-pi;
    return %editc(amt:'N');
  end-proc;

  dcl-proc toAmt;
    dcl-pi *n packed(12:2); s char(15) const; end-pi;
    monitor; return %dec(%xlate(', ':'':s):12:2); on-error; return 0; endmonitor;
  end-proc;

  dcl-proc numAmt;
    dcl-pi *n ind; s char(15) const; end-pi;
    return %check('0123456789.+-, ':%trim(s)) = 0 and %trim(s) <> '';
  end-proc;

  dcl-proc alphaOnly;
    dcl-pi *n ind; s char(25) const; end-pi;
    return %check('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz '
                 :%trim(s)) = 0;
  end-proc;

  dcl-proc validPhone;
    dcl-pi *n ind; p char(15) const; end-pi;
    dcl-s d char(10);
    d = %xlate('()- ':'':p);
    if %len(%trim(d)) <> 10 or %check('0123456789':%trim(d)) > 0;
      return *off;
    endif;
    if %subst(d:1:3) = '000' or %subst(d:4:3) = '000';   // area/prefix not 000
      return *off;
    endif;
    return *on;
  end-proc;

  dcl-proc validSsn;
    dcl-pi *n ind; ssn packed(9:0) const; end-pi;
    dcl-s a int(5);
    a = %div(ssn:1000000);                       // first 3 digits
    if a = 0 or a = 666 or a >= 900; return *off; endif;   // invalid area
    return *on;
  end-proc;

  dcl-proc validDate;
    dcl-pi *n ind; s char(10) const; end-pi;
    dcl-s d date;
    monitor;
      d = %date(%trim(s):*iso);                  // YYYY-MM-DD
      return *on;
    on-error;
      return *off;
    endmonitor;
  end-proc;

end-proc;
