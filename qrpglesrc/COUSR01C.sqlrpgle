**FREE
// ===========================================================================
//  Program     : COUSR01C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COUSR01C.cbl  (CICS user add, txn CU01, admin)
//  Function    : Add a new regular/admin user to USRSEC. All fields mandatory;
//                duplicate User ID is rejected (CICS DUPKEY/DUPREC).
//
//  z/OS -> IBM i
//    WRITE USRSEC          -> INSERT (SQLSTATE 23505 = duplicate user id)
//    BMS COUSR01           -> DDS COUSR01 (EXFMT)
// ===========================================================================

ctl-opt main(COUSR01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COUSR01 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COUSR01C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey  ind pos(3);
    clearKey ind pos(4);
  end-ds;

  dcl-s usrType char(1);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CU01';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Add User)';
  PGMNAME = 'COUSR01C';

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' ';
    exfmt COUSR1A;
    if dspInd.exitKey;
      leave;
    endif;
    if dspInd.clearKey;
      clear_fields();
      iter;
    endif;

    // ----- mandatory field edits (faithful order) -------------------------
    if FNAME = *blanks;
      ERRMSG = 'First Name can NOT be empty...'; iter;
    endif;
    if LNAME = *blanks;
      ERRMSG = 'Last Name can NOT be empty...'; iter;
    endif;
    if USERID = *blanks;
      ERRMSG = 'User ID can NOT be empty...'; iter;
    endif;
    if PASSWD = *blanks;
      ERRMSG = 'Password can NOT be empty...'; iter;
    endif;
    if USRTYPE = *blanks;
      ERRMSG = 'User Type can NOT be empty...'; iter;
    endif;
    usrType = %xlate('au':'AU':USRTYPE);
    if usrType <> 'A' and usrType <> 'U';
      ERRMSG = 'User Type must be A (admin) or U (user)...'; iter;
    endif;

    // ----- WRITE-USER-SEC-FILE --------------------------------------------
    exec sql
      insert into CARDDEMO.USRSEC
        ( SEC_USR_ID, SEC_USR_FNAME, SEC_USR_LNAME, SEC_USR_PWD,
          SEC_USR_TYPE, SEC_USR_FILLER )
      values
        ( :USERID, :FNAME, :LNAME, :PASSWD, :usrType, '' );

    if sqlstate = '23505';                          // DUPKEY / DUPREC
      ERRMSG = 'User ID already exists...';
      iter;
    endif;
    if sqlstate >= '02000';
      exec sql rollback;
      ERRMSG = 'Unable to add User. SQLSTATE=' + sqlstate;
      iter;
    endif;

    exec sql commit;
    ERRMSG = 'User ' + %trim(USERID) + ' has been added successfully.';
    clear_fields();
  enddo;

  return;

  dcl-proc clear_fields;
    FNAME = ' '; LNAME = ' '; USERID = ' '; PASSWD = ' '; USRTYPE = ' ';
  end-proc;

end-proc;
