**FREE
// ===========================================================================
//  Program     : COSGN00C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/COSGN00C.cbl   (CICS sign-on, transaction CC00)
//  Function    : Validate User ID / Password against USRSEC, then route to
//                the admin menu (COADM01C) or main menu (COMEN01C) by type.
//
//  z/OS -> IBM i
//    BMS mapset COSGN00 (SEND/RECEIVE MAP) -> DDS display file COSGN00 (EXFMT)
//    CICS pseudo-conversation (RETURN TRANSID + COMMAREA) -> EXFMT loop in a
//      job-resident interactive program; state kept in local variables.
//    EXEC CICS READ DATASET(USRSEC)        -> embedded SQL SELECT on USRSEC
//    EXEC CICS XCTL PROGRAM(...) COMMAREA   -> CALLP(...) passing commarea DS
//    EIBAID DFHENTER / DFHPF3               -> response indicators 03 / *in03
// ===========================================================================

ctl-opt main(COSGN00C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COSGN00 workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

// downstream menus (CICS XCTL -> CALLP)
dcl-pr COADM01C extpgm('COADM01C'); ca likeds(cdemo_commarea_t); end-pr;
dcl-pr COMEN01C extpgm('COMEN01C'); ca likeds(cdemo_commarea_t); end-pr;

dcl-proc COSGN00C;
  dcl-pi *n end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);                          // CF03
    pcUser  ind pos(41);                         // position cursor to User ID
  end-ds;

  dcl-ds commarea likeds(cdemo_commarea_t) inz;

  dcl-s wsUserId  char(8);
  dcl-s wsUserPwd char(8);
  dcl-s dbPwd     char(8);
  dcl-s dbType    char(1);
  dcl-s dbFName   char(20);
  dcl-s dbLName   char(20);

  exec sql set option commit = *none, closqlcsr = *endmod;

  // ----- screen header (CICS would fill from EIBTRNID / ASKTIME) -----------
  TRNNAME = 'CC00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Sign-on)';
  PGMNAME = 'COSGN00C';
  populate_clock();

  // ----- conversation loop -------------------------------------------------
  dou dspInd.exitKey;                            // F3 = exit
    ERRMSG = ' ';
    dspInd.pcUser = *on;
    exfmt SGNREC;
    if dspInd.exitKey;
      leave;                                     // CICS SEND TEXT 'bye' + RETURN
    endif;

    // --- field presence checks (1000-PROCESS) ----------------------------
    if USERID = *blanks;
      ERRMSG = 'Please enter User ID ...';
      iter;
    endif;
    if PASSWD = *blanks;
      ERRMSG = 'Please enter Password ...';
      iter;
    endif;

    wsUserId = %xlate('abcdefghijklmnopqrstuvwxyz'
                     :'ABCDEFGHIJKLMNOPQRSTUVWXYZ' : USERID);
    wsUserPwd = %xlate('abcdefghijklmnopqrstuvwxyz'
                     :'ABCDEFGHIJKLMNOPQRSTUVWXYZ' : PASSWD);

    // --- USRSEC read (CICS READ DATASET) ---------------------------------
    exec sql
      select SEC_USR_PWD, SEC_USR_TYPE, SEC_USR_FNAME, SEC_USR_LNAME
        into :dbPwd, :dbType, :dbFName, :dbLName
        from CARDDEMO.USRSEC
       where SEC_USR_ID = :wsUserId;

    if sqlstate = '02000';                        // resp 13 : not found
      ERRMSG = 'User not found. Try again ...';
      iter;
    endif;
    if sqlstate >= '02000';                       // any other error
      ERRMSG = 'Unable to verify the User ...';
      iter;
    endif;

    if dbPwd <> wsUserPwd;
      ERRMSG = 'Wrong Password. Try again ...';
      iter;
    endif;

    // --- authenticated : build commarea and route (XCTL) -----------------
    clear commarea;
    commarea.fromProgram = 'COSGN00C';
    commarea.fromTranId  = 'CC00';
    commarea.userId      = wsUserId;
    commarea.userType    = dbType;
    commarea.pgmContext  = 0;                      // ENTER

    if dbType = 'A';
      commarea.toProgram = 'COADM01C';
      COADM01C(commarea);
    else;
      commarea.toProgram = 'COMEN01C';
      COMEN01C(commarea);
    endif;
    // returning from the menu re-displays sign-on (CICS would re-enter CC00)
  enddo;

  *inlr = *on;
  return;

  // ----- header clock : EIBDATE / ASKTIME equivalent -----------------------
  dcl-proc populate_clock;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    APPLID  = 'CARDDEMO';
    SYSID   = 'IBMI';
  end-proc;

end-proc;
