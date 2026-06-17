**FREE
// ===========================================================================
//  Program     : COUSR02C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COUSR02C.cbl  (CICS user update, txn CU02, admin)
//  Function    : Fetch a USRSEC user (id prefilled when selected from the list,
//                CDEMO-CU02-USR-SELECTED), edit name/password/type, and on F5
//                update it. "No changes" is reported when nothing was modified
//                (USR-MODIFIED-YES). Update is optimistic on the fetched values.
//
//  z/OS -> IBM i
//    READ USRSEC (+UPDATE) / REWRITE -> SELECT then optimistic UPDATE ... WHERE
//        id AND <all OLD values>  (0 rows = changed by another user)
// ===========================================================================

ctl-opt main(COUSR02C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COUSR02 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COUSR02C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey  ind pos(3);
    clearKey ind pos(4);
    saveKey  ind pos(5);
  end-ds;

  dcl-s usrId    char(8);
  dcl-s fetched  ind;
  // OLD snapshot
  dcl-ds old qualified;
    fname char(20);
    lname char(20);
    pwd   char(8);
    utype char(1);
  end-ds;
  dcl-s newType char(1);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CU02';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Update User)';
  PGMNAME = 'COUSR02C';

  if commarea.selUserId <> *blanks;
    USRIDIN = commarea.selUserId;
    fetch_user();
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt COUSR2A;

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

    if dspInd.saveKey;
      if not fetched or USRIDIN <> usrId;
        ERRMSG = 'Fetch the user (ENTER) before F5=Save.'; iter;
      endif;
      save_user();
      iter;
    endif;

    // ENTER : fetch (or re-fetch if the id changed)
    fetch_user();
  enddo;

  return;

  // =========================================================================
  dcl-proc fetch_user;
    usrId = USRIDIN;
    exec sql
      select SEC_USR_FNAME, SEC_USR_LNAME, SEC_USR_PWD, SEC_USR_TYPE
        into :old.fname, :old.lname, :old.pwd, :old.utype
        from CARDDEMO.USRSEC where SEC_USR_ID = :usrId;
    if sqlstate = '02000';
      clear_all();
      ERRMSG = 'User ' + %trim(usrId) + ' not found...';
      fetched = *off;
      return;
    endif;
    FNAME = old.fname; LNAME = old.lname;
    PASSWD = old.pwd;  USRTYPE = old.utype;
    fetched = *on;
    INFOMSG = 'User fetched. Edit fields then F5 to save.';
  end-proc;

  // =========================================================================
  dcl-proc save_user;
    dcl-s rows int(10);
    // mandatory edits
    if FNAME = *blanks;   ERRMSG = 'First Name can NOT be empty...'; return; endif;
    if LNAME = *blanks;   ERRMSG = 'Last Name can NOT be empty...';  return; endif;
    if PASSWD = *blanks;  ERRMSG = 'Password can NOT be empty...';   return; endif;
    if USRTYPE = *blanks; ERRMSG = 'User Type can NOT be empty...';  return; endif;
    newType = %xlate('au':'AU':USRTYPE);
    if newType <> 'A' and newType <> 'U';
      ERRMSG = 'User Type must be A or U...'; return;
    endif;

    // modification detection (USR-MODIFIED-YES)
    if FNAME = old.fname and LNAME = old.lname
       and PASSWD = old.pwd and newType = old.utype;
      INFOMSG = 'No changes detected.';
      return;
    endif;

    // optimistic update on the fetched values
    exec sql
      update CARDDEMO.USRSEC
         set SEC_USR_FNAME = :FNAME,
             SEC_USR_LNAME = :LNAME,
             SEC_USR_PWD   = :PASSWD,
             SEC_USR_TYPE  = :newType
       where SEC_USR_ID    = :usrId
         and SEC_USR_FNAME = :old.fname
         and SEC_USR_LNAME = :old.lname
         and SEC_USR_PWD   = :old.pwd
         and SEC_USR_TYPE  = :old.utype;
    rows = sqler3;
    if rows = 0;
      exec sql rollback;
      ERRMSG = 'User changed by another admin since fetch. Re-fetch (ENTER).';
      fetched = *off;
      return;
    endif;
    exec sql commit;
    INFOMSG = 'User ' + %trim(usrId) + ' has been updated successfully.';
    // refresh snapshot
    old.fname = FNAME; old.lname = LNAME; old.pwd = PASSWD; old.utype = newType;
  end-proc;

  dcl-proc clear_all;
    FNAME = ' '; LNAME = ' '; PASSWD = ' '; USRTYPE = ' ';
  end-proc;

end-proc;
