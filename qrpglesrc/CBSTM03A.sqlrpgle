**FREE
// ===========================================================================
//  Program     : CBSTM03A  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBSTM03A.CBL  (+ CBSTM03B I/O helper, folded in)
//  Function    : Print account statements from transaction data in two
//                formats: plain text and HTML. Iterate the card cross-ref;
//                for each account resolve the customer and account, list its
//                transactions with a running total, and emit a statement
//                block to both output files.
//
//  z/OS -> IBM i
//    STMT-FILE / HTML-FILE (QSAM)  -> IFS stream files (open/write/close)
//    CBSTM03B keyed I/O helper     -> direct DB2 selects
//    Output: /home/carddemo/STMT.TXT and /home/carddemo/STMT.HTML
// ===========================================================================

ctl-opt main(CBSTM03A) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

// ---- IFS (unix-type) APIs ----
dcl-pr ifsOpen int(10) extproc('open');
  path pointer value options(*string);
  oflag int(10) value;
  mode  uns(10) value options(*nopass);
end-pr;
dcl-pr ifsWrite int(10) extproc('write');
  fd  int(10) value;
  buf pointer value;
  len uns(10) value;
end-pr;
dcl-pr ifsClose int(10) extproc('close');
  fd int(10) value;
end-pr;

dcl-c O_WRCREATETRUNC 74;            // O_WRONLY(2)+O_CREAT(8)+O_TRUNC(64)
dcl-c MODE_RW 438;                   // 0666

dcl-proc CBSTM03A;
  dcl-pi *n end-pi;

  dcl-s txtFd int(10);
  dcl-s htmFd int(10);

  dcl-s cardNum char(16);
  dcl-s acctId  packed(11:0);
  dcl-s custId  packed(9:0);

  dcl-s fName char(25);
  dcl-s lName char(25);
  dcl-s addr1 char(50);
  dcl-s addr2 char(50);
  dcl-s addr3 char(80);
  dcl-s fico  packed(3:0);
  dcl-s currBal packed(12:2);

  dcl-s tId   char(16);
  dcl-s tDesc char(100);
  dcl-s tAmt  packed(11:2);
  dcl-s total packed(11:2);
  dcl-s acctCnt packed(9:0) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;

  txtFd = ifsOpen('/home/carddemo/STMT.TXT'  : O_WRCREATETRUNC : MODE_RW);
  htmFd = ifsOpen('/home/carddemo/STMT.HTML' : O_WRCREATETRUNC : MODE_RW);
  if txtFd < 0 or htmFd < 0;
    return;                           // IFS path not available
  endif;

  htm('<!DOCTYPE html>');
  htm('<html lang="en"><head><meta charset="utf-8">'
    + '<title>CardDemo Statements</title></head><body>');

  // ---- iterate the cross-reference (one statement per card/account) ------
  exec sql
    declare cXref cursor for
      select XREF_CARD_NUM, XREF_ACCT_ID, XREF_CUST_ID
        from CARDDEMO.CARDXREF order by XREF_ACCT_ID;
  exec sql open cXref;

  dow '1' = '1';
    exec sql fetch cXref into :cardNum, :acctId, :custId;
    if sqlstate = '02000';
      leave;
    endif;

    // 2000 customer + 3000 account
    exec sql
      select CUST_FIRST_NAME, CUST_LAST_NAME, CUST_ADDR_LINE_1,
             CUST_ADDR_LINE_2, CUST_ADDR_LINE_3, CUST_FICO_CREDIT_SCORE
        into :fName,:lName,:addr1,:addr2,:addr3,:fico
        from CARDDEMO.CUSTDAT where CUST_ID = :custId;
    if sqlstate = '02000';
      iter;
    endif;
    exec sql
      select ACCT_CURR_BAL into :currBal
        from CARDDEMO.ACCTDAT where ACCT_ID = :acctId;

    acctCnt += 1;
    total = 0;

    // ---- 5000 create statement : header (both formats) ------------------
    txt('*******************************START OF STATEMENT'
      + '*******************************');
    txt(%trim(fName) + ' ' + %trim(lName));
    txt(%trimr(addr1));
    txt(%trimr(addr2));
    txt(%trimr(addr3));
    txt('--------------------------------------------------------------------');
    txt('                                 Basic Details');
    txt('Account ID         :' + %char(acctId));
    txt('Current Balance    :' + %editc(currBal:'N'));
    txt('FICO Score         :' + %char(fico));
    txt('--------------------------------------------------------------------');
    txt('                              TRANSACTION SUMMARY');

    htm('<hr><table align="center" frame="box" style="width:60%;">');
    htm('<tr><td colspan="3"><b>START OF STATEMENT</b></td></tr>');
    htm('<tr><td colspan="3">' + %trim(fName) + ' ' + %trim(lName)
      + '</td></tr>');
    htm('<tr><td colspan="3">' + %trimr(addr1) + '</td></tr>');
    htm('<tr><td colspan="3">' + %trimr(addr2) + '</td></tr>');
    htm('<tr><td colspan="3">' + %trimr(addr3) + '</td></tr>');
    htm('<tr><td>Account ID</td><td>:</td><td>' + %char(acctId)
      + '</td></tr>');
    htm('<tr><td>Current Balance</td><td>:</td><td>' + %editc(currBal:'N')
      + '</td></tr>');
    htm('<tr><td>FICO Score</td><td>:</td><td>' + %char(fico) + '</td></tr>');
    htm('<tr><td colspan="3"><b>TRANSACTION SUMMARY</b></td></tr>');

    // ---- 4000 transactions for this card --------------------------------
    exec sql
      declare cTrn cursor for
        select TRAN_ID, TRAN_DESC, TRAN_AMT
          from CARDDEMO.TRANSACT where TRAN_CARD_NUM = :cardNum
         order by TRAN_ID;
    exec sql open cTrn;
    dow '1' = '1';
      exec sql fetch cTrn into :tId, :tDesc, :tAmt;
      if sqlstate = '02000';
        leave;
      endif;
      total += tAmt;
      txt(tId + ' ' + %subst(tDesc:1:50) + ' ' + %editc(tAmt:'N'));
      htm('<tr><td>' + tId + '</td><td>' + %trim(%subst(tDesc:1:50))
        + '</td><td align="right">' + %editc(tAmt:'N') + '</td></tr>');
    enddo;
    exec sql close cTrn;

    // ---- total + end ----------------------------------------------------
    txt('Total Transaction Amount       :' + %editc(total:'N'));
    txt('********************************END OF STATEMENT'
      + '********************************');
    txt(' ');
    htm('<tr><td colspan="2"><b>Total</b></td>'
      + '<td align="right"><b>' + %editc(total:'N') + '</b></td></tr>');
    htm('<tr><td colspan="3"><b>END OF STATEMENT</b></td></tr></table>');
  enddo;
  exec sql close cXref;

  htm('</body></html>');
  ifsClose(txtFd);
  ifsClose(htmFd);
  *inlr = *on;
  return;

  // -------- write one LF-terminated line to a stream file ----------------
  dcl-proc writeLn;
    dcl-pi *n;
      fd   int(10) value;
      text varchar(4096) const;
    end-pi;
    dcl-s buf varchar(4098);
    buf = %trimr(text) + x'25';        // EBCDIC LF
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
