**FREE
// ===========================================================================
//  Program     : COPAUS2C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-authorization-ims-db2-mq/cbl/COPAUS2C.cbl
//  Function    : Mark / unmark an authorization message as fraud. Called with
//                the selected authorization (account + composite key via the
//                commarea). Toggles the PAUTDTL fraud flag, stamps the fraud
//                report date, and writes/updates the fraud report row in
//                AUTHFRDS (INSERT, or UPDATE on duplicate key).
//
//  z/OS -> IBM i
//    PA-FRAUD-CONFIRMED/REMOVED toggle  -> read PA_AUTH_FRAUD, flip Y<->N
//    REPL PAUTDTL (fraud flag + date)   -> UPDATE PAUTDTL
//    ISRT/REPL AUTHFRDS                 -> INSERT, fall back to UPDATE (23505)
//      AUTH_TS derived from the detail's orig date/time (YYMMDD / HHMMSS).
// ===========================================================================

ctl-opt main(COPAUS2C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COPAUS2C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-s acctNum packed(11:0);
  dcl-s d9 packed(5:0);
  dcl-s t9 packed(9:0);

  // detail fields needed to build / key the fraud row
  dcl-s cardNum char(16);
  dcl-s origDate char(6);
  dcl-s origTime char(6);
  dcl-s authType char(4);
  dcl-s expDate char(4);
  dcl-s msgSrc char(6);
  dcl-s respCd char(2);
  dcl-s respRsn char(4);
  dcl-s procCd packed(6:0);
  dcl-s tranAmt packed(12:2);
  dcl-s apprAmt packed(12:2);
  dcl-s mccCd char(4);
  dcl-s posMode packed(2:0);
  dcl-s merId char(15);
  dcl-s merNm char(22);
  dcl-s merCt char(13);
  dcl-s merSt char(2);
  dcl-s merZp char(9);
  dcl-s tranId char(15);
  dcl-s matchSt char(1);
  dcl-s curFraud char(1);
  dcl-s custId packed(9:0);

  dcl-s newFraud char(1);
  dcl-s authTs  timestamp;
  dcl-s tsStr   char(26);
  dcl-s rows    int(10);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  acctNum = commarea.acctId;
  d9 = commarea.selAuthDate;
  t9 = commarea.selAuthTime;

  // ---- read the selected PAUTDTL --------------------------------------
  exec sql
    select PA_CARD_NUM, PA_AUTH_ORIG_DATE, PA_AUTH_ORIG_TIME, PA_AUTH_TYPE,
           PA_CARD_EXPIRY_DATE, PA_MESSAGE_SOURCE, PA_AUTH_RESP_CODE,
           PA_AUTH_RESP_REASON, PA_PROCESSING_CODE, PA_TRANSACTION_AMT,
           PA_APPROVED_AMT, PA_MERCHANT_CAT_CODE, PA_POS_ENTRY_MODE,
           PA_MERCHANT_ID, PA_MERCHANT_NAME, PA_MERCHANT_CITY,
           PA_MERCHANT_STATE, PA_MERCHANT_ZIP, PA_TRANSACTION_ID,
           PA_MATCH_STATUS, PA_AUTH_FRAUD
      into :cardNum,:origDate,:origTime,:authType,:expDate,:msgSrc,:respCd,
           :respRsn,:procCd,:tranAmt,:apprAmt,:mccCd,:posMode,:merId,:merNm,
           :merCt,:merSt,:merZp,:tranId,:matchSt,:curFraud
      from CARDDEMO.PAUTDTL
     where PA_ACCT_ID = :acctNum
       and PA_AUTH_DATE_9C = :d9
       and PA_AUTH_TIME_9C = :t9;
  if sqlstate = '02000';
    return;                                       // nothing to mark
  endif;

  // get customer id for the fraud row
  exec sql
    select XREF_CUST_ID into :custId
      from CARDDEMO.CARDXREF where XREF_CARD_NUM = :cardNum
      fetch first 1 row only;

  // ---- toggle fraud flag (F report / R remove) ------------------------
  if curFraud = 'Y';
    newFraud = 'N';                               // PA-FRAUD-REMOVED
  else;
    newFraud = 'Y';                               // PA-FRAUD-CONFIRMED
  endif;

  // ---- update PAUTDTL : flag + report date ----------------------------
  exec sql
    update CARDDEMO.PAUTDTL
       set PA_AUTH_FRAUD    = :newFraud,
           PA_FRAUD_RPT_DATE = char(current date, ISO)
     where PA_ACCT_ID = :acctNum
       and PA_AUTH_DATE_9C = :d9
       and PA_AUTH_TIME_9C = :t9;

  // ---- AUTH_TS for the fraud row, from orig date/time -----------------
  monitor;
    tsStr = '20' + %subst(origDate:1:2) + '-' + %subst(origDate:3:2) + '-'
          + %subst(origDate:5:2) + '-' + %subst(origTime:1:2) + '.'
          + %subst(origTime:3:2) + '.' + %subst(origTime:5:2) + '.000000';
    authTs = %timestamp(tsStr : *iso0);
  on-error;
    authTs = %timestamp();
  endmonitor;

  // ---- AUTHFRDS upsert : INSERT, else UPDATE on duplicate key ---------
  exec sql
    insert into CARDDEMO.AUTHFRDS
      ( CARD_NUM, AUTH_TS, AUTH_TYPE, CARD_EXPIRY_DATE, MESSAGE_SOURCE,
        AUTH_RESP_CODE, AUTH_RESP_REASON, PROCESSING_CODE, TRANSACTION_AMT,
        APPROVED_AMT, MERCHANT_CATAGORY_CODE, POS_ENTRY_MODE, MERCHANT_ID,
        MERCHANT_NAME, MERCHANT_CITY, MERCHANT_STATE, MERCHANT_ZIP,
        TRANSACTION_ID, MATCH_STATUS, AUTH_FRAUD, FRAUD_RPT_DATE,
        ACCT_ID, CUST_ID )
    values
      ( :cardNum, :authTs, :authType, :expDate, :msgSrc, :respCd, :respRsn,
        char(:procCd), :tranAmt, :apprAmt, :mccCd, :posMode, :merId, :merNm,
        :merCt, :merSt, :merZp, :tranId, :matchSt, :newFraud, current date,
        :acctNum, :custId );

  if sqlstate = '23505';
    exec sql
      update CARDDEMO.AUTHFRDS
         set AUTH_FRAUD     = :newFraud,
             FRAUD_RPT_DATE = current date
       where CARD_NUM = :cardNum and AUTH_TS = :authTs;
  elseif sqlstate >= '02000';
    exec sql rollback;
    return;
  endif;

  exec sql commit;

  commarea.fromProgram = 'COPAUS2C';
  return;

end-proc;
