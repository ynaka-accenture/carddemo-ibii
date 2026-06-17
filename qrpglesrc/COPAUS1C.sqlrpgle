**FREE
// ===========================================================================
//  Program     : COPAUS1C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-authorization-ims-db2-mq/cbl/COPAUS1C.cbl
//  Function    : Detail view of a single authorization message. Reached from
//                COPAUS0C with the selected composite key; read PAUTDTL and
//                display every field. F3 returns to the summary (COPAUS0C).
//
//  z/OS -> IBM i
//    IMS GU PAUTDTL by key (CDEMO-CPVD-PAU-SELECTED)
//        -> SELECT PAUTDTL WHERE acct + date_9c + time_9c (from commarea)
//    BMS COPAU01 -> DDS COPAUS1 (read-only detail)
// ===========================================================================

ctl-opt main(COPAUS1C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COPAUS1 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COPAUS1C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
  end-ds;

  dcl-s acctNum packed(11:0);
  dcl-s d9 packed(5:0);
  dcl-s t9 packed(9:0);

  // detail columns
  dcl-s cardNum char(16);
  dcl-s authType char(4);
  dcl-s origDate char(6);
  dcl-s origTime char(6);
  dcl-s apprAmt packed(12:2);
  dcl-s expDate char(4);
  dcl-s respCd char(2);
  dcl-s respRsn char(4);
  dcl-s procCd packed(6:0);
  dcl-s posMode packed(2:0);
  dcl-s msgSrc char(6);
  dcl-s mccCd char(4);
  dcl-s merId char(15);
  dcl-s merNm char(22);
  dcl-s merCt char(13);
  dcl-s merSt char(2);
  dcl-s merZp char(9);
  dcl-s matchSt char(1);
  dcl-s fraud char(1);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CP01';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Authorization Detail)';
  PGMNAME = 'COPAUS1C';

  acctNum = commarea.acctId;
  d9 = commarea.selAuthDate;
  t9 = commarea.selAuthTime;

  exec sql
    select PA_CARD_NUM, PA_AUTH_TYPE, PA_AUTH_ORIG_DATE, PA_AUTH_ORIG_TIME,
           PA_APPROVED_AMT, PA_CARD_EXPIRY_DATE, PA_AUTH_RESP_CODE,
           PA_AUTH_RESP_REASON, PA_PROCESSING_CODE, PA_POS_ENTRY_MODE,
           PA_MESSAGE_SOURCE, PA_MERCHANT_CAT_CODE, PA_MERCHANT_ID,
           PA_MERCHANT_NAME, PA_MERCHANT_CITY, PA_MERCHANT_STATE,
           PA_MERCHANT_ZIP, PA_MATCH_STATUS, PA_AUTH_FRAUD
      into :cardNum,:authType,:origDate,:origTime,:apprAmt,:expDate,:respCd,
           :respRsn,:procCd,:posMode,:msgSrc,:mccCd,:merId,:merNm,:merCt,
           :merSt,:merZp,:matchSt,:fraud
      from CARDDEMO.PAUTDTL
     where PA_ACCT_ID = :acctNum
       and PA_AUTH_DATE_9C = :d9
       and PA_AUTH_TIME_9C = :t9;

  if sqlstate = '02000';
    clear_fields();
    ERRMSG = 'Authorization detail not found.';
  else;
    CARDNUM = cardNum;
    AUTHTYP = authType;
    AUTHDT  = %subst(origDate:1:2) + '/' + %subst(origDate:3:2)
            + '/' + %subst(origDate:5:2);
    AUTHTM  = %subst(origTime:1:2) + ':' + %subst(origTime:3:2)
            + ':' + %subst(origTime:5:2);
    AUTHAMT = %editc(apprAmt:'N');
    CRDEXP  = expDate;
    AUTHRSP = respCd;
    AUTHRSN = respRsn;
    AUTHCD  = %char(procCd);
    POSEMD  = %char(posMode);
    AUTHSRC = msgSrc;
    MCCCD   = mccCd;
    MERID   = merId;
    MERNAME = merNm;
    MERCITY = merCt;
    MERST   = merSt;
    MERZIP  = merZp;
    AUTHMTC = matchSt;
    AUTHFRD = fraud;
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    exfmt COPAU1A;
    if dspInd.exitKey;
      leave;
    endif;
  enddo;

  // F3 : return to the summary (COPAUS0C)
  commarea.fromProgram = 'COPAUS1C';
  commarea.toProgram   = 'COPAUS0C';
  return;

  dcl-proc clear_fields;
    CARDNUM=' '; AUTHTYP=' '; AUTHDT=' '; AUTHTM=' '; AUTHAMT=' '; CRDEXP=' ';
    AUTHRSP=' '; AUTHRSN=' '; AUTHCD=' '; POSEMD=' '; AUTHSRC=' '; MCCCD=' ';
    MERID=' '; MERNAME=' '; MERCITY=' '; MERST=' '; MERZIP=' ';
    AUTHMTC=' '; AUTHFRD=' ';
  end-proc;

end-proc;
