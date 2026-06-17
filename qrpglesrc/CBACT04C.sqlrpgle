**FREE
// ===========================================================================
//  Program     : CBACT04C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: aws-mainframe-modernization-carddemo/app/cbl/CBACT04C.cbl
//  Application : CardDemo  -  Monthly interest calculator (batch)
//
//  Platform translation  z/OS  ->  IBM i
//    VSAM KSDS sequential read (TCATBALF)  -> SQL cursor over TCATBAL,
//                                             ORDER BY full key (= key order)
//    VSAM RANDOM read (ACCTDAT/XREF/DISCGRP)-> singleton SELECT by key
//    Sequential OUTPUT TRANSACT            -> INSERT INTO TRANSACT
//    PARM-DATE  PIC X(10)                  -> entry parameter inParmDate
//
//  Fidelity note: the original paragraph numbers (1000-, 1050-, 1100- ...)
//  are kept as procedure names so the port can be traced back to intent
//  (意図への遡行). Business arithmetic is reproduced exactly:
//      monthly interest = TRAN-CAT-BAL * DIS-INT-RATE / 1200
//  The transaction-id generation, default disclosure-group fallback and the
//  "fees to be implemented" no-op are all preserved.
//
//  >>> KNOWN LEGACY DEFECT REPRODUCED FAITHFULLY (see 1050 call sites) <<<
//  In the COBOL original the final account's accumulated interest is never
//  posted, because the PERFORM UNTIL END-OF-FILE='Y' terminates at the top
//  test the moment EOF is reached, so the trailing ELSE PERFORM 1050 is dead
//  code. This port keeps that same behaviour for byte-level parity. A single
//  line (marked *** FIX ***) flips it to the corrected behaviour when desired.
// ===========================================================================

