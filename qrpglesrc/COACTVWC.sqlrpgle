**FREE
// ===========================================================================
//  Program     : COACTVWC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COACTVWC.cbl  (CICS account view, transaction CAVW)
//  Function    : Given an 11-digit account number, read CARDXREF (by account
//                alternate index), then ACCTDAT, then CUSTDAT, and display the
//                account + customer details. Validation and read order are
//                reproduced exactly from the COBOL.
//
//  z/OS -> IBM i
//    BMS COACTVW            -> DDS COACTVW (EXFMT)
//    READ CXACAIX path      -> SELECT CARDXREF WHERE XREF_ACCT_ID
//    READ ACCTDAT / CUSTDAT -> SELECT by key
//    COMMAREA carry-over    -> commarea DS (if acctId already set, prefill)
// ===========================================================================

ctl-opt main(COACTVWC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COACTVW workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COACTVWC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey   ind pos(3);                        // CF03
    browseKey ind pos(5);                        // CF05
  end-ds;

  dcl-s acctNum   packed(11:0);
  dcl-s custIdN   packed(9:0);
  dcl-s inputErr  ind;

  // account host vars
  dcl-s aStatus   char(1);
  dcl-s aOpen     char(10);
  dcl-s aExpiry   char(10);
  dcl-s aReissue  char(10);
  dcl-s aCurrBal  packed(12:2);
  dcl-s aCredLim  packed(12:2);
  dcl-s aCashLim  packed(12:2);
  dcl-s aCycCr    packed(12:2);
  dcl-s aCycDb    packed(12:2);
  dcl-s aGroup    char(10);

  // customer host vars
  dcl-s cFName    char(25);
  dcl-s cMName    char(25);
  dcl-s cLName    char(25);
  dcl-s cAddr1    char(50);
  dcl-s cAddr2    char(50);
  dcl-s cAddr3    char(50);
  dcl-s cState    char(2);
  dcl-s cCountry  char(3);
  dcl-s cZip      char(10);
  dcl-s cPhone1   char(15);
  dcl-s cPhone2   char(15);
  dcl-s cSsn      packed(9:0);
  dcl-s cGovt     char(20);
  dcl-s cDob      char(10);
  dcl-s cEft      char(10);
  dcl-s cPri      char(1);
  dcl-s cFico     packed(3:0);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CAVW';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (View Account)';
  PGMNAME = 'COACTVWC';

  // pre-fill account id if carried over from menu/other program
  if commarea.acctId > 0;
    ACCTSID = %char(commarea.acctId);
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' ';
    INFOMSG = ' ';
    exfmt CACTVWA;
    if dspInd.exitKey;
      leave;
    endif;

    // ----- 2210-EDIT-ACCOUNT : numeric, non-zero, 11-digit ----------------
    inputErr = *off;
    if ACCTSID = *blanks or ACCTSID = '*' or %check('0123456789' : %trim(ACCTSID)) > 0;
      ERRMSG = 'Account Filter must be a non-zero 11 digit number';
      iter;
    endif;
    acctNum = %dec(ACCTSID : 11 : 0);
    if acctNum = 0;
      ERRMSG = 'Account Filter must be a non-zero 11 digit number';
      iter;
    endif;

    clear_fields();

    // ----- 9200-GETCARDXREF-BYACCT (CXACAIX path) -------------------------
    exec sql
      select XREF_CUST_ID into :custIdN
        from CARDDEMO.CARDXREF
       where XREF_ACCT_ID = :acctNum
       fetch first 1 row only;
    if sqlstate = '02000';
      ERRMSG = 'Account:' + %char(acctNum)
             + ' not found in Cross ref file.';
      iter;
    endif;

    // ----- 9300-GETACCTDATA-BYACCT ----------------------------------------
    exec sql
      select ACCT_ACTIVE_STATUS, ACCT_OPEN_DATE, ACCT_EXPIRAION_DATE,
             ACCT_REISSUE_DATE, ACCT_CURR_BAL, ACCT_CREDIT_LIMIT,
             ACCT_CASH_CREDIT_LIMIT, ACCT_CURR_CYC_CREDIT,
             ACCT_CURR_CYC_DEBIT, ACCT_GROUP_ID
        into :aStatus, :aOpen, :aExpiry, :aReissue, :aCurrBal, :aCredLim,
             :aCashLim, :aCycCr, :aCycDb, :aGroup
        from CARDDEMO.ACCTDAT
       where ACCT_ID = :acctNum;
    if sqlstate = '02000';
      ERRMSG = 'Account ' + %char(acctNum) + ' not found in Acct Master.';
      iter;
    endif;

    // ----- 9400-GETCUSTDATA-BYCUST ----------------------------------------
    exec sql
      select CUST_FIRST_NAME, CUST_MIDDLE_NAME, CUST_LAST_NAME,
             CUST_ADDR_LINE_1, CUST_ADDR_LINE_2, CUST_ADDR_LINE_3,
             CUST_ADDR_STATE_CD, CUST_ADDR_COUNTRY_CD, CUST_ADDR_ZIP,
             CUST_PHONE_NUM_1, CUST_PHONE_NUM_2, CUST_SSN,
             CUST_GOVT_ISSUED_ID, CUST_DOB_YYYY_MM_DD, CUST_EFT_ACCOUNT_ID,
             CUST_PRI_CARD_HOLDER_IND, CUST_FICO_CREDIT_SCORE
        into :cFName, :cMName, :cLName, :cAddr1, :cAddr2, :cAddr3,
             :cState, :cCountry, :cZip, :cPhone1, :cPhone2, :cSsn,
             :cGovt, :cDob, :cEft, :cPri, :cFico
        from CARDDEMO.CUSTDAT
       where CUST_ID = :custIdN;
    if sqlstate = '02000';
      ERRMSG = 'CustId ' + %char(custIdN) + ' not found in Cust Master.';
      iter;
    endif;

    // ----- populate the map -----------------------------------------------
    map_fields();
    commarea.acctId   = acctNum;
    commarea.acctStatus = aStatus;
    commarea.custId   = custIdN;
    INFOMSG = 'Details shown. Enter another account or F3 to exit.';
  enddo;

  return;

  // -------------------------------------------------------------------------
  dcl-proc clear_fields;
    ACSTTUS = ' '; ADTOPEN = ' '; AEXPDT = ' '; AREISDT = ' ';
    ACRDLIM = ' '; ACSHLIM = ' '; ACURBAL = ' '; ACRCYCR = ' ';
    ACRCYDB = ' '; AADDGRP = ' ';
    ACSTNUM = ' '; ACSTSSN = ' '; ACSTDOB = ' '; ACSTFCO = ' ';
    ACSFNAM = ' '; ACSMNAM = ' '; ACSLNAM = ' ';
    ACSADL1 = ' '; ACSADL2 = ' '; ACSCITY = ' '; ACSSTTE = ' ';
    ACSCTRY = ' '; ACSZIPC = ' '; ACSPHN1 = ' '; ACSPHN2 = ' ';
    ACSGOVT = ' '; ACSEFTC = ' '; ACSPFLG = ' ';
  end-proc;

  dcl-proc map_fields;
    ACSTTUS = aStatus;
    ADTOPEN = aOpen;
    AEXPDT  = aExpiry;
    AREISDT = aReissue;
    ACRDLIM = edAmt(aCredLim);
    ACSHLIM = edAmt(aCashLim);
    ACURBAL = edAmt(aCurrBal);
    ACRCYCR = edAmt(aCycCr);
    ACRCYDB = edAmt(aCycDb);
    AADDGRP = aGroup;
    ACSTNUM = %char(custIdN);
    ACSTSSN = %editw(cSsn : '   -  -    ');       // 999-99-9999
    ACSTDOB = cDob;
    ACSTFCO = %char(cFico);
    ACSFNAM = cFName;
    ACSMNAM = cMName;
    ACSLNAM = cLName;
    ACSADL1 = cAddr1;
    ACSADL2 = cAddr2;
    ACSCITY = cAddr3;
    ACSSTTE = cState;
    ACSCTRY = cCountry;
    ACSZIPC = cZip;
    ACSPHN1 = cPhone1;
    ACSPHN2 = cPhone2;
    ACSGOVT = cGovt;
    ACSEFTC = cEft;
    ACSPFLG = cPri;
  end-proc;

  // PIC -ZZZ,ZZZ,ZZZ.ZZ  edited amount in a 15-char field
  dcl-proc edAmt;
    dcl-pi *n char(15);
      amt packed(12:2) const;
    end-pi;
    return %editc(amt : 'N');
  end-proc;

end-proc;
