**FREE
// ===========================================================================
//  Program     : CORPT00C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CORPT00C.cbl  (CICS report request, txn CR00, admin)
//  Function    : Choose a report type (Monthly / Yearly / Custom range) and
//                submit the Transaction Detail Report batch. The COBOL builds
//                JCL for PROC=TRANREPT and writes it to the internal reader
//                (extra-partition TDQ); on IBM i this becomes an SBMJOB that
//                calls the batch report program with the date-range parameters.
//
//  z/OS -> IBM i
//    SUBMIT-JOB-TO-INTRDR (JCL -> INTRDR) -> SBMJOB CMD(CALL CBTRN03C ...)
//      Monthly : start = YYYY-MM-01 , end = today
//      Yearly  : start = YYYY-01-01 , end = today
//      Custom  : user start / end (validated YYYY-MM-DD, start <= end)
//    Submission is via QSYS2.QCMDEXC.
// ===========================================================================

ctl-opt main(CORPT00C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CORPT00 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc CORPT00C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
  end-ds;

  dcl-s startDate char(10);
  dcl-s endDate   char(10);
  dcl-s nPicked   int(5);

  exec sql set option commit = *none, closqlcsr = *endmod;

  TRNNAME = 'CR00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Transaction Reports)';
  PGMNAME = 'CORPT00C';

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt CORPT0A;
    if dspInd.exitKey;
      leave;
    endif;

    // ----- exactly one report type must be selected -----------------------
    nPicked = 0;
    if MONTHLY <> *blanks; nPicked += 1; endif;
    if YEARLY  <> *blanks; nPicked += 1; endif;
    if CUSTOM  <> *blanks; nPicked += 1; endif;
    if nPicked = 0;
      ERRMSG = 'Select one report type (Monthly, Yearly or Custom).';
      iter;
    endif;
    if nPicked > 1;
      ERRMSG = 'Select only one report type.';
      iter;
    endif;

    // ----- derive / validate the date range -------------------------------
    select;
    when MONTHLY <> *blanks;
      startDate = %char(%date() : *iso) ;
      startDate = %subst(startDate:1:8) + '01';   // first of current month
      endDate   = %char(%date() : *iso);
    when YEARLY <> *blanks;
      startDate = %subst(%char(%date():*iso):1:4) + '-01-01';
      endDate   = %char(%date() : *iso);
    other;                                          // CUSTOM
      startDate = SDTYYYY + '-' + SDTMM + '-' + SDTDD;
      endDate   = EDTYYYY + '-' + EDTMM + '-' + EDTDD;
      if not validDate(startDate) or not validDate(endDate);
        ERRMSG = 'Custom dates must be valid YYYY/MM/DD.';
        iter;
      endif;
      if startDate > endDate;
        ERRMSG = 'Start date must not be after end date.';
        iter;
      endif;
    endsl;

    // ----- confirm before submitting --------------------------------------
    if CONFIRM <> 'Y' and CONFIRM <> 'y';
      INFOMSG = 'Range ' + startDate + ' to ' + endDate
              + '. Enter Y in Confirm to submit.';
      iter;
    endif;

    submit_report();
  enddo;

  return;

  // =========================================================================
  //  SUBMIT-JOB-TO-INTRDR -> SBMJOB calling the batch report program
  // =========================================================================
  dcl-proc submit_report;
    dcl-s cmd varchar(512);
    cmd = 'SBMJOB CMD(CALL PGM(CARDDEMO/CBTRN03C) PARM('''
        + %trim(startDate) + ''' ''' + %trim(endDate)
        + ''')) JOB(TRANREPT) JOBQ(QGPL/QBATCH)';
    exec sql call qsys2.qcmdexc(:cmd);
    if sqlstate >= '02000';
      ERRMSG = 'Unable to submit the report job. SQLSTATE=' + sqlstate;
      return;
    endif;
    INFOMSG = 'Report job TRANREPT submitted for ' + %trim(startDate)
            + ' to ' + %trim(endDate) + '.';
    CONFIRM = ' ';
  end-proc;

  dcl-proc validDate;
    dcl-pi *n ind; s char(10) const; end-pi;
    dcl-s d date;
    monitor;
      d = %date(%trim(s):*iso);
      return *on;
    on-error;
      return *off;
    endmonitor;
  end-proc;

end-proc;
