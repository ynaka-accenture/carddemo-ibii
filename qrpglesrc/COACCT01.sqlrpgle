**FREE
// ===========================================================================
//  Program     : COACCT01  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/app-vsam-mq/cbl/COACCT01.cbl
//  Function    : MQ-driven account inquiry service. Loop: MQGET a request
//                carrying an account id, read ACCTDAT for that account, and
//                MQPUT a reply with the account data (or a not-found reply).
//                Ends when the input queue is drained (no message).
//
//  z/OS -> IBM i
//    MQI calls (MQCONN/MQOPEN/MQGET/MQPUT/MQCLOSE/MQDISC) are identical on
//    IBM MQ for i; the CMQ* copybooks come from QMQM/QRPGLESRC.
//    CICS READ ACCTDAT (RIDFLD=acct)  -> SELECT ACCTDAT WHERE ACCT_ID.
//    (Same MQ scaffolding as COPAUA0C.)
// ===========================================================================

ctl-opt main(COACCT01) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

/copy QMQM/QRPGLESRC,CMQG            // MQ constants
/copy QMQM/QRPGLESRC,CMQODG          // object descriptor
/copy QMQM/QRPGLESRC,CMQMDG          // message descriptor
/copy QMQM/QRPGLESRC,CMQGMOG         // get message options
/copy QMQM/QRPGLESRC,CMQPMOG         // put message options

dcl-pr MQCONN extproc('MQCONN');
  qmgr char(48) const; hconn int(10); cc int(10); rc int(10);
end-pr;
dcl-pr MQOPEN extproc('MQOPEN');
  hconn int(10) value; od char(1) options(*varsize);
  opt int(10) value; hobj int(10); cc int(10); rc int(10);
end-pr;
dcl-pr MQGET extproc('MQGET');
  hconn int(10) value; hobj int(10) value; md char(1) options(*varsize);
  gmo char(1) options(*varsize); buflen int(10) value;
  buf char(65535) options(*varsize); datalen int(10); cc int(10); rc int(10);
end-pr;
dcl-pr MQPUT extproc('MQPUT');
  hconn int(10) value; hobj int(10) value; md char(1) options(*varsize);
  pmo char(1) options(*varsize); buflen int(10) value;
  buf char(65535) options(*varsize); cc int(10); rc int(10);
end-pr;
dcl-pr MQCLOSE extproc('MQCLOSE');
  hconn int(10) value; hobj int(10); opt int(10) value; cc int(10); rc int(10);
end-pr;
dcl-pr MQDISC extproc('MQDISC');
  hconn int(10); cc int(10); rc int(10);
end-pr;

dcl-proc COACCT01;
  dcl-pi *n end-pi;

  dcl-s hConn int(10);
  dcl-s hIn   int(10);
  dcl-s hOut  int(10);
  dcl-s cc    int(10);
  dcl-s rc    int(10);
  dcl-s dataLen int(10);
  dcl-s buf   char(1000);
  dcl-s reply char(1000);

  dcl-s acctNum packed(11:0);
  dcl-s status  char(1);
  dcl-s currBal packed(12:2);
  dcl-s credLim packed(12:2);
  dcl-s openDt  char(10);
  dcl-s expDt   char(10);

  exec sql set option commit = *none, closqlcsr = *endmod;

  MQCONN(MQ_REQUEST_QMGR : hConn : cc : rc);
  if cc = MQCC_FAILED;
    return;
  endif;

  // open input (request) and output (reply) queues
  MQOD.OD_OBJECTNAME = 'CARDDEMO.ACCT.REQUEST';
  MQOPEN(hConn : MQOD : MQOO_INPUT_SHARED : hIn : cc : rc);
  MQOD.OD_OBJECTNAME = 'CARDDEMO.ACCT.REPLY';
  MQOPEN(hConn : MQOD : MQOO_OUTPUT : hOut : cc : rc);

  // 4000-MAIN-PROCESS : drain the request queue
  dow '1' = '1';
    MQGMO.GMO_OPTIONS = MQGMO_WAIT + MQGMO_CONVERT;
    MQGMO.GMO_WAITINTERVAL = 5000;                 // 5s, then end
    MQGET(hConn : hIn : MQMD : MQGMO : %size(buf) : buf : dataLen : cc : rc);
    if cc = MQCC_FAILED;
      leave;                                       // no more messages
    endif;

    // request carries the account id in the first 11 bytes
    if %check('0123456789':%subst(buf:1:11)) > 0;
      reply = 'ERR INVALID ACCOUNT ID';
    else;
      acctNum = %dec(%subst(buf:1:11):11:0);
      exec sql
        select ACCT_ACTIVE_STATUS, ACCT_CURR_BAL, ACCT_CREDIT_LIMIT,
               ACCT_OPEN_DATE, ACCT_EXPIRAION_DATE
          into :status, :currBal, :credLim, :openDt, :expDt
          from CARDDEMO.ACCTDAT where ACCT_ID = :acctNum;
      if sqlstate = '02000';
        reply = 'NOTFND ' + %char(acctNum);
      else;
        reply = 'OK '   + %char(acctNum)
              + ' ST=' + status
              + ' BAL=' + %char(currBal)
              + ' LIM=' + %char(credLim)
              + ' OPEN=' + openDt
              + ' EXP=' + expDt;
      endif;
    endif;

    // 4100-PUT-REPLY : correlate the reply to the request
    MQMD.MD_CORRELID = MQMD.MD_MSGID;
    MQMD.MD_MSGID = MQMI_NONE;
    MQPUT(hConn : hOut : MQMD : MQPMO : %len(%trimr(reply)) : reply : cc : rc);
  enddo;

  // 8000-TERMINATION
  MQCLOSE(hConn : hIn  : MQCO_NONE : cc : rc);
  MQCLOSE(hConn : hOut : MQCO_NONE : cc : rc);
  MQDISC(hConn : cc : rc);

  *inlr = *on;
  return;

end-proc;
