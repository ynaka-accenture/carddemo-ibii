**FREE
// ===========================================================================
//  Program     : CBTRN02S  (IBM i / SQLRPGLE)  -- SHIFT-stage optimization
//  Replaces    : CBTRN02C (faithful Lift port; row-by-row posting)
//  Function    : Daily transaction posting, re-expressed as set-based SQL.
//                Validate every DALYTRAN row at once, post all valid rows in
//                bulk, merge category balances, and update account balances in
//                one pass -- instead of a per-record loop.
//
//  Validation (identical reason codes to CBTRN02C)
//    100 INVALID CARD NUMBER FOUND                  (no CARDXREF)
//    101 ACCOUNT RECORD NOT FOUND                   (no ACCTDAT)
//    102 OVERLIMIT TRANSACTION  (cyc_cr - cyc_db + amt) > credit_limit
//    103 TRANSACTION RECEIVED AFTER ACCT EXPIRATION (exp < orig date)
//
//  Posting (set-based equivalents of 2900 / 2700 / 2800)
//    2900 INSERT ... SELECT valid rows into TRANSACT
//    2700 MERGE INTO TCATBAL  (amt summed per acct+type+cat; insert if new)
//    2800 UPDATE ACCTDAT  curr_bal += sum(amt), cyc_credit/debit += by sign
//  All within one commit; rejects are listed with their reason on CDPRT.
// ===========================================================================