ctl-opt main(CBACT04C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

// -------- entry parameter : processing date 'YYYY-MM-DD' --------------------
dcl-pr CBACT04C extpgm('CBACT04C');
  inParmDate char(10) const;
end-pr;

dcl-proc CBACT04C;
  dcl-pi *n;
    inParmDate char(10) const;
  end-pi;

  // ---- host variables mirroring the COBOL working storage -----------------
  dcl-s wsLastAcctNum   packed(11:0) inz(0);
  dcl-s wsFirstTime     ind          inz(*on);
  dcl-s wsTotalInt      packed(11:2) inz(0);
  dcl-s wsMonthlyInt    packed(11:2) inz(0);
  dcl-s wsTranidSuffix  packed(6:0)  inz(0);
  dcl-s wsRecordCount   packed(9:0)  inz(0);
  dcl-s wsTimestamp     char(26);
  dcl-s wsTranId        char(16);
  dcl-s wsTranDesc      char(100);

  // ---- per-row host variables (current TCATBAL row) -----------------------
  dcl-s hTcAcctId       packed(11:0);
  dcl-s hTcTypeCd       char(2);
  dcl-s hTcCatCd        packed(4:0);
  dcl-s hTcBal          packed(11:2);

  // ---- looked-up account / xref / rate ------------------------------------
  dcl-s hAcctGroupId    char(10);
  dcl-s hAcctCurrBal    packed(12:2);
  dcl-s hXrefCardNum    char(16);
  dcl-s hIntRate        packed(6:2);
  dcl-s found           ind;

  exec sql set option commit = *none, closqlcsr = *endmod;

  dsply 'START OF EXECUTION OF PROGRAM CBACT04C';

  // ===== open the driving cursor over the category-balance table ===========
  // Sequential VSAM read of an indexed file == ascending full-key order.
  exec sql
    declare TCATCSR cursor for
      select TRANCAT_ACCT_ID, TRANCAT_TYPE_CD, TRANCAT_CD, TRAN_CAT_BAL
        from CARDDEMO.TCATBAL
        order by TRANCAT_ACCT_ID, TRANCAT_TYPE_CD, TRANCAT_CD;
  exec sql open TCATCSR;
  chkSql('OPEN TCATBAL CURSOR');

  // ===== main control-break loop  (mirrors COBOL PERFORM UNTIL EOF) =========
  dow '1' = '1';
    exec sql
      fetch next from TCATCSR
        into :hTcAcctId, :hTcTypeCd, :hTcCatCd, :hTcBal;

    if sqlstate = '02000';            // status '10' : end of file
      // --------------------------------------------------------------------
      // Legacy dead-ELSE: in COBOL the loop exits here and 1050 for the LAST
      // account is never performed. Reproduced for parity -> just leave loop.
      // *** FIX ***  uncomment the next line to post the final account too:
      // if not wsFirstTime; update_account(wsLastAcctNum); endif;
      // --------------------------------------------------------------------
      leave;
    endif;
    chkSql('FETCH TCATBAL');

    wsRecordCount += 1;

    // ----- control break on account id (1000 body) -------------------------
    if hTcAcctId <> wsLastAcctNum;
      if not wsFirstTime;
        update_account(wsLastAcctNum);          // 1050 for PREVIOUS account
      else;
        wsFirstTime = *off;
      endif;
      wsTotalInt   = 0;
      wsLastAcctNum = hTcAcctId;
      get_acct_data(hTcAcctId);                 // 1100
      get_xref_data(hTcAcctId);                 // 1110
    endif;

    // ----- interest rate lookup (1200) and computation (1300/1400) ---------
    get_interest_rate(hAcctGroupId : hTcTypeCd : hTcCatCd);
    if hIntRate <> 0;
      compute_interest();                       // 1300
      compute_fees();                           // 1400  (no-op, as in COBOL)
    endif;

  enddo;

  exec sql close TCATCSR;
  dsply 'END OF EXECUTION OF PROGRAM CBACT04C';
  return;

  // =========================================================================
  //  1050-UPDATE-ACCOUNT : post accumulated interest, zero the cycle buckets
  // =========================================================================
  dcl-proc update_account;
    dcl-pi *n;
      acctId packed(11:0) const;
    end-pi;
    exec sql
      update CARDDEMO.ACCTDAT
         set ACCT_CURR_BAL        = ACCT_CURR_BAL + :wsTotalInt,
             ACCT_CURR_CYC_CREDIT = 0,
             ACCT_CURR_CYC_DEBIT  = 0
       where ACCT_ID = :acctId;
    chkSql('UPDATE ACCTDAT');
  end-proc;

  // =========================================================================
  //  1100-GET-ACCT-DATA : random read of the account master
  // =========================================================================
  dcl-proc get_acct_data;
    dcl-pi *n;
      acctId packed(11:0) const;
    end-pi;
    exec sql
      select ACCT_GROUP_ID, ACCT_CURR_BAL
        into :hAcctGroupId, :hAcctCurrBal
        from CARDDEMO.ACCTDAT
       where ACCT_ID = :acctId;
    if sqlstate = '02000';
      dsply ('ACCOUNT NOT FOUND: ' + %char(acctId));
    else;
      chkSql('READ ACCTDAT');
    endif;
  end-proc;

  // =========================================================================
  //  1110-GET-XREF-DATA : random read of xref via account-id alternate index
  // =========================================================================
  dcl-proc get_xref_data;
    dcl-pi *n;
      acctId packed(11:0) const;
    end-pi;
    exec sql
      select XREF_CARD_NUM
        into :hXrefCardNum
        from CARDDEMO.CARDXREF
       where XREF_ACCT_ID = :acctId
       fetch first 1 row only;
    if sqlstate = '02000';
      dsply ('ACCOUNT NOT FOUND: ' + %char(acctId));
    else;
      chkSql('READ CARDXREF');
    endif;
  end-proc;

  // =========================================================================
  //  1200-GET-INTEREST-RATE : disclosure-group read with DEFAULT fallback
  //  Reproduces COBOL status '23' (not found) -> retry group 'DEFAULT'.
  // =========================================================================
  dcl-proc get_interest_rate;
    dcl-pi *n;
      groupId char(10) const;
      typeCd  char(2)  const;
      catCd   packed(4:0) const;
    end-pi;
    hIntRate = 0;
    exec sql
      select DIS_INT_RATE into :hIntRate
        from CARDDEMO.DISCGRP
       where DIS_ACCT_GROUP_ID = :groupId
         and DIS_TRAN_TYPE_CD  = :typeCd
         and DIS_TRAN_CAT_CD   = :catCd;
    if sqlstate = '02000';                       // not found -> DEFAULT group
      exec sql
        select DIS_INT_RATE into :hIntRate
          from CARDDEMO.DISCGRP
         where DIS_ACCT_GROUP_ID = 'DEFAULT'
           and DIS_TRAN_TYPE_CD  = :typeCd
           and DIS_TRAN_CAT_CD   = :catCd;
      if sqlstate = '02000';
        hIntRate = 0;
      else;
        chkSql('READ DISCGRP DEFAULT');
      endif;
    else;
      chkSql('READ DISCGRP');
    endif;
  end-proc;

  // =========================================================================
  //  1300-COMPUTE-INTEREST  +  1300-B-WRITE-TX
  //  monthly interest = balance * rate / 1200  (identical to COBOL COMPUTE)
  // =========================================================================
  dcl-proc compute_interest;
    wsMonthlyInt = (hTcBal * hIntRate) / 1200;
    wsTotalInt  += wsMonthlyInt;
    write_tx();
  end-proc;

  dcl-proc write_tx;
    wsTranidSuffix += 1;
    // TRAN-ID = PARM-DATE concatenated with 6-digit suffix (STRING ... BY SIZE)
    wsTranId = inParmDate + %editc(wsTranidSuffix : 'X');
    wsTimestamp = db2Timestamp();
    wsTranDesc  = 'Int. for a/c ' + %char(wsLastAcctNum);
    exec sql
      insert into CARDDEMO.TRANSACT
        ( TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC,
          TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
          TRAN_MERCHANT_ZIP, TRAN_CARD_NUM, TRAN_ORIG_TS, TRAN_PROC_TS,
          TRAN_FILLER )
      values
        ( :wsTranId, '01', 5, 'System', :wsTranDesc,
          :wsMonthlyInt, 0, '', '',
          '', :hXrefCardNum, :wsTimestamp, :wsTimestamp, '' );
    chkSql('INSERT TRANSACT');
  end-proc;

  // =========================================================================
  //  1400-COMPUTE-FEES : "To be implemented" in the original. Kept as no-op.
  // =========================================================================
  dcl-proc compute_fees;
    return;
  end-proc;

  // =========================================================================
  //  Z-GET-DB2-FORMAT-TIMESTAMP : 'YYYY-MM-DD-HH.MM.SS.mmmmmm'
  // =========================================================================
  dcl-proc db2Timestamp;
    dcl-pi *n char(26);
    end-pi;
    dcl-s ts timestamp;
    ts = %timestamp();
    return %char(ts : *iso0);   // 26-char ISO form, matching X(26) layout
  end-proc;

  // =========================================================================
  //  9910/9999 : minimal SQL error handler (DISPLAY-IO-STATUS + ABEND)
  // =========================================================================
  dcl-proc chkSql;
    dcl-pi *n;
      ctx varchar(64) const;
    end-pi;
    if sqlstate >= '01000' and sqlstate < '02000';
      return;                                    // warning, ignore (as COBOL)
    endif;
    if sqlstate >= '02000';
      dsply ('ERROR ' + %trim(ctx) + ' SQLSTATE=' + sqlstate);
      exec sql close TCATCSR;
      // 9999-ABEND-PROGRAM : COBOL moves 9999 to ABCODE and CALLs CEE3ABD.
      *inlr = *on;
      return;
    endif;
  end-proc;

end-proc;
