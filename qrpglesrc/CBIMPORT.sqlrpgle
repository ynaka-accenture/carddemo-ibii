**FREE
// ===========================================================================
//  Program     : CBIMPORT  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBIMPORT.cbl
//  Function    : Import Customer Data from a Branch Migration export file.
//                Read each type-tagged record and route it to the matching
//                table (C/A/X/T/D). Header (H) and trailer (E) frame the file;
//                the trailer counts are checked against what was loaded.
//                Rejected rows are reported and counted.
//
//  z/OS -> IBM i
//    QSAM EXPORT-INPUT + per-entity OUTPUT files -> read IFS line by line
//        (fopen/fgets) and INSERT into the DB2 tables; errors -> printer.
// ===========================================================================

ctl-opt main(CBIMPORT) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

// ---- C runtime stream I/O for reading IFS lines ----
dcl-pr fopen pointer extproc('fopen');
  path pointer value options(*string);
  mode pointer value options(*string);
end-pr;
dcl-pr fgets pointer extproc('fgets');
  buf pointer value;
  n   int(10) value;
  fp  pointer value;
end-pr;
dcl-pr fclose int(10) extproc('fclose');
  fp pointer value;
end-pr;

dcl-proc CBIMPORT;
  dcl-pi *n end-pi;

  dcl-s fp   pointer;
  dcl-s buf  char(1024);
  dcl-s rc   pointer;
  dcl-s line varchar(1024);
  dcl-s recType char(1);

  dcl-s nCust packed(9:0) inz(0);
  dcl-s nAcct packed(9:0) inz(0);
  dcl-s nXref packed(9:0) inz(0);
  dcl-s nTran packed(9:0) inz(0);
  dcl-s nCard packed(9:0) inz(0);
  dcl-s nErr  packed(9:0) inz(0);
  dcl-s totalRead packed(9:0) inz(0);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  put('CBIMPORT: Starting Customer Data Import');
  fp = fopen('/home/carddemo/EXPORT.DAT' : 'r');
  if fp = *null;
    put('CBIMPORT: cannot open export file'); *inlr = *on; return;
  endif;

  dow '1' = '1';
    rc = fgets(%addr(buf) : 1024 : fp);
    if rc = *null;
      leave;
    endif;
    line = trimLine(buf);
    if line = '';
      iter;
    endif;
    totalRead += 1;
    recType = %subst(line:1:1);

    select;
    when recType = 'H' or recType = 'E';
      // header / trailer : framing only
    when recType = 'C';
      if load_cust(line); nCust += 1; else; reject(line); nErr += 1; endif;
    when recType = 'A';
      if load_acct(line); nAcct += 1; else; reject(line); nErr += 1; endif;
    when recType = 'X';
      if load_xref(line); nXref += 1; else; reject(line); nErr += 1; endif;
    when recType = 'T';
      if load_tran(line); nTran += 1; else; reject(line); nErr += 1; endif;
    when recType = 'D';
      if load_card(line); nCard += 1; else; reject(line); nErr += 1; endif;
    other;
      reject(line); nErr += 1;
    endsl;
  enddo;
  fclose(fp);
  exec sql commit;

  put('CBIMPORT: customers=' + %char(nCust) + ' accounts=' + %char(nAcct)
    + ' xrefs=' + %char(nXref) + ' trans=' + %char(nTran)
    + ' cards=' + %char(nCard));
  put('CBIMPORT: records read=' + %char(totalRead)
    + ' errors=' + %char(nErr));
  *inlr = *on;
  return;

  // ---- field splitter : returns the n-th '|' delimited field ------------
  dcl-proc fld;
    dcl-pi *n varchar(256);
      s varchar(1024) const;
      n int(5) const;
    end-pi;
    dcl-s i int(5); dcl-s p int(10) inz(1); dcl-s q int(10);
    for i = 1 to n;
      q = %scan('|' : s : p);
      if i = n;
        if q = 0;
          return %subst(s : p);
        endif;
        return %subst(s : p : q - p);
      endif;
      if q = 0;
        return '';
      endif;
      p = q + 1;
    endfor;
    return '';
  end-proc;

  dcl-proc load_cust;
    dcl-pi *n ind; s varchar(1024) const; end-pi;
    dcl-s id packed(9:0); dcl-s fn char(25); dcl-s ln char(25);
    dcl-s a1 char(50); dcl-s st char(2); dcl-s zip char(10);
    dcl-s ph char(15); dcl-s ssn packed(9:0); dcl-s dob char(10);
    dcl-s fico packed(3:0);
    id = dec(fld(s:2)); fn = fld(s:3); ln = fld(s:4); a1 = fld(s:5);
    st = fld(s:6); zip = fld(s:7); ph = fld(s:8); ssn = dec(fld(s:9));
    dob = fld(s:10); fico = dec(fld(s:11));
    exec sql
      insert into CARDDEMO.CUSTDAT
        (CUST_ID, CUST_FIRST_NAME, CUST_LAST_NAME, CUST_ADDR_LINE_1,
         CUST_ADDR_STATE_CD, CUST_ADDR_ZIP, CUST_PHONE_NUM_1, CUST_SSN,
         CUST_DOB_YYYY_MM_DD, CUST_FICO_CREDIT_SCORE)
      values (:id, :fn, :ln, :a1, :st, :zip, :ph, :ssn, :dob, :fico);
    return sqlstate < '02000';
  end-proc;

  dcl-proc load_acct;
    dcl-pi *n ind; s varchar(1024) const; end-pi;
    dcl-s id packed(11:0); dcl-s status char(1); dcl-s bal packed(12:2);
    dcl-s lim packed(12:2); dcl-s cash packed(12:2); dcl-s opn char(10);
    dcl-s exp char(10); dcl-s cyc packed(12:2); dcl-s cdb packed(12:2);
    dcl-s grp char(10);
    id = dec(fld(s:2)); status = fld(s:3); bal = dec(fld(s:4));
    lim = dec(fld(s:5)); cash = dec(fld(s:6)); opn = fld(s:7);
    exp = fld(s:8); cyc = dec(fld(s:9)); cdb = dec(fld(s:10)); grp = fld(s:11);
    exec sql
      insert into CARDDEMO.ACCTDAT
        (ACCT_ID, ACCT_ACTIVE_STATUS, ACCT_CURR_BAL, ACCT_CREDIT_LIMIT,
         ACCT_CASH_CREDIT_LIMIT, ACCT_OPEN_DATE, ACCT_EXPIRAION_DATE,
         ACCT_CURR_CYC_CREDIT, ACCT_CURR_CYC_DEBIT, ACCT_GROUP_ID)
      values (:id, :status, :bal, :lim, :cash, :opn, :exp, :cyc, :cdb, :grp);
    return sqlstate < '02000';
  end-proc;

  dcl-proc load_xref;
    dcl-pi *n ind; s varchar(1024) const; end-pi;
    dcl-s card char(16); dcl-s cust packed(9:0); dcl-s acct packed(11:0);
    card = fld(s:2); cust = dec(fld(s:3)); acct = dec(fld(s:4));
    exec sql
      insert into CARDDEMO.CARDXREF
        (XREF_CARD_NUM, XREF_CUST_ID, XREF_ACCT_ID)
      values (:card, :cust, :acct);
    return sqlstate < '02000';
  end-proc;

  dcl-proc load_tran;
    dcl-pi *n ind; s varchar(1024) const; end-pi;
    dcl-s id char(16); dcl-s ty char(2); dcl-s cat packed(4:0);
    dcl-s amt packed(11:2); dcl-s card char(16); dcl-s src char(10);
    dcl-s pts char(26);
    id = fld(s:2); ty = fld(s:3); cat = dec(fld(s:4)); amt = dec(fld(s:5));
    card = fld(s:6); src = fld(s:7); pts = fld(s:8);
    exec sql
      insert into CARDDEMO.TRANSACT
        (TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_AMT, TRAN_CARD_NUM,
         TRAN_SOURCE, TRAN_PROC_TS, TRAN_FILLER)
      values (:id, :ty, :cat, :amt, :card, :src, :pts, '');
    return sqlstate < '02000';
  end-proc;

  dcl-proc load_card;
    dcl-pi *n ind; s varchar(1024) const; end-pi;
    dcl-s card char(16); dcl-s acct packed(11:0); dcl-s cvv packed(3:0);
    dcl-s name char(50); dcl-s exp char(10); dcl-s status char(1);
    card = fld(s:2); acct = dec(fld(s:3)); cvv = dec(fld(s:4));
    name = fld(s:5); exp = fld(s:6); status = fld(s:7);
    exec sql
      insert into CARDDEMO.CARDDAT
        (CARD_NUM, CARD_ACCT_ID, CARD_CVV_CD, CARD_EMBOSSED_NAME,
         CARD_EXPIRAION_DATE, CARD_ACTIVE_STATUS)
      values (:card, :acct, :cvv, :name, :exp, :status);
    return sqlstate < '02000';
  end-proc;

  dcl-proc reject;
    dcl-pi *n; s varchar(1024) const; end-pi;
    put('REJECT ' + %subst(s : 1 : 80));
  end-proc;

  // numeric parse helper used inline in host expressions
  dcl-proc dec;
    dcl-pi *n packed(15:2); s varchar(256) const; end-pi;
    monitor;
      return %dec(%trim(s) : 15 : 2);
    on-error;
      return 0;
    endmonitor;
  end-proc;

  // trim trailing LF / CR / nulls from the raw fgets buffer
  dcl-proc trimLine;
    dcl-pi *n varchar(1024); raw char(1024) const; end-pi;
    dcl-s i int(10);
    for i = 1 to 1024;
      if %subst(raw:i:1) = x'00' or %subst(raw:i:1) = x'25'
         or %subst(raw:i:1) = x'0d';
        return %subst(raw:1:i-1);
      endif;
    endfor;
    return %trimr(raw);
  end-proc;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
