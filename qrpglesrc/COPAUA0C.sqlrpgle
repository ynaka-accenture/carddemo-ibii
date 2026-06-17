**FREE
// ===========================================================================
//  Program     : COPAUA0C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app-authorization-ims-db2-mq/cbl/COPAUA0C.cbl  (CICS+IMS+MQ)
//  Application : CardDemo Authorization extension - request processor
//
//  z/OS -> IBM i translation
//    MQ (MQGET/MQPUT)            -> IBM MQ for i, identical MQI (LIBMQM)
//    CICS transaction CP00       -> MQ trigger monitor starts this program
//                                   (MQTMC2 trigger message), or run standalone
//    IMS HIDAM DBPAUTP0          -> DB2 PAUTSUM (root) + PAUTDTL (child)
//        EXEC DLI GU PAUTSUM0    -> SELECT FROM PAUTSUM WHERE acct
//        ISRT/REPL summary       -> INSERT / UPDATE PAUTSUM
//        ISRT detail child       -> INSERT PAUTDTL
//    VSAM CARDXREF/ACCTDAT       -> embedded SQL on the core tables
//
//  Business decision reproduced exactly (COBOL 6000-MAKE-DECISION):
//    available = credit-limit - credit-balance   (PAUTSUM if present,
//                                                  else ACCTDAT master)
//    if transaction-amt > available -> DECLINE (insufficient fund)
//    no account/card/customer       -> DECLINE
//    resp '00' approved (amt=req)   /  resp '05' declined (amt=0)
//    reason: 3100 not-found 4100 insuf 4200 card-inactive 4300 acct-closed
//            5100 card-fraud 5200 merchant-fraud 9000 other 0000 approved
// ===========================================================================

