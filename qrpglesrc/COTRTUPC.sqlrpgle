**FREE
// ===========================================================================
//  Program     : COTRTUPC  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-transaction-type-db2/cbl/COTRTUPC.cbl
//  Function    : Transaction Type maintenance (admin menu option 6, and the
//                target of U/D selections from COTRTLIC). Fetch a TRANTYPE
//                by code; F5 saves (UPDATE if it exists, else INSERT = add);
//                F6 deletes with a confirm step. Description is mandatory.
//
//  z/OS -> IBM i
//    DB2 cursor/SELECT + INSERT/UPDATE/DELETE  -> embedded SQL
//    READ-for-update + REWRITE                 -> optimistic UPDATE ... WHERE
//        type AND old-desc (0 rows = changed by another -> re-fetch)
//    Confirm-delete state machine              -> F6 arms, F6 again confirms
//    Entry from COTRTLIC: selTrtType prefilled; pgmContext 1=update / 2=delete
// ===========================================================================

ctl-opt main(COTRTUPC) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f COTRTUP workstn indds(dspInd);

/copy CARDDEMO/QCPYSRC,CDCOMMON

dcl-proc COTRTUPC;
  dcl-pi *n;
    commarea likeds(cdemo_commarea_t);
  end-pi;

  dcl-ds dspInd qualified;
    exitKey   ind pos(3);
    saveKey   ind pos(5);
    deleteKey ind pos(6);
    cancelKey ind pos(12);
  end-ds;

  dcl-s typeCd  char(2);
  dcl-s oldDesc char(50);
  dcl-s fetched ind;
  dcl-s existing ind;
  dcl-s delArmed ind;

  exec sql set option commit = *cs, closqlcsr = *endmod;

  TRNNAME = 'CT4U';
  TITLE01 = 'AWS Mainframe Modernization';
  TITLE02 = 'CardDemo  (Transaction Type Maint.)';
  PGMNAME = 'COTRTUPC';

  if commarea.selTrtType <> *blanks;
    TRTYPCD = commarea.selTrtType;
    fetch_type();
  endif;

  dou dspInd.exitKey;
    CURDATE = %char(%date() : *mdy/);
    CURTIME = %char(%time() : *hms.);
    ERRMSG = ' '; INFOMSG = ' ';
    exfmt COTRT2A;

    select;
    when dspInd.exitKey;
      leave;
    when dspInd.cancelKey;
      clear_all(); fetched = *off; delArmed = *off;
      INFOMSG = 'Cancelled.';
      iter;
    endsl;

    if TRTYPCD = *blanks;
      ERRMSG = 'Type Code can NOT be empty...'; iter;
    endif;

    select;
    when dspInd.saveKey;
      delArmed = *off;
      save_type();
    when dspInd.deleteKey;
      delete_type();
    other;                                         // ENTER = fetch
      delArmed = *off;
      fetch_type();
    endsl;
  enddo;

  return;

  // =========================================================================
  dcl-proc fetch_type;
    typeCd = TRTYPCD;
    exec sql
      select TRAN_TYPE_DESC into :oldDesc
        from CARDDEMO.TRANTYPE where TRAN_TYPE = :typeCd;
    if sqlstate = '02000';
      existing = *off;
      TRTYDSC = ' ';
      INFOMSG = 'Type not found. Enter a description and F5 to add it.';
    else;
      existing = *on;
      TRTYDSC = oldDesc;
      INFOMSG = 'Type fetched. Edit and F5 to save, or F6 to delete.';
    endif;
    fetched = *on;
  end-proc;

  // =========================================================================
  //  F5 : UPDATE if existing (optimistic), else INSERT (add)
  // =========================================================================
  dcl-proc save_type;
    dcl-s rows int(10);
    if TRTYDSC = *blanks;
      ERRMSG = 'Description can NOT be empty...'; return;
    endif;
    if not fetched or TRTYPCD <> typeCd;
      fetch_type();                                // resolve current state
    endif;

    if existing;
      exec sql
        update CARDDEMO.TRANTYPE
           set TRAN_TYPE_DESC = :TRTYDSC
         where TRAN_TYPE      = :typeCd
           and TRAN_TYPE_DESC = :oldDesc;
      rows = sqler3;
      if rows = 0;
        exec sql rollback;
        ERRMSG = 'Type changed by another user. Re-fetch (ENTER).';
        fetched = *off; return;
      endif;
      exec sql commit;
      oldDesc = TRTYDSC;
      INFOMSG = 'Transaction type ' + typeCd + ' updated successfully.';
    else;
      exec sql
        insert into CARDDEMO.TRANTYPE (TRAN_TYPE, TRAN_TYPE_DESC)
        values (:typeCd, :TRTYDSC);
      if sqlstate = '23505';
        ERRMSG = 'Type already exists. Press ENTER to fetch it.'; return;
      endif;
      if sqlstate >= '02000';
        exec sql rollback;
        ERRMSG = 'Unable to add type. SQLSTATE=' + sqlstate; return;
      endif;
      exec sql commit;
      existing = *on; oldDesc = TRTYDSC;
      INFOMSG = 'Transaction type ' + typeCd + ' added successfully.';
    endif;
  end-proc;

  // =========================================================================
  //  F6 : delete with a confirm step (press F6 once to arm, again to confirm)
  // =========================================================================
  dcl-proc delete_type;
    dcl-s rows int(10);
    if not fetched or TRTYPCD <> typeCd;
      fetch_type();
    endif;
    if not existing;
      ERRMSG = 'Type not found; nothing to delete.'; return;
    endif;
    if not delArmed;
      delArmed = *on;
      INFOMSG = 'Press F6 again to confirm deletion of type ' + typeCd + '.';
      return;
    endif;

    exec sql delete from CARDDEMO.TRANTYPE where TRAN_TYPE = :typeCd;
    rows = sqler3;
    if rows = 0;
      exec sql rollback;
      ERRMSG = 'Type no longer exists.';
    else;
      exec sql commit;
      INFOMSG = 'Transaction type ' + typeCd + ' deleted successfully.';
      clear_all();
    endif;
    delArmed = *off; fetched = *off;
  end-proc;

  dcl-proc clear_all;
    TRTYPCD = ' '; TRTYDSC = ' ';
  end-proc;

end-proc;
