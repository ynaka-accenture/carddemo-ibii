**FREE
// ===========================================================================
//  Program     : COTRN01C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COTRN01C.cbl  (CICS transaction view, txn CT01)
//  Function    : Read one TRANSACT record by Tran ID and display all fields.
//                When entered from the list (COTRN00C), the selected Tran ID
//                is prefilled and fetched automatically (CDEMO-CT01-TRN-SELECTED).
//
//  z/OS -> IBM i
//    BMS COTRN01            -> DDS COTRN01 (EXFMT)
//    READ TRANSACT by id    -> SELECT by TRAN_ID
//    PF3 exit / PF5 back to caller (CDEMO-TO-PROGRAM)
// ===========================================================================

ctl-opt main(COTRN01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COTRN01 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COTRN01C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
    backKey ind pos(5);
  end-ds;

  dcl-s tranId   char(16);
  dcl-s autoRead ind;

  dcl-s dCard    char(16);
  dcl-s dType    char(2);
  dcl-s dCat     packed(4:0);
  dcl-s dSource  char(10);
  dcl-s dDesc    char(100);
  dcl-s dAmt     packed(11:2);
  dcl-s dMid     packed(9:0);
  dcl-s dMname   char(50);
  dcl-s dMcity   char(50);
  dcl-s dMzip    char(10);
  dcl-s dOrig    char(26);
  dcl-s dProc    char(26);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CT01';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (View Transaction)';
  PGMNAME = 'COTRN01C';

  // selection carried from the list -> prefill + auto fetch
  if commarea.selTranId <> *blanks;
    TRNIDIN  = commarea.selTranId;
    autoRead = *on;
  endif;

  dou dspInd.exitKey or dspInd.backKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' ';
    if not autoRead;
      exfmt COTRN1A;
      if dspInd.exitKey or dspInd.backKey;
        leave;
      endif;
    endif;
    autoRead = *off;

    // ----- validate : tran id mandatory -----------------------------------
    if TRNIDIN = *blanks;
      ERRMSG = 'Tran ID can NOT be empty...';
      iter;
    endif;
    tranId = TRNIDIN;

    // ----- READ-TRANSACT-FILE ---------------------------------------------
    exec sql
      select TRAN_CARD_NUM, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE,
             TRAN_DESC, TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME,
             TRAN_MERCHANT_CITY, TRAN_MERCHANT_ZIP, TRAN_ORIG_TS, TRAN_PROC_TS
        into :dCard, :dType, :dCat, :dSource, :dDesc, :dAmt, :dMid,
             :dMname, :dMcity, :dMzip, :dOrig, :dProc
        from CARDDEMO.TRANSACT
       where TRAN_ID = :tranId;
    if sqlstate = '02000';
      clear_detail();
      ERRMSG = 'Transaction ID NOT found...';
      iter;
    endif;

    // ----- populate -------------------------------------------------------
    TRNID   = tranId;
    CARDNUM = dCard;
    TTYPCD  = dType;
    TCATCD  = %char(dCat);
    TRNSRC  = dSource;
    TRNAMT  = %editc(dAmt:'N');
    TDESC   = dDesc;
    TORIGDT = dOrig;
    TPROCDT = dProc;
    MID     = %char(dMid);
    MNAME   = dMname;
    MCITY   = dMcity;
    MZIP    = dMzip;
  enddo;

  return;

  dcl-proc clear_detail;
    TRNID=' '; CARDNUM=' '; TTYPCD=' '; TCATCD=' '; TRNSRC=' ';
    TRNAMT=' '; TDESC=' '; TORIGDT=' '; TPROCDT=' ';
    MID=' '; MNAME=' '; MCITY=' '; MZIP=' ';
  end-proc;

end-proc;