ctl-opt main(COPAUA0C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO') bnddir('QC2LE');

/copy QMQM/QRPGLESRC,CMQG          // MQI constants  (MQMD, MQGMO, MQPMO ...)
/copy QMQM/QRPGLESRC,CMQOTYPG      // object type constants

// -------- MQI procedure prototypes (LIBMQM service program) -----------------
dcl-pr MQCONN extproc('MQCONN');
  qmgr char(48) const; hconn int(10); cc int(10); rc int(10);
end-pr;
dcl-pr MQOPEN extproc('MQOPEN');
  hconn int(10) value; objdesc char(*); opt int(10) value;
  hobj int(10); cc int(10); rc int(10);
end-pr;
dcl-pr MQGET extproc('MQGET');
  hconn int(10) value; hobj int(10) value; msgdesc char(*);
  gmo char(*); buflen int(10) value; buf char(*); datalen int(10);
  cc int(10); rc int(10);
end-pr;
dcl-pr MQPUT extproc('MQPUT');
  hconn int(10) value; hobj int(10) value; msgdesc char(*);
  pmo char(*); buflen int(10) value; buf char(*); cc int(10); rc int(10);
end-pr;
dcl-pr MQCLOSE extproc('MQCLOSE');
  hconn int(10) value; hobj int(10); opt int(10) value;
  cc int(10); rc int(10);
end-pr;
dcl-pr MQDISC extproc('MQDISC');
  hconn int(10); cc int(10); rc int(10);
end-pr;

dcl-proc COPAUA0C;
  dcl-pi *n end-pi;

  // ---- request / reply message layouts (CCPAURQY / CCPAURLY) --------------
  dcl-ds rq qualified;
    authDate    char(6);
    authTime    char(6);
    cardNum     char(16);
    authType    char(4);
    cardExpiry  char(4);
    msgType     char(6);
    msgSource   char(6);
    procCode    zoned(6:0);
    tranAmt     char(13);           // +9(10).99 display -> parsed to packed
    mcc         char(4);
    acqrCountry char(3);
    posEntry    zoned(2:0);
    merchId     char(15);
    merchName   char(22);
    merchCity   char(13);
    merchState  char(2);
    merchZip    char(9);
    tranId      char(15);
  end-ds;
  dcl-ds rl qualified;
    cardNum     char(16);
    tranId      char(15);
    authIdCode  char(6);
    respCode    char(2);
    respReason  char(4);
    apprAmt     char(13);
  end-ds;

  // ---- MQI work areas ------------------------------------------------------
  dcl-s hConn   int(10);
  dcl-s hReqQ   int(10);
  dcl-s hRepQ   int(10);
  dcl-s cc      int(10);
  dcl-s rc      int(10);
  dcl-s dataLen int(10);
  dcl-s replyQName char(48);
  dcl-ds md  likeds(MQMD) inz(*likeds);
  dcl-ds gmo likeds(MQGMO) inz(*likeds);
  dcl-ds pmo likeds(MQPMO) inz(*likeds);

  // ---- decision work -------------------------------------------------------
  dcl-s wsTranAmt   packed(12:2);
  dcl-s wsAvailAmt  packed(12:2);
  dcl-s declineFlg  ind;
  dcl-s reason      char(4);
  dcl-s foundSum    ind;
  dcl-s foundAcct   ind;
  // looked-up account / customer / card facts
  dcl-s acctId      packed(11:0);
  dcl-s custId      packed(9:0);
  dcl-s acctLimit   packed(12:2);
  dcl-s acctBal     packed(12:2);
  dcl-s acctStatus  char(1);
  dcl-s cardStatus  char(1);
  dcl-s sumLimit    packed(12:2);
  dcl-s sumBal      packed(12:2);

  exec sql set option commit = *none, closqlcsr = *endmod;

  // ===== connect + open request and reply queues ===========================
  MQCONN('CARDDEMO' : hConn : cc : rc);
  open_queue('CARDDEMO.AUTH.REQUEST' : MQOO_INPUT_AS_Q_DEF : hReqQ);

  // ===== message-driven loop (COBOL: MQGET until no message available) =====
  dow '1' = '1';
    md  = *likeds;
    gmo = *likeds;
    gmo.Options = MQGMO_WAIT + MQGMO_CONVERT;
    gmo.WaitInterval = 5000;                    // 5s, then drain & end
    MQGET(hConn : hReqQ : md : gmo : %size(rq) : rq : dataLen : cc : rc);
    if rc = MQRC_NO_MSG_AVAILABLE;
      leave;
    endif;
    if cc <> MQCC_OK;
      leave;
    endif;
    replyQName = md.ReplyToQ;                    // save reply destination

    reset_decision();
    parse_amount();
    lookup_account();                            // xref -> acct (+ pautsum)
    make_decision();                             // 6000 faithful
    persist_pending_auth();                      // ISRT/REPL summary + detail
    send_reply();                                // MQPUT to reply-to queue
  enddo;

  MQCLOSE(hConn : hReqQ : MQCO_NONE : cc : rc);
  MQDISC(hConn : cc : rc);
  *inlr = *on;
  return;

  // =========================================================================
  dcl-proc open_queue;
    dcl-pi *n;
      qname char(48) const;
      opts  int(10) const;
      hobj  int(10);
    end-pi;
    dcl-ds od likeds(MQOD) inz(*likeds);
    od.ObjectName = qname;
    MQOPEN(hConn : od : opts : hobj : cc : rc);
  end-proc;

  dcl-proc reset_decision;
    declineFlg = *off;
    reason     = '0000';
    foundSum   = *off;
    foundAcct  = *off;
  end-proc;

  // ---- +9(10).99 display amount -> packed --------------------------------
  dcl-proc parse_amount;
    dcl-s tmp char(13);
    tmp = %xlate('+', ' ', rq.tranAmt);
    wsTranAmt = %dec(%trim(tmp) : 12 : 2);
  end-proc;

  // =========================================================================
  //  Lookup: CARDXREF -> ACCTDAT, plus existing PAUTSUM if present
  // =========================================================================
  dcl-proc lookup_account;
    // card cross-reference (1000-GET-XREF equivalent)
    exec sql
      select XREF_ACCT_ID, XREF_CUST_ID
        into :acctId, :custId
        from CARDDEMO.CARDXREF
       where XREF_CARD_NUM = :rq.cardNum;
    if sqlstate = '02000';
      return;                                    // card not found -> decline 3100
    endif;

    // card status (active?) for reason 4200
    exec sql
      select CARD_ACTIVE_STATUS into :cardStatus
        from CARDDEMO.CARDDAT
       where CARD_NUM = :rq.cardNum;

    // account master (3300/decision fallback)
    exec sql
      select ACCT_CREDIT_LIMIT, ACCT_CURR_BAL, ACCT_ACTIVE_STATUS
        into :acctLimit, :acctBal, :acctStatus
        from CARDDEMO.ACCTDAT
       where ACCT_ID = :acctId;
    if sqlstate <> '02000';
      foundAcct = *on;
    endif;

    // pending-auth summary (IMS GU PAUTSUM0 equivalent)
    exec sql
      select PA_CREDIT_LIMIT, PA_CREDIT_BALANCE
        into :sumLimit, :sumBal
        from CARDDEMO.PAUTSUM
       where PA_ACCT_ID = :acctId;
    if sqlstate <> '02000';
      foundSum = *on;
    endif;
  end-proc;

  // =========================================================================
  //  6000-MAKE-DECISION : reproduced exactly
  // =========================================================================
  dcl-proc make_decision;
    rl.cardNum    = rq.cardNum;
    rl.tranId     = rq.tranId;
    rl.authIdCode = rq.authTime;

    if foundSum;
      wsAvailAmt = sumLimit - sumBal;
      if wsTranAmt > wsAvailAmt;
        declineFlg = *on;
        reason = '4100';                         // insufficient fund
      endif;
    elseif foundAcct;
      wsAvailAmt = acctLimit - acctBal;
      if wsTranAmt > wsAvailAmt;
        declineFlg = *on;
        reason = '4100';
      endif;
    else;
      declineFlg = *on;
      reason = '3100';                           // card/acct/cust not found
    endif;

    // status overrides (card inactive / account closed) when otherwise ok
    if not declineFlg;
      if cardStatus <> 'Y';
        declineFlg = *on;
        reason = '4200';                         // card not active
      elseif foundAcct and acctStatus = 'C';
        declineFlg = *on;
        reason = '4300';                         // account closed
      endif;
    endif;

    if declineFlg;
      rl.respCode   = '05';
      rl.respReason = reason;
      rl.apprAmt    = fmtAmt(0);
    else;
      rl.respCode   = '00';
      rl.respReason = '0000';
      rl.apprAmt    = fmtAmt(wsTranAmt);
    endif;
  end-proc;

  // =========================================================================
  //  Persist pending authorization (IMS ISRT/REPL -> DB2 upsert + insert)
  // =========================================================================
  dcl-proc persist_pending_auth;
    dcl-s authDate9 packed(5:0);
    dcl-s authTime9 packed(9:0);
    authDate9 = %dec(rq.authDate : 5 : 0);
    authTime9 = %dec(%subst(rq.authTime:1:6) : 9 : 0);

    // ----- summary upsert (ISRT if new, REPL if exists) -------------------
    if not foundSum;
      exec sql
        insert into CARDDEMO.PAUTSUM
          ( PA_ACCT_ID, PA_CUST_ID, PA_AUTH_STATUS,
            PA_CREDIT_LIMIT, PA_CREDIT_BALANCE,
            PA_APPROVED_AUTH_CNT, PA_DECLINED_AUTH_CNT,
            PA_APPROVED_AUTH_AMT, PA_DECLINED_AUTH_AMT )
        values
          ( :acctId, :custId, :rl.respCode,
            :acctLimit, :acctBal,
            case when :declineFlg = '0' then 1 else 0 end,
            case when :declineFlg = '1' then 1 else 0 end,
            case when :declineFlg = '0' then :wsTranAmt else 0 end,
            case when :declineFlg = '1' then :wsTranAmt else 0 end );
    else;
      exec sql
        update CARDDEMO.PAUTSUM
           set PA_APPROVED_AUTH_CNT = PA_APPROVED_AUTH_CNT
                 + case when :declineFlg = '0' then 1 else 0 end,
               PA_DECLINED_AUTH_CNT = PA_DECLINED_AUTH_CNT
                 + case when :declineFlg = '1' then 1 else 0 end,
               PA_APPROVED_AUTH_AMT = PA_APPROVED_AUTH_AMT
                 + case when :declineFlg = '0' then :wsTranAmt else 0 end,
               PA_DECLINED_AUTH_AMT = PA_DECLINED_AUTH_AMT
                 + case when :declineFlg = '1' then :wsTranAmt else 0 end
         where PA_ACCT_ID = :acctId;
    endif;

    // ----- detail insert (child segment, match status 'P' pending) --------
    exec sql
      insert into CARDDEMO.PAUTDTL
        ( PA_ACCT_ID, PA_AUTH_DATE_9C, PA_AUTH_TIME_9C,
          PA_AUTH_ORIG_DATE, PA_AUTH_ORIG_TIME, PA_CARD_NUM, PA_AUTH_TYPE,
          PA_CARD_EXPIRY_DATE, PA_MESSAGE_TYPE, PA_MESSAGE_SOURCE,
          PA_AUTH_ID_CODE, PA_AUTH_RESP_CODE, PA_AUTH_RESP_REASON,
          PA_PROCESSING_CODE, PA_TRANSACTION_AMT, PA_APPROVED_AMT,
          PA_MERCHANT_CAT_CODE, PA_ACQR_COUNTRY_CODE, PA_POS_ENTRY_MODE,
          PA_MERCHANT_ID, PA_MERCHANT_NAME, PA_MERCHANT_CITY,
          PA_MERCHANT_STATE, PA_MERCHANT_ZIP, PA_TRANSACTION_ID,
          PA_MATCH_STATUS, PA_AUTH_FRAUD )
      values
        ( :acctId, :authDate9, :authTime9,
          :rq.authDate, :rq.authTime, :rq.cardNum, :rq.authType,
          :rq.cardExpiry, :rq.msgType, :rq.msgSource,
          :rl.authIdCode, :rl.respCode, :rl.respReason,
          :rq.procCode, :wsTranAmt,
          case when :declineFlg = '1' then 0 else :wsTranAmt end,
          :rq.mcc, :rq.acqrCountry, :rq.posEntry,
          :rq.merchId, :rq.merchName, :rq.merchCity,
          :rq.merchState, :rq.merchZip, :rq.tranId,
          'P', ' ' );
  end-proc;

  // =========================================================================
  //  MQPUT the reply to the request's reply-to queue (non-persistent)
  // =========================================================================
  dcl-proc send_reply;
    open_queue(replyQName : MQOO_OUTPUT : hRepQ);
    md  = *likeds;
    pmo = *likeds;
    md.MsgType     = MQMT_REPLY;
    md.CorrelId    = md.MsgId;                   // correlate to request
    md.Persistence = MQPER_NOT_PERSISTENT;
    md.Expiry      = 50;
    md.Format      = MQFMT_STRING;
    pmo.Options    = MQPMO_NO_SYNCPOINT;
    MQPUT(hConn : hRepQ : md : pmo : %size(rl) : rl : cc : rc);
    MQCLOSE(hConn : hRepQ : MQCO_NONE : cc : rc);
  end-proc;

  // ---- +9(10).99 formatter for reply amount ------------------------------
  dcl-proc fmtAmt;
    dcl-pi *n char(13);
      amt packed(12:2) const;
    end-pi;
    return %editc(amt : 'A' : *cursym);
  end-proc;

end-proc;
