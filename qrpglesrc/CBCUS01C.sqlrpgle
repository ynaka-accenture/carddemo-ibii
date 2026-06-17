**FREE
// ===========================================================================
//  Program     : CBCUS01C  (IBM i / SQLRPGLE faithful port)
//  Source COBOL: app/cbl/CBCUS01C.cbl
//  Function    : Read the CUSTOMER master sequentially and print each record.
// ===========================================================================

ctl-opt main(CBCUS01C) option(*srcstmt:*nodebugio) dftactgrp(*no)
        actgrp('CARDDEMO');

dcl-f CDPRT printer;

dcl-proc CBCUS01C;
  dcl-pi *n end-pi;

  dcl-s custId  packed(9:0);
  dcl-s fName   char(25);
  dcl-s mName   char(25);
  dcl-s lName   char(25);
  dcl-s addr1   char(50);
  dcl-s state   char(2);
  dcl-s country char(3);
  dcl-s zip     char(10);
  dcl-s phone1  char(15);
  dcl-s ssn     packed(9:0);
  dcl-s dob     char(10);
  dcl-s fico    packed(3:0);
  dcl-s cnt     packed(9:0) inz(0);

  exec sql set option commit = *none, closqlcsr = *endmod;
  put('START OF EXECUTION OF PROGRAM CBCUS01C');

  exec sql
    declare cCust cursor for
      select CUST_ID, CUST_FIRST_NAME, CUST_MIDDLE_NAME, CUST_LAST_NAME,
             CUST_ADDR_LINE_1, CUST_ADDR_STATE_CD, CUST_ADDR_COUNTRY_CD,
             CUST_ADDR_ZIP, CUST_PHONE_NUM_1, CUST_SSN,
             CUST_DOB_YYYY_MM_DD, CUST_FICO_CREDIT_SCORE
        from CARDDEMO.CUSTDAT order by CUST_ID;
  exec sql open cCust;
  dow '1' = '1';
    exec sql fetch cCust into :custId,:fName,:mName,:lName,:addr1,:state,
                              :country,:zip,:phone1,:ssn,:dob,:fico;
    if sqlstate = '02000';
      leave;
    endif;
    cnt += 1;
    put('CUST-ID                 :' + %char(custId));
    put('CUST-FIRST-NAME         :' + fName);
    put('CUST-MIDDLE-NAME        :' + mName);
    put('CUST-LAST-NAME          :' + lName);
    put('CUST-ADDR-LINE-1        :' + addr1);
    put('CUST-ADDR-STATE-CD      :' + state);
    put('CUST-ADDR-COUNTRY-CD    :' + country);
    put('CUST-ADDR-ZIP           :' + zip);
    put('CUST-PHONE-NUM-1        :' + phone1);
    put('CUST-SSN                :' + %char(ssn));
    put('CUST-DOB-YYYY-MM-DD     :' + dob);
    put('CUST-FICO-CREDIT-SCORE  :' + %char(fico));
    put('-------------------------------------------------------------');
  enddo;
  exec sql close cCust;

  put('END OF EXECUTION OF PROGRAM CBCUS01C  records=' + %char(cnt));
  *inlr = *on;
  return;

  dcl-proc put;
    dcl-pi *n; text varchar(132) const; end-pi;
    DETAIL = text;
    write DETL;
  end-proc;

end-proc;
