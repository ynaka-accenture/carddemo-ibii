**FREE
// ===========================================================================
//  Program     : CBSTM03S  (IBM i / SQLRPGLE)  -- SHIFT-stage optimization
//  Replaces    : CBSTM03A (faithful Lift port; per-account transaction query)
//  Function    : Account statement generation, restructured to avoid the
//                N+1 query pattern. The Lift version opened a fresh
//                transaction cursor for every cross-reference row; this
//                version makes two ordered passes:
//                  - driver  : accounts (XREF + CUST + ACCT) ordered by card,
//                              with the per-card total pre-aggregated
//                  - detail  : all transactions ordered by card, merged in by
//                              a control break on card number
//                Output is the same TXT + HTML to IFS as CBSTM03A.
// ===========================================================================

ctl-opt main(CBSTM03S) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-pr ifsOpen int(10) extproc('open');
  path pointer value options(*string); oflag int(10) value;
  mode uns(10) value options(*nopass);
end-pr;
dcl-pr ifsWrite int(10) extproc('write');
  fd int(10) value; buf pointer value; len uns(10) value;
end-pr;
dcl-pr ifsClose int(10) extproc('close');
  fd int(10) value;
end-pr;
dcl-c O_WRCREATETRUNC 74;
dcl-c MODE_RW 438;

dcl-proc CBSTM03S;
  dcl-pi *n end-pi;

  dcl-s txtFd int(10);
  dcl-s htmFd int(10);

  // driver row (one per card/account)
  dcl-s dCard char(16);
  dcl-s dAcct packed(11:0);
  dcl-s dFn   char(25);
  dcl-s dLn   char(25);
  dcl-s dA1   char(50);
  dcl-s dA2   char(50);
  dcl-s dA3   char(80);
  dcl-s dFico packed(3:0);
  dcl-s dBal  packed(12:2);
  dcl-s dTot  packed(11:2);

  // detail row (transactions, ordered by card)
  dcl-s tCard char(16);
  dcl-s tId   char(16);
  dcl-s tDesc char(100);
  dcl-s tAmt  packed(11:2);
  dcl-s haveT ind inz(*off);

  exec sql set option commit = *none, closqlcsr = *endmod;

  txtFd = ifsOpen('/home/carddemo/STMT.TXT'  : O_WRCREATETRUNC : MODE_RW);
  htmFd = ifsOpen('/home/carddemo/STMT.HTML' : O_WRCREATETRUNC : MODE_RW);
  if txtFd < 0 or htmFd < 0;
    return;
  endif;
  htm('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
    + '<title>CardDemo Statements</title></head><body>');

  // ---- driver : accounts with per-card total pre-aggregated -----------
  exec sql
    declare cDrv cursor for
      select x.XREF_CARD_NUM, x.XREF_ACCT_ID,
             c.CUST_FIRST_NAME, c.CUST_LAST_NAME, c.CUST_ADDR_LINE_1,
             c.CUST_ADDR_LINE_2, c.CUST_ADDR_LINE_3, c.CUST_FICO_CREDIT_SCORE,
             a.ACCT_CURR_BAL,
             coalesce(tt.TOT,0)
        from CARDDEMO.CARDXREF x
        join CARDDEMO.CUSTDAT c on c.CUST_ID = x.XREF_CUST_ID
        join CARDDEMO.ACCTDAT a on a.ACCT_ID = x.XREF_ACCT_ID
        left join (select TRAN_CARD_NUM as CN, sum(TRAN_AMT) as TOT
                     from CARDDEMO.TRANSACT group by TRAN_CARD_NUM) tt
               on tt.CN = x.XREF_CARD_NUM
       order by x.XREF_CARD_NUM;
  exec sql open cDrv;

  // ---- detail : all transactions ordered by card (single pass) --------
  exec sql
    declare cDtl cursor for
      select TRAN_CARD_NUM, TRAN_ID, TRAN_DESC, TRAN_AMT
        from CARDDEMO.TRANSACT order by TRAN_CARD_NUM, TRAN_ID;
  exec sql open cDtl;
  exec sql fetch cDtl into :tCard,:tId,:tDesc,:tAmt;
  haveT = (sqlstate < '02000');

  dow '1' = '1';
    exec sql fetch cDrv into :dCard,:dAcct,:dFn,:dLn,:dA1,:dA2,:dA3,
                             :dFico,:dBal,:dTot;
    if sqlstate = '02000';
      leave;
    endif;

    // ---- statement header (both formats) ------------------------------
    txt('*******************************START OF STATEMENT'
      + '*******************************');
    txt(%trim(dFn) + ' ' + %trim(dLn));
    txt(%trimr(dA1)); txt(%trimr(dA2)); txt(%trimr(dA3));
    txt('--------------------------------------------------------------------');
    txt('Account ID         :' + %char(dAcct));
    txt('Current Balance    :' + %editc(dBal:'N'));
    txt('FICO Score         :' + %char(dFico));
    txt('                              TRANSACTION SUMMARY');
    htm('<hr><table align="center" frame="box" style="width:60%;">');
    htm('<tr><td colspan="3"><b>START OF STATEMENT</b></td></tr>');
    htm('<tr><td colspan="3">' + %trim(dFn) + ' ' + %trim(dLn) + '</td></tr>');
    htm('<tr><td>Account ID</td><td>:</td><td>' + %char(dAcct) + '</td></tr>');
    htm('<tr><td>Current Balance</td><td>:</td><td>' + %editc(dBal:'N')
      + '</td></tr>');
    htm('<tr><td>FICO Score</td><td>:</td><td>' + %char(dFico) + '</td></tr>');

    // ---- detail lines for this card (advance the merge cursor) --------
    dow haveT and tCard = dCard;
      txt(tId + ' ' + %subst(tDesc:1:50) + ' ' + %editc(tAmt:'N'));
      htm('<tr><td>' + tId + '</td><td>' + %trim(%subst(tDesc:1:50))
        + '</td><td align="right">' + %editc(tAmt:'N') + '</td></tr>');
      exec sql fetch cDtl into :tCard,:tId,:tDesc,:tAmt;
      haveT = (sqlstate < '02000');
    enddo;

    // ---- total (pre-aggregated, no second pass) -----------------------
    txt('Total Transaction Amount       :' + %editc(dTot:'N'));
    txt('********************************END OF STATEMENT'
      + '********************************');
    txt(' ');
    htm('<tr><td colspan="2"><b>Total</b></td><td align="right"><b>'
      + %editc(dTot:'N') + '</b></td></tr>');
    htm('<tr><td colspan="3"><b>END OF STATEMENT</b></td></tr></table>');
  enddo;
  exec sql close cDtl;
  exec sql close cDrv;

  htm('</body></html>');
  ifsClose(txtFd);
  ifsClose(htmFd);
  *inlr = *on;
  return;

  dcl-proc writeLn;
    dcl-pi *n; fd int(10) value; text varchar(4096) const; end-pi;
    dcl-s buf varchar(4098);
    buf = %trimr(text) + x'25';
    ifsWrite(fd : %addr(buf) + 2 : %len(buf));
  end-proc;
  dcl-proc txt;
    dcl-pi *n; t varchar(4096) const; end-pi;
    writeLn(txtFd : t);
  end-proc;
  dcl-proc htm;
    dcl-pi *n; t varchar(4096) const; end-pi;
    writeLn(htmFd : t);
  end-proc;

end-proc;
