**FREE
// ===========================================================================
//  Program     : COMEN01C  (IBM i / RPGLE faithful port)
//  Source COBOL: app/cbl/COMEN01C.cbl + cpy/COMEN02Y.cpy (menu option table)
//  Function    : Display the CardDemo main menu, validate the chosen option
//                against the option table (respecting user type), then route
//                (CICS XCTL) to the selected program passing the COMMAREA.
//
//  z/OS -> IBM i
//    BMS COMEN01 option lines OPTN001..n     -> subfile MENUSFL (DDS)
//    COMEN02Y table (num/name/program/type)  -> compile-time option array
//    EXEC CICS XCTL PROGRAM(opt-pgm)          -> dynamic CALLP extpgm(var)
//    Unauthorised option for user type        -> reject as in COBOL
// ===========================================================================

ctl-opt main(COMEN01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COMEN01 workstn indds(dspInd) sfile(MENUSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COMEN01C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);                          // CF03
  end-ds;

  // ----- menu option table (faithful to COMEN02Y, 11 entries) --------------
  dcl-ds opt qualified dim(11) ctdata perrcd(1);
    num  packed(2:0);
    name char(35);
    pgm  char(8);
    typ  char(1);
  end-ds;
  dcl-s OPT_COUNT int(5) inz(11);

  dcl-s rrn   packed(3:0);
  dcl-s i     int(5);
  dcl-s sel   packed(2:0);
  dcl-s target char(10);

  // ----- header ------------------------------------------------------------
  TRNNAME = 'CM00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Main Menu)';
  PGMNAME = 'COMEN01C';
  CURDATE = %char(%date() : *mdy/);
  CURTIME = %char(%time() : *hms.);

  // ----- conversation loop -------------------------------------------------
  dou dspInd.exitKey;
    ERRMSG = ' ';
    load_subfile();
    exfmt MENUCTL;
    if dspInd.exitKey;
      leave;                                      // F3 -> back to sign-on
    endif;

    sel = OPTION;
    // --- validate range (COBOL: 1 .. CDEMO-MENU-OPT-COUNT) ---------------
    if sel < 1 or sel > OPT_COUNT;
      ERRMSG = 'Please enter a valid option number ...';
      iter;
    endif;

    // --- authorise by user type ('U' visible to all; 'A' needs admin) ----
    if opt(sel).typ = 'A' and commarea.userType <> 'A';
      ERRMSG = 'No access. Admin option ...';
      iter;
    endif;

    // --- route (XCTL) : dynamic call passing the commarea ----------------
    target = %trim(opt(sel).pgm);
    commarea.fromProgram = 'COMEN01C';
    commarea.toProgram   = opt(sel).pgm;
    commarea.pgmContext  = 0;
    monitor;
      call_target(target : commarea);
    on-error;
      ERRMSG = %trim(target) + ' is not yet deployed on this system ...';
    endmonitor;
  enddo;

  return;     // back to caller (COSGN00C) -> sign-on screen

  // =========================================================================
  //  Load the subfile with the options the current user may see
  // =========================================================================
  dcl-proc load_subfile;
    dspInd_sflclr();
    rrn = 0;
    for i = 1 to OPT_COUNT;
      if opt(i).typ = 'U' or commarea.userType = 'A';
        rrn += 1;
        OPTNUM  = opt(i).num;
        OPTNAME = opt(i).name;
        write MENUSFL;
      endif;
    endfor;
    *in30 = (rrn > 0);                            // SFLDSP
    *in31 = *on;                                  // SFLDSPCTL
    ROW = 1;
  end-proc;

  dcl-proc dspInd_sflclr;
    *in30 = *off;                                 // SFLDSP off
    *in31 = *off;
    write MENUCTL;                                // SFLCLR (N30)
  end-proc;

  // =========================================================================
  //  Dynamic XCTL : EXTPGM accepts a variable program name on IBM i
  // =========================================================================
  dcl-proc call_target;
    dcl-pi *n;
      pgmName char(10) const;
      ca      likeds(cdemo_commarea_t);
    end-pi;
    dcl-pr dynPgm extpgm(pgmName);
      p likeds(cdemo_commarea_t);
    end-pr;
    dynPgm(ca);
  end-proc;

end-proc;

// ===========================================================================
//  Compile-time option table  (COMEN02Y : num / name / program / user-type)
// ===========================================================================
**CTDATA opt
 1Account View                       COACTVWCU
 2Account Update                     COACTUPCU
 3Credit Card List                   COCRDLICU
 4Credit Card View                   COCRDSLCU
 5Credit Card Update                 COCRDUPCU
 6Transaction List                   COTRN00CU
 7Transaction View                   COTRN01CU
 8Transaction Add                    COTRN02CU
 9Transaction Reports                CORPT00CU
10Bill Payment                       COBIL00CU
11Pending Authorization View         COPAUS0CU