ctl-opt main(CBTRN02S) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBTRN02S;
  dcl-pi *n end-pi;

  dcl-s baseId  packed(16:0);
  dcl-s maxId   char(16);
  dcl-s ts      char(26);
  dcl-s nPost   int(10) inz(0);
  dcl-s nRej    int(10) inz(0);
  // reject reporting row
  dcl-s rId     char(16);
  dcl-s rReason packed(4:0);

  exec sql set option commit = *cs, closqlcsr = *endmod;

  ts = %char(%timestamp() : *iso0);
  exec sql select max(TRAN_ID) into :maxId from CARDDEMO.TRANSACT;
  if sqlstate = '02000' or maxId = *blanks;
    baseId = 0;
  else;
    baseId = %dec(maxId:16:0);
  endif;

  // ---- 1. classify every daily transaction once -----------------------
  //   reason = 0 valid, else 100/101/102/103 (first failing test wins)
  exec sql
    declare global temporary table SESSION.DT as (
      select d.DALYTRAN_ID            as ID,
             d.DALYTRAN_TYPE_CD       as TYPE_CD,
             d.DALYTRAN_CAT_CD        as CAT_CD,
             d.DALYTRAN_SOURCE        as SRC,
             d.DALYTRAN_DESC          as DESCR,
             d.DALYTRAN_AMT           as AMT,
             d.DALYTRAN_MERCHANT_ID   as MID,
             d.DALYTRAN_MERCHANT_NAME as MNAME,
             d.DALYTRAN_MERCHANT_CITY as MCITY,
             d.DALYTRAN_MERCHANT_ZIP  as MZIP,
             d.DALYTRAN_CARD_NUM      as CARD_NUM,
             d.DALYTRAN_ORIG_TS       as ORIG_TS,
             x.XREF_ACCT_ID           as ACCT_ID,
             case
               when x.XREF_ACCT_ID is null then 100
               when a.ACCT_ID       is null then 101
               when (a.ACCT_CURR_CYC_CREDIT - a.ACCT_CURR_CYC_DEBIT
                     + d.DALYTRAN_AMT) > a.ACCT_CREDIT_LIMIT then 102
               when a.ACCT_EXPIRAION_DATE < substr(d.DALYTRAN_ORIG_TS,1,10)
                    then 103
               else 0
             end                      as REASON
        from CARDDEMO.DALYTRAN d
        left join CARDDEMO.CARDXREF x on x.XREF_CARD_NUM = d.DALYTRAN_CARD_NUM
        left join CARDDEMO.ACCTDAT  a on a.ACCT_ID       = x.XREF_ACCT_ID
    ) with data with replace;

  // ---- 2. post valid rows into TRANSACT (bulk) ------------------------
  exec sql
    insert into CARDDEMO.TRANSACT
      ( TRAN_ID, TRAN_TYPE_CD, TRAN_CAT_CD, TRAN_SOURCE, TRAN_DESC,
        TRAN_AMT, TRAN_MERCHANT_ID, TRAN_MERCHANT_NAME, TRAN_MERCHANT_CITY,
        TRAN_MERCHANT_ZIP, TRAN_CARD_NUM, TRAN_ORIG_TS, TRAN_PROC_TS,
        TRAN_FILLER )
    select
      digits( dec( :baseId
              + row_number() over (order by ID), 16, 0) ),
      TYPE_CD, CAT_CD, SRC, DESCR, AMT, MID, MNAME, MCITY, MZIP,
      CARD_NUM, ORIG_TS, :ts, ''
      from SESSION.DT where REASON = 0;
  nPost = sqler3;

  // ---- 3. category balances : MERGE (bulk upsert) ---------------------
  exec sql
    merge into CARDDEMO.TCATBAL t
    using ( select ACCT_ID, TYPE_CD, CAT_CD, sum(AMT) as ADDAMT
              from SESSION.DT where REASON = 0
             group by ACCT_ID, TYPE_CD, CAT_CD ) s
       on t.TRANCAT_ACCT_ID = s.ACCT_ID
      and t.TRANCAT_TYPE_CD = s.TYPE_CD
      and t.TRANCAT_CD      = s.CAT_CD
    when matched then
      update set t.TRAN_CAT_BAL = t.TRAN_CAT_BAL + s.ADDAMT
    when not matched then
      insert (TRANCAT_ACCT_ID, TRANCAT_TYPE_CD, TRANCAT_CD, TRAN_CAT_BAL,
              TRAN_CAT_FILLER)
      values (s.ACCT_ID, s.TYPE_CD, s.CAT_CD, s.ADDAMT, '');

  // ---- 4. account balances : bulk update (sign-split cycle buckets) ----
  exec sql
    update CARDDEMO.ACCTDAT a
       set ACCT_CURR_BAL = ACCT_CURR_BAL
             + (select coalesce(sum(AMT),0) from SESSION.DT s
                 where s.ACCT_ID = a.ACCT_ID and s.REASON = 0),
           ACCT_CURR_CYC_CREDIT = ACCT_CURR_CYC_CREDIT
             + (select coalesce(sum(case when AMT >= 0 then AMT else 0 end),0)
                  from SESSION.DT s
                 where s.ACCT_ID = a.ACCT_ID and s.REASON = 0),
           ACCT_CURR_CYC_DEBIT = ACCT_CURR_CYC_DEBIT
             + (select coalesce(sum(case when AMT < 0 then AMT else 0 end),0)
                  from SESSION.DT s
                 where s.ACCT_ID = a.ACCT_ID and s.REASON = 0)
     where a.ACCT_ID in (select distinct ACCT_ID from SESSION.DT
                          where REASON = 0);

  exec sql commit;

  // ---- 5. report rejects with their reason ----------------------------
  put('START OF EXECUTION OF PROGRAM CBTRN02S (set-based)');
  exec sql
    declare cRej cursor for
      select ID, REASON from SESSION.DT where REASON <> 0 order by ID;
  exec sql open cRej;
  dow '1' = '1';
    exec sql fetch cRej into :rId, :rReason;
    if sqlstate = '02000';
      leave;
    endif;
    nRej += 1;
    put('REJECT ' + rId + ' reason=' + %char(rReason) + ' '
      + reasonText(rReason));
  enddo;
  exec sql close cRej;

  put('TRANSACTIONS POSTED    :' + %char(nPost));
  put('TRANSACTIONS REJECTED  :' + %char(nRej));
  put('END OF EXECUTION OF PROGRAM CBTRN02S');

  *inlr = *on;
  return;

  dcl-proc reasonText;
    dcl-pi *n varchar(50); r packed(4:0) const; end-pi;
    select;
    when r = 100; return 'INVALID CARD NUMBER FOUND';
    when r = 101; return 'ACCOUNT RECORD NOT FOUND';
    when r = 102; return 'OVERLIMIT TRANSACTION';
    when r = 103; return 'TRANSACTION RECEIVED AFTER ACCT EXPIRATION';
    other; return '';
    endsl;
  end-proc;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
