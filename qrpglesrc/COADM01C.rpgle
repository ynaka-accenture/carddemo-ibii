**FREE
// ===========================================================================
//  Program     : COADM01C  (IBM i / RPGLE faithful port)
//  Source COBOL: app/cbl/COADM01C.cbl + cpy/COADM02Y.cpy (admin option table)
//  Function    : Admin menu. Reached from sign-on when SEC-USR-TYPE = 'A'.
//                Lists admin functions and routes (XCTL) to the chosen one.
//
//  z/OS -> IBM i
//    COADM02Y table (num/name/program)  -> compile-time option array
//    BMS option lines                    -> subfile ADMSFL (DDS)
//    EXEC CICS XCTL PROGRAM(opt-pgm)      -> dynamic CALLP extpgm(var)
//  Options 5/6 (Transaction Type, COTRTLIC/COTRTUPC) belong to the
//  app-transaction-type-db2 add-on; routed the same way (monitor handles
//  not-yet-deployed targets).
// ===========================================================================

ctl-opt main(COADM01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COADM01 workstn indds(dspInd) sfile(ADMSFL:rrn);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COADM01C;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey ind pos(3);
  end-ds;

  // admin option table (faithful to COADM02Y, 6 entries)
  dcl-ds opt qualified dim(6) ctdata perrcd(1);
    num  packed(2:0);
    name char(35);
    pgm  char(8);
  end-ds;
  dcl-s OPT_COUNT int(5) inz(6);

  dcl-s rrn    packed(3:0);
  dcl-s i      int(5);
  dcl-s sel    packed(2:0);
  dcl-s target char(10);

  TRNNAME = 'CA00';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Admin Menu)';
  PGMNAME = 'COADM01C';

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' ';
    load_subfile();
    exfmt ADMCTL;
    if dspInd.exitKey;
      leave;                                       // back to sign-on
    endif;

    sel = OPTION;
    if sel < 1 or sel > OPT_COUNT;
      ERRMSG = 'Please enter a valid option number ...';
      iter;
    endif;

    target = %trim(opt(sel).pgm);
    commarea.fromProgram = 'COADM01C';
    commarea.toProgram   = opt(sel).pgm;
    commarea.pgmContext  = 0;
    monitor;
      call_target(target : commarea);
    on-error;
      ERRMSG = %trim(target) + ' is not yet deployed on this system ...';
    endmonitor;
  enddo;

  return;

  dcl-proc load_subfile;
    *in30 = *off; *in31 = *off;
    write ADMCTL;                                  // SFLCLR
    rrn = 0;
    for i = 1 to OPT_COUNT;
      rrn += 1;
      OPTNUM  = opt(i).num;
      OPTNAME = opt(i).name;
      write ADMSFL;
    endfor;
    *in30 = (rrn > 0);
    *in31 = *on;
    ROW = 1;
  end-proc;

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
//  Compile-time admin option table  (COADM02Y : num / name / program)
// ===========================================================================
**CTDATA opt
 1User List (Security)               COUSR00C
 2User Add (Security)                COUSR01C
 3User Update (Security)             COUSR02C
 4User Delete (Security)             COUSR03C
 5Transaction Type List/Update (Db2) COTRTLIC
 6Transaction Type Maintenance (Db2) COTRTUPC
