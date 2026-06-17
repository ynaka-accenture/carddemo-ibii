**FREE
// ===========================================================================
//  Program     : CODATE01  (IBM i / RPGLE faithful port)
//  Source COBOL: app/app-vsam-mq/cbl/CODATE01.cbl
//  Function    : MQ-driven date service. Loop: MQGET a request, obtain the
//                current date (MMDDYYYY) and time (HH:MM:SS), and MQPUT the
//                formatted reply to the date reply queue. Ends when the
//                request queue is drained.
//
//  z/OS -> IBM i
//    CEELOCT / CURRENT-DATE        -> %date() / %time()
//    MQI calls                     -> IBM MQ for i (identical, CMQ* copybooks)
//    REPLY-QUEUE 'CARD.DEMO.REPLY.DATE' -> CARDDEMO.DATE.REPLY
//    (Same MQ scaffolding as COACCT01 / COPAUA0C, no DB2 access.)
// ===========================================================================

ctl-opt main(CODATE01) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

/copy QMQM/QRPGLESRC,CMQG
/copy QMQM/QRPGLESRC,CMQODG
/copy QMQM/QRPGLESRC,CMQMDG
/copy QMQM/QRPGLESRC,CMQGMOG
/copy QMQM/QRPGLESRC,CMQPMOG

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

dcl-proc CODATE01;
  dcl-pi *n end-pi;

  dcl-s hConn int(10);
  dcl-s hIn   int(10);
  dcl-s hOut  int(10);
  dcl-s cc    int(10);
  dcl-s rc    int(10);
  dcl-s dataLen int(10);
  dcl-s buf   char(1000);
  dcl-s reply char(1000);
  dcl-s mmddyyyy char(10);
  dcl-s hhmmss   char(8);

  MQCONN(MQ_REQUEST_QMGR : hConn : cc : rc);
  if cc = MQCC_FAILED;
    return;
  endif;

  MQOD.OD_OBJECTNAME = 'CARDDEMO.DATE.REQUEST';
  MQOPEN(hConn : MQOD : MQOO_INPUT_SHARED : hIn : cc : rc);
  MQOD.OD_OBJECTNAME = 'CARDDEMO.DATE.REPLY';
  MQOPEN(hConn : MQOD : MQOO_OUTPUT : hOut : cc : rc);

  dow '1' = '1';
    MQGMO.GMO_OPTIONS = MQGMO_WAIT + MQGMO_CONVERT;
    MQGMO.GMO_WAITINTERVAL = 5000;
    MQGET(hConn : hIn : MQMD : MQGMO : %size(buf) : buf : dataLen : cc : rc);
    if cc = MQCC_FAILED;
      leave;
    endif;

    // current date (MMDDYYYY) + time (HH:MM:SS)
    mmddyyyy = %char(%date() : *mdy0);             // MMDDYY
    mmddyyyy = %subst(%char(%date():*usa):1:2) + '/'
             + %subst(%char(%date():*usa):4:2) + '/'
             + %subst(%char(%date():*usa):7:4);
    hhmmss = %char(%time() : *hms0);
    hhmmss = %subst(hhmmss:1:2) + ':' + %subst(hhmmss:3:2) + ':'
           + %subst(hhmmss:5:2);

    reply = 'DATE=' + mmddyyyy + ' TIME=' + hhmmss;

    MQMD.MD_CORRELID = MQMD.MD_MSGID;
    MQMD.MD_MSGID = MQMI_NONE;
    MQPUT(hConn : hOut : MQMD : MQPMO : %len(%trimr(reply)) : reply : cc : rc);
  enddo;

  MQCLOSE(hConn : hIn  : MQCO_NONE : cc : rc);
  MQCLOSE(hConn : hOut : MQCO_NONE : cc : rc);
  MQDISC(hConn : cc : rc);
  *inlr = *on;
  return;

end-proc;
