**FREE
// ===========================================================================
//  Program     : COUSR03C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COUSR03C.cbl  (CICS user delete, txn CU03, admin)
//  Function    : Fetch a USRSEC user (id prefilled when selected 'D' from the
//                list, CDEMO-CU03-USR-SELECTED), show the details read-only,
//                then on F5 delete the user after the "Press F5 to delete"
//                confirmation step.
//
//  z/OS -> IBM i
//    READ USRSEC + DELETE  -> SELECT (display) then DELETE by key
//    F5 = confirm/delete , F4 = clear , F3 = exit
// ===========================================================================

ctl-opt main(COUSR03C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COUSR03 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COUSR03C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey  ind pos(3);
    clearKey ind pos(4);
    delKey   ind pos(5);
  end-ds;

  dcl-s usrId   char(8);
  dcl-s fetched ind;

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CU03';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Delete User)';
  PGMNAME = 'COUSR03C';

  if commarea.selUserId <> *blanks;
    USRIDIN = commarea.selUserId;
    fetch_user();
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt COUSR3A;

    select;
    when dspInd.exitKey;
      leave;
    when dspInd.clearKey;
      clear_all();
      fetched = *off;
      iter;
    endsl;

    if USRIDIN = *blanks;
      ERRMSG = 'User ID can NOT be empty...'; iter;
    endif;

    if dspInd.delKey;
      if not fetched or USRIDIN <> usrId;
        ERRMSG = 'Fetch the user (ENTER) before F5=Delete.'; iter;
      endif;
      delete_user();
      iter;
    endif;

    // ENTER : fetch and show, prompt to confirm deletion
    fetch_user();
  enddo;

  return;

  // =========================================================================
  dcl-proc fetch_user;
    usrId = USRIDIN;
    exec sql
      select SEC_USR_FNAME, SEC_USR_LNAME, SEC_USR_TYPE
        into :FNAME, :LNAME, :USRTYPE
        from CARDDEMO.USRSEC where SEC_USR_ID = :usrId;
    if sqlstate = '02000';
      clear_all();
      ERRMSG = 'User ' + %trim(usrId) + ' not found...';
      fetched = *off;
      return;
    endif;
    fetched = *on;
    INFOMSG = 'Press F5 key to delete this user ...';
  end-proc;

  // =========================================================================
  dcl-proc delete_user;
    dcl-s rows int(10);
    exec sql
      delete from CARDDEMO.USRSEC where SEC_USR_ID = :usrId;
    rows = sqler3;
    if rows = 0;
      exec sql rollback;
      ERRMSG = 'User ' + %trim(usrId) + ' no longer exists.';
      fetched = *off;
      return;
    endif;
    if sqlstate >= '02000';
      exec sql rollback;
      ERRMSG = 'Unable to delete User. SQLSTATE=' + sqlstate;
      return;
    endif;
    exec sql commit;
    clear_all();
    USRIDIN = ' ';
    fetched = *off;
    INFOMSG = 'User ' + %trim(usrId) + ' has been deleted successfully.';
  end-proc;

  dcl-proc clear_all;
    FNAME = ' '; LNAME = ' '; USRTYPE = ' ';
  end-proc;

end-proc;
