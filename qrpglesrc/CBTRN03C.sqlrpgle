**FREE
// ===========================================================================
//  Program     : CBTRN03C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBTRN03C.cbl
//  Function    : Transaction Detail Report. Read TRANSACT in a date range,
//                resolve account (CARDXREF), type description (TRANTYPE) and
//                category description (TRANCATG), and print a report with
//                per-page totals, per-account totals and a grand total.
//                Layout follows CVTRA07Y.
//
//  z/OS -> IBM i
//    DATEPARM file (start/end)  -> entry parameters (matches CORPT00C SBMJOB)
//    sequential TRANSACT read   -> SQL cursor (ORDER BY TRAN_ID) with the
//                                  XREF / TRANTYPE / TRANCATG lookups joined
//    Page break  : every 20 detail lines (WS-PAGE-SIZE = 20)
//    Account break: on consecutive change of account id (faithful to COBOL)
//    REPORT-FILE  -> printer file CDPRT
// ===========================================================================

ctl-opt main(CBTRN03C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-pr CBTRN03C extpgm('CBTRN03C');
  startDate char(10) const;
  endDate   char(10) const;
end-pr;

dcl-proc CBTRN03C;
  dcl-pi *n;
    startDate char(10) const;
    endDate   char(10) const;
  end-pi;

  dcl-c PAGE_SIZE 20;

  // current row
  dcl-s tranId   char(16);
  dcl-s acctId   packed(11:0);
  dcl-s typeCd   char(2);
  dcl-s typeDesc char(50);
  dcl-s catCd    packed(4:0);
  dcl-s catDesc  char(50);
  dcl-s source   char(10);
  dcl-s amt      packed(11:2);

  // totals & break control
  dcl-s lineCtr  packed(9:0) inz(0);
  dcl-s pageTot  packed(11:2) inz(0);
  dcl-s acctTot  packed(11:2) inz(0);
  dcl-s grandTot packed(11:2) inz(0);
  dcl-s lastAcct packed(11:0) inz(0);
  dcl-s firstTime ind inz(*on);

  exec sql set option commit = *none, closqlcsr = *endmod;

  write_report_header();

  // join the lookups so a detail line is fully resolved in one fetch
  exec sql
    declare cTrn cursor for
      select t.TRAN_ID, x.XREF_ACCT_ID, t.TRAN_TYPE_CD,
             coalesce(ty.TRAN_TYPE_DESC,''), t.TRAN_CAT_CD,
             coalesce(cg.TRAN_CAT_TYPE_DESC,''), t.TRAN_SOURCE, t.TRAN_AMT
        from CARDDEMO.TRANSACT t
        left join CARDDEMO.CARDXREF x on x.XREF_CARD_NUM = t.TRAN_CARD_NUM
        left join CARDDEMO.TRANTYPE ty on ty.TRAN_TYPE = t.TRAN_TYPE_CD
        left join CARDDEMO.TRANCATG cg on cg.TRAN_TYPE_CD = t.TRAN_TYPE_CD
                                      and cg.TRAN_CAT_CD  = t.TRAN_CAT_CD
       where substr(t.TRAN_PROC_TS,1,10) >= :startDate
         and substr(t.TRAN_PROC_TS,1,10) <= :endDate
       order by t.TRAN_ID;
  exec sql open cTrn;

  dow '1' = '1';
    exec sql fetch cTrn into :tranId,:acctId,:typeCd,:typeDesc,
                             :catCd,:catDesc,:source,:amt;
    if sqlstate = '02000';
      leave;
    endif;

    // ----- account control break (1120) --------------------------------
    if acctId <> lastAcct;
      if not firstTime;
        write_account_totals();
      else;
        firstTime = *off;
      endif;
      lastAcct = acctId;
    endif;

    // ----- detail (1100) : header / page break / accumulate / write -----
    write_transaction_report();
  enddo;
  exec sql close cTrn;

  // ----- end of file : final account, page and grand totals --------------
  if not firstTime;
    write_account_totals();
  endif;
  pageTot += 0;
  write_page_totals();
  write_grand_totals();

  *inlr = *on;
  return;

  // =========================================================================
  dcl-proc write_transaction_report;
    if lineCtr = 0;
      write_headers();
    endif;
    if %rem(lineCtr : PAGE_SIZE) = 0 and lineCtr > 0;
      write_page_totals();
      write_headers();
    endif;
    pageTot += amt;
    acctTot += amt;
    write_detail();
  end-proc;

  // -------- report layout (CVTRA07Y) --------------------------------------
  dcl-proc write_report_header;
    put('DALYREPT  Daily Transaction Report');
    put('Date Range: ' + startDate + ' to ' + endDate);
    put(' ');
  end-proc;

  dcl-proc write_headers;
    put('Transaction ID   Account ID  Transaction Type   '
      + 'Tran Category                Tran Source         Amount');
    put(*all'-');
    lineCtr += 2;
  end-proc;

  dcl-proc write_detail;
    dcl-s ln char(132);
    ln = tranId
       + ' ' + %char(acctId)
       + ' ' + typeCd + '-' + %subst(typeDesc:1:15)
       + ' ' + %editc(catCd:'X') + '-' + %subst(catDesc:1:29)
       + ' ' + source
       + '    ' + %editc(amt:'N');
    put(ln);
    lineCtr += 1;
  end-proc;

  dcl-proc write_page_totals;
    put('Page Total ' + dots(86) + ' ' + %editc(pageTot:'N'));
    grandTot += pageTot;
    pageTot = 0;
    lineCtr += 1;
  end-proc;

  dcl-proc write_account_totals;
    put('Account Total ' + dots(84) + ' ' + %editc(acctTot:'N'));
    acctTot = 0;
    lineCtr += 1;
  end-proc;

  dcl-proc write_grand_totals;
    put('Grand Total ' + dots(86) + ' ' + %editc(grandTot:'N'));
  end-proc;

  dcl-proc dots;
    dcl-pi *n char(90);
      n int(5) const;
    end-pi;
    return %subst('..........................................................'
                + '..................................................' : 1 : n);
  end-proc;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
