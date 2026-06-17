# CardDemo → IBM i (RPG / DB2 for i) 移行設計とロードマップ

z/OS COBOL + VSAM + CICS/BMS + JCL で構築された AWS CardDemo を、
IBM i 上の **RPG IV (フルフリー) / DB2 for i / DDS表示ファイル / CL** に
全機能・全業務もれなく作り替えるための設計書とロードマップ。

実コードは GitHub の `aws-mainframe-modernization-carddemo` を正本として参照。
規模: COBOL 31本 / 約20,650行、BMSマップ17本、JCL 38本、コピーブック30本。

---

## 1. プラットフォーム対応表 (z/OS → IBM i)

| z/OS 資産 | IBM i 置換 | 方式 |
|---|---|---|
| VSAM KSDS (ACCTDAT 他) | DB2 for i 物理ファイル(表) | SQL DDL。代替索引は CREATE INDEX |
| 順次/相対編成ファイル | DB2 表 または IFS | バッチは表中心 |
| CICS + BMS マップ | 5250 DDS 表示ファイル + 対話型RPGLE | `EXFMT`。CICS擬似会話 → RPGの状態保持 |
| `EXEC CICS XCTL/LINK` | プログラム間 `CALLP` / 動的呼出 | 共通領域 `COMMAREA` → データ構造パラメータ |
| `EXEC CICS READ/WRITE` (VSAM) | 組込みSQL (SQLRPGLE) | 単一行は SELECT/UPDATE/INSERT |
| JCL ジョブ/ステップ | CL プログラム + ジョブスケジューラ | `SBMJOB`、GDG → 日付付き表/IFS |
| GDG 世代データ群 | 日付サフィックス表 / IFS世代 | 命名規約で世代管理 |
| コピーブック (CPY) | `/COPY` メンバ + SQL外部記述 | レコード様式は表の RCDFMT |
| `CEE3ABD` ABEND | `*INLR` + エスケープメッセージ | 共通エラーハンドラ |

設計方針は **Lift→Shift 二段**。第1段(Lift)はロジックを忠実に移植して
バイトレベル等価性を確保し、第2段(Shift)で集合演算化・組込SQL最適化・
表示ファイルのモダン化を行う。本ロードマップは第1段を主軸とする。

---

## 2. データモデル (完了: `qsqlsrc/CRTSCHEMA.sql`)

11表 + 2代替索引で CardDemo の VSAM データモデルを完全再現済み。

| DB2表 | 元コピーブック | RECLN | 主キー | 代替索引 |
|---|---|---|---|---|
| ACCTDAT | CVACT01Y | 300 | ACCT_ID | — |
| CARDDAT | CVACT02Y | 150 | CARD_NUM | CARDAIX(CARD_ACCT_ID) |
| CARDXREF | CVACT03Y | 50 | XREF_CARD_NUM | CXACAIX(XREF_ACCT_ID) |
| CUSTDAT | CVCUS01Y | 500 | CUST_ID | — |
| TRANSACT | CVTRA05Y | 350 | TRAN_ID | — |
| DALYTRAN | CVTRA06Y | 350 | DALYTRAN_ID | — |
| TCATBAL | CVTRA01Y | 50 | acct+type+cat | — |
| DISCGRP | CVTRA02Y | 50 | group+type+cat | — |
| TRANTYPE | CVTRA03Y | 60 | TRAN_TYPE | — |
| TRANCATG | CVTRA04Y | 60 | type+cat | — |
| USRSEC | CSUSR01Y | 80 | SEC_USR_ID | — |

FILLER列も保持し RECLN を厳密維持(export/import のバイト等価のため)。

---

## 3. バッチプログラム移植 (COBOL → SQLRPGLE / CL)

| COBOL | 機能 | IBM i 成果物 | 状態 |
|---|---|---|---|
| **CBACT04C** | 月次利息計算 | `CBACT04C.sqlrpgle` | **完了(忠実移植)** |
| CBACT01C | 口座マスタ出力 | CBACT01C.sqlrpgle + CDPRT **(完了)** | — |
| CBACT02C | カードマスタ出力 | CBACT02C.sqlrpgle + CDPRT **(完了)** | — |
| CBACT03C | XREF出力 | CBACT03C.sqlrpgle + CDPRT **(完了)** | — |
| CBCUS01C | 顧客マスタ出力 | CBCUS01C.sqlrpgle + CDPRT **(完了)** | — |
| CBTRN01C | 日次取引検証 | CBTRN01C.sqlrpgle + CDPRT **(完了)** | — |
| CBTRN02C | 日次取引ポスティング | CBTRN02C.sqlrpgle + CDPRT **(完了)** | — |
| CBTRN03C | 取引明細レポート | CBTRN03C.sqlrpgle + CDPRT **(完了)** | — |
| CBSTM03A | ステートメント生成(HTML/PLAIN) | CBSTM03A.sqlrpgle + IFS出力 **(完了)** | — |
| CBEXPORT | データ移出(支店移行) | CBEXPORT.sqlrpgle + IFS出力 **(完了)** | — |
| CBIMPORT | データ移入(支店移行) | CBIMPORT.sqlrpgle + IFS入力 **(完了)** | — |
| CSUTLDTC | 日付妥当性検証 (CEEDAYS) | CSUTLDTC.rpgle **(完了)** | — |

CBACT04C には COBOL原本の**潜在不具合(最終口座の利息が未反映になる
不到達ELSE分岐)を忠実に再現**し、`*** FIX ***` 行で修正版に切替え可能に
してある。Shift段でこの是正を正式採用予定。

---

## 4. オンライン(CICS/BMS)移植 → DDS表示ファイル + 対話型RPGLE

| COBOL | BMSマップ | 機能 | IBM i 成果物 | 区分 |
|---|---|---|---|---|
| COSGN00C | COSGN00 | サインオン | COSGN00.dspf + COSGN00C.sqlrpgle **(完了)** | 全ユーザ |
| COMEN01C | COMEN01 | メインメニュー | COMEN01.dspf + COMEN01C.rpgle **(完了)** | 一般 |
| COADM01C | COADM01 | 管理メニュー | COADM01.dspf + COADM01C.rpgle **(完了)** | 管理 |
| COACTVWC | COACTVW | 口座照会 | COACTVW.dspf + COACTVWC.sqlrpgle **(完了)** | 一般 |
| COACTUPC | COACTUP | 口座更新 | COACTUP.dspf + COACTUPC.sqlrpgle **(完了)** | 一般 |
| COCRDLIC | COCRDLI | カード一覧 | COCRDLI.dspf(SFL) + COCRDLIC.sqlrpgle **(完了)** | 一般 |
| COCRDSLC | COCRDSL | カード明細照会 | COCRDSL.dspf + COCRDSLC.sqlrpgle **(完了)** | 一般 |
| COCRDUPC | COCRDUP | カード更新 | COCRDUP.dspf + COCRDUPC.sqlrpgle **(完了)** | 一般 |
| COTRN00C | COTRN00 | 取引一覧 | COTRN00.dspf(SFL) + COTRN00C.sqlrpgle **(完了)** | 一般 |
| COTRN01C | COTRN01 | 取引照会 | COTRN01.dspf + COTRN01C.sqlrpgle **(完了)** | 一般 |
| COTRN02C | COTRN02 | 取引追加 | COTRN02.dspf + COTRN02C.sqlrpgle **(完了)** | 一般 |
| COBIL00C | COBIL00 | 支払(Bill Pay) | COBIL00.dspf + COBIL00C.sqlrpgle **(完了)** | 一般 |
| CORPT00C | CORPT00 | 取引レポート要求 | CORPT00.dspf + CORPT00C.sqlrpgle(SBMJOB) **(完了)** | 一般 |
| COUSR00C | COUSR00 | ユーザ一覧 | COUSR00.dspf(SFL) + COUSR00C.sqlrpgle **(完了)** | 管理 |
| COUSR01C | COUSR01 | ユーザ追加 | COUSR01.dspf + COUSR01C.sqlrpgle **(完了)** | 管理 |
| COUSR02C | COUSR02 | ユーザ更新 | COUSR02.dspf + COUSR02C.sqlrpgle **(完了)** | 管理 |
| COUSR03C | COUSR03 | ユーザ削除 | COUSR03.dspf + COUSR03C.sqlrpgle **(完了)** | 管理 |

**CICS擬似会話 → IBM i 方式**: CICS は `COMMAREA` + `RETURN TRANSID` で
状態を持ち越すが、IBM i 対話型RPGは `EXFMT` で画面待ちするため、各画面
ハンドラ内で状態を保持する。画面遷移の `XCTL` は `CALLP(プログラム)` に、
共通領域 CARDDEMO-COMMAREA (COCOM01Y) は移送用データ構造パラメータに置換。
一覧画面の BMS は SFL(サブファイル)で実装。PF/AID キーは DDS の `CFnn/CAnn`
+ INDARA 標識で対応(CVCRD01Y の CCARD-AID 88 レベルと一対一)。

---

## 5. JCL → CL 変換 (38ジョブ)

| 分類 | JCL | CL 成果物 |
|---|---|---|
| 環境 | OPENFIL/CLOSEFIL/WAITSTEP | OPENFIL/CLOSEFIL/WAITSTEP.clle **(完了)** |
| 初期ロード | ACCTFILE/CARDFILE/CUSTFILE/XREFFILE/TRANFILE/TCATBALF/DISCGRP/TRANTYPE/TRANCATG | LODMSTR.clle (CLRPFM+CPYFRMIMPF×9) **(完了)** |
| バッチ実行 | INTCALC(→CBACT04C) | INTCALC.clle (`CALL CBACT04C (&DATE)`) **(完了)** |
| 日次 | COMBTRAN/POSTTRAN(→CBTRN02C)/DALYREJS | POSTTRAN.clle **(完了)** + 他 SBMJOB |
| レポート | TRANREPT(→CBTRN03C)/PRTCATBL/CREASTMT(→CBSTM03A) | TRANREPT.clle **(完了/SORT省略)** + CREASTMT.clle **(完了)** |
| 移出入 | CBEXPORT/CBIMPORT/FTPJCL | EXPORTBR/IMPORTBR.clle (CALL CBEXPORT/CBIMPORT) **(完了)** |
| ビルド | (CRTxxx 一括) | BUILDALL.clle (schema→prtf→dspf→pgm→cl 全62メンバ) **(完了)** + docs/BUILD.md |
| 既定ユーザ | DUSRSECJ | DUSRSEC.clle (RUNSQL×10, 管理5/一般5) **(完了)** |
| MQ定義/トリガ | (CSD+MQSC) | DEFMQ.clle (CRTMQMQ REQUEST/REPLY + トリガ + プロセス定義) **(完了)** |
| GDG/ユーティリティ | DEFGDGB/DEFGDGD/TRANBKP/TRANIDX 他 | DEFGDG/TRANBKP/TRANIDX.clle (日付サフィックス+データエリア世代) **(完了)** |

例(INTCALC 相当の最小CL):
```
PGM        PARM(&DATE)
DCL        VAR(&DATE) TYPE(*CHAR) LEN(10)
CALL       PGM(CARDDEMO/CBACT04C) PARM(&DATE)
ENDPGM
```

---

## 6. 共通部品 / コピーブック

- 画面共通領域 COCOM01Y / COTTL01Y / CSMSG01Y → `/COPY` メンバ化。
- 日付ユーティリティ CSUTLDPY/CSUTLDWY (CEEDAYS) → IBM i は `%date`/`TEST(D)`
  または ILE CEE API。CSUTLDTC を ILEプロシージャ化し各所から呼出。
- ABEND/IO-STATUS表示 → 共通エラーハンドラ・モジュール `CDERRHDL` に集約。

---

## 7. 推奨フェーズ計画 (cob2j の breadth セッション式に分割)

1. **B1 スキーマ + データ初期ロード** ← 完了(DDL)。次は CSV→表ロードCL。
2. **B2 バッチ・コア**: CBACT01–03C, CBCUS01C, CBACT04C(済) を揃え、
   口座/カード/XREF/利息の検証スイートを通す。
3. **B3 日次取引パイプライン**: CBTRN01C→02C→03C と POSTTRAN/COMBTRAN。
4. **B4 認証 + メニュー**: COSGN00C, COMEN01C, COADM01C(DDS+RPGLE)。
5. **B5 口座・カード照会/更新**: COACTVW/UP, COCRDLI/SL/UP。
6. **B6 取引照会/追加 + 支払**: COTRN00/01/02, COBIL00。
7. **B7 ユーザ管理 + レポート要求**: COUSR00–03, CORPT00, CBSTM03。
8. **B8 移出入 + JCL→CL 全変換 + 回帰検証**。

各フェーズで「COBOL原本との出力一致(バイト/レコード単位)」を受入条件とし、
利息計算のような数値ロジックは検証用ハーネスで突合する。

---

## 8. 認証(オーソリ)拡張 — IMS + DB2 + MQ トラック

CardDemo には別アプリ `app-authorization-ims-db2-mq` として
**リアルタイム与信(オーソリ)拡張**が同梱されている。コアとは独立した
新しい翻訳軸(IMS階層DB・MQメッセージング・2相コミット)を持つため、
専用トラックとして扱う。

### 8.1 z/OS → IBM i 追加マッピング

| z/OS 資産 | IBM i 置換 | 備考 |
|---|---|---|
| MQ MQGET/MQPUT (要求・応答キュー) | IBM MQ for i (MQI同一, LIBMQM) | コード差分ほぼ無し |
| CICS取引 CP00 (MQ起動) | MQ トリガモニタ → ジョブ起動 | MQTMC2、または常駐MQGET待ち |
| IMS HIDAM DBPAUTP0 (階層DB) | DB2 PAUTSUM(親)+PAUTDTL(子) | サマリ1:N明細、PA_ACCT_IDで結合 |
| EXEC DLI GU/ISRT/REPL | SELECT/INSERT/UPDATE | GE=NotFound→SQLSTATE 02000 |
| DB2 AUTHFRDS (不正検知) | DB2 for i AUTHFRDS(同一) | z/OS表領域句のみ除去 |
| 2相コミット (IMS+DB2) | DB2 for i コミット制御に一本化 | 単一RDBで分散不要に |

### 8.2 認証拡張プログラム

| COBOL | 種別 | 機能 | IBM i 成果物 | 状態 |
|---|---|---|---|---|
| **COPAUA0C** | CICS+IMS+MQ | オーソリ要求処理(MQ起動) | `COPAUA0C.sqlrpgle` | **完了(忠実移植)** |
| COPAUS0C | CICS+IMS | オーソリ・サマリ照会 | COPAUS0.dspf + COPAUS0C.sqlrpgle **(完了)** | — |
| COPAUS1C | CICS+IMS | オーソリ明細照会 | COPAUS1.dspf + COPAUS1C.sqlrpgle **(完了)** | — |
| COPAUS2C | CICS+DB2 | 不正マーキング→AUTHFRDS更新 | COPAUS2C.sqlrpgle **(完了)** | — |
| CBPAUP0C | Batch+IMS | 期限切れオーソリのパージ+与信戻し | CBPAUP0C.sqlrpgle + CDPRT **(完了)** | — |
| PAUDBLOD/PAUDBUNL/DBUNLDGS | Batch | IMS DBロード/アンロード | DB2ロードCL/CPYF | 未 |

### 8.3 与信判定ロジック(COPAUA0C 6000-MAKE-DECISION 忠実再現)

利用可能額 = 与信枠 − 与信残高(PAUTSUMがあればそれ、無ければACCTDAT)。
取引額 > 利用可能額 なら **拒否(reason 4100)**、口座/カード/顧客が
見つからなければ **拒否(3100)**。応答コードは承認 `00`/拒否 `05`、
承認額は要求額(拒否時は0)。リーズンコード体系:

| code | 意味 |
|---|---|
| 0000 | 承認 |
| 3100 | カード/口座/顧客 未検出 |
| 4100 | 与信不足 |
| 4200 | カード無効 |
| 4300 | 口座クローズ |
| 5100 | カード不正 |
| 5200 | 加盟店不正 |
| 9000 | その他 |

処理後は PAUTSUM(承認/拒否件数・金額を集計)を upsert し、PAUTDTL に
明細(照合ステータス 'P' 保留)を ISRT、応答を reply-to キューへ MQPUT。

### 8.4 認証データモデル (完了: `qsqlsrc/AUTHSCHEMA.sql`)

| DB2表 | 元 | 主キー |
|---|---|---|
| PAUTSUM | IMS root CIPAUSMY | PA_ACCT_ID |
| PAUTDTL | IMS child CIPAUDTY | PA_ACCT_ID+DATE+TIME (FK→PAUTSUM) |
| AUTHFRDS | DB2 AUTHFRDS.ddl | CARD_NUM+AUTH_TS |

### 8.5 認証トラックのフェーズ (コアの B1–B8 と並行可能)

- **A1** スキーマ(PAUTSUM/PAUTDTL/AUTHFRDS) ← 完了
- **A2** COPAUA0C オーソリ処理 ← 完了(MQ+判定+永続化+応答)
- **A3** MQ基盤: MQ for i キュー定義(REQUEST/REPLY)+トリガモニタ設定
- **A4** 照会画面 COPAUS0C/COPAUS1C(DDS+RPGLE), 不正マーキング COPAUS2C
- **A5** バッチ CBPAUP0C(期限切れパージ+与信戻し)+IMSロード相当CL
- **A6** コアの取引照合(PA_MATCH_STATUS 'P'→'M')との突合・回帰検証

> 注: 他のアドオンも存在する — `app-transaction-type-db2`(取引種別を
> DB2化、COTRTLIC/COTRTUPC)と `app-vsam-mq`(COACCT01)。必要なら
> 同様に別トラック化して取り込む。
>
> **アドオン進捗**:
> - 取引種別: COTRTLIC(一覧, SFL 7行/頁+U/D選択ルーティング) **(完了)** /
>   COTRTUPC(保守=追加/更新/削除, 楽観ロック+確認削除) **(完了)** —
>   管理メニュー option 5/6 が両方とも実機能に接続。
> - 口座照会(app-vsam-mq): COACCT01 **(完了)** — MQ駆動の口座照会サービス
>   (要求MQGET→ACCTDAT読取→応答MQPUT、COPAUA0C同型のMQ骨格)。
> - 日付サービス(app-vsam-mq): CODATE01 **(完了)** — MQ駆動の現在日時応答
>   サービス(CEELOCT/CURRENT-DATE→%date/%time)。
> - **全アドオン完了**。

---

## 9. 現時点の成果物

```
carddemo-ibmi/
├── qsqlsrc/
│   ├── CRTSCHEMA.sql            ← コア DB2 全11表+2索引 (完了)
│   └── AUTHSCHEMA.sql           ← 認証 PAUTSUM/PAUTDTL/AUTHFRDS (完了)
├── qcpysrc/
│   └── CDCOMMON.rpgleinc        ← 共通COMMAREA (COCOM01Y移植, 完了)
├── qddssrc/
│   ├── COSGN00.dspf             ← サインオン画面 (完了)
│   ├── COMEN01.dspf             ← メインメニュー画面(SFL) (完了)
│   ├── COACTVW.dspf             ← 口座照会画面 (完了)
│   ├── COACTUP.dspf             ← 口座更新画面 (完了)
│   ├── COCRDLI.dspf             ← カード一覧画面(SFL) (完了)
│   ├── COCRDSL.dspf             ← カード照会画面 (完了)
│   ├── COCRDUP.dspf             ← カード更新画面 (完了)
│   ├── COTRN00.dspf             ← 取引一覧画面(SFL) (完了)
│   ├── COTRN01.dspf             ← 取引照会画面 (完了)
│   ├── COTRN02.dspf             ← 取引追加画面 (完了)
│   ├── COBIL00.dspf             ← 支払画面 (完了)
│   ├── COADM01.dspf             ← 管理メニュー画面(SFL) (完了)
│   ├── COUSR02.dspf             ← ユーザ更新画面 (完了)
│   ├── COUSR03.dspf             ← ユーザ削除画面 (完了)
│   ├── CORPT00.dspf             ← 取引レポート要求画面 (完了)
│   └── CDPRT.prtf               ← バッチ出力用 共通プリンタファイル (完了)
├── qrpglesrc/
│   ├── CBACT01C.sqlrpgle        ← 口座マスタ順次出力(バッチ) (完了)
│   ├── CBACT02C.sqlrpgle        ← カードマスタ順次出力(バッチ) (完了)
│   ├── CBACT03C.sqlrpgle        ← XREF順次出力(バッチ) (完了)
│   ├── CBACT04C.sqlrpgle        ← 利息計算バッチ 忠実移植 (完了)
│   ├── CBCUS01C.sqlrpgle        ← 顧客マスタ順次出力(バッチ) (完了)
│   ├── CBEXPORT.sqlrpgle        ← データ移出(5表→IFSタグ付きファイル) (完了)
│   ├── CBIMPORT.sqlrpgle        ← データ移入(IFS→5表 INSERT+検証) (完了)
│   ├── CSUTLDTC.rpgle           ← 日付妥当性検証ユーティリティ(CEEDAYS→%date) (完了)
│   ├── COPAUS0C.sqlrpgle        ← オーソリ・サマリ照会(PAUTDTL一覧+複合キーページング) (完了)
│   ├── COPAUS1C.sqlrpgle        ← オーソリ明細照会(PAUTDTL複合キー読取+全項目表示) (完了)
│   ├── COPAUS2C.sqlrpgle        ← 不正マーキング(PAUTDTLフラグ更新+AUTHFRDS upsert) (完了)
│   ├── CBPAUP0C.sqlrpgle        ← 期限切れオーソリ・パージ+与信戻し(バッチ) (完了)
│   ├── CBSTM03A.sqlrpgle        ← ステートメント生成(TXT+HTML を IFS出力) (完了)
│   ├── CBTRN01C.sqlrpgle        ← 日次取引検証(参照整合チェックパス) (完了)
│   ├── CBTRN02C.sqlrpgle        ← 日次取引ポスティング(検証+転記+残高更新) (完了)
│   ├── CBTRN03C.sqlrpgle        ← 取引明細レポート(範囲抽出+制御ブレーク+合計) (完了)
│   ├── COPAUA0C.sqlrpgle        ← オーソリ処理(MQ+判定+永続化) (完了)
│   ├── COSGN00C.sqlrpgle        ← サインオン(USRSEC検証+振分) (完了)
│   ├── COMEN01C.rpgle           ← メインメニュー(SFL+動的XCTL) (完了)
│   ├── COADM01C.rpgle           ← 管理メニュー(SFL+動的XCTL) (完了)
│   ├── COACTVWC.sqlrpgle        ← 口座照会(XREF→ACCT→CUST) (完了)
│   ├── COACTUPC.sqlrpgle        ← 口座更新(状態機械+楽観ロック+二重更新) (完了)
│   ├── COCRDLIC.sqlrpgle        ← カード一覧(SFLページング+選択ルーティング) (完了)
│   ├── COCRDSLC.sqlrpgle        ← カード照会(CARDDAT読取+口座フィルタ整合) (完了)
│   ├── COCRDUPC.sqlrpgle        ← カード更新(状態機械+楽観ロック+CARDDAT更新) (完了)
│   ├── COTRN00C.sqlrpgle        ← 取引一覧(SFL 10行/頁+開始ID検索) (完了)
│   ├── COTRN01C.sqlrpgle        ← 取引照会(TRANSACT読取+選択自動表示) (完了)
│   ├── COTRN02C.sqlrpgle        ← 取引追加(XREF解決+採番INSERT+F4複写) (完了)
│   ├── COBIL00C.sqlrpgle        ← 支払(残高表示+採番INSERT+残高更新) (完了)
│   ├── COUSR00C.sqlrpgle        ← ユーザ一覧(SFLページング+U/D選択ルーティング) (完了)
│   ├── COUSR01C.sqlrpgle        ← ユーザ追加(必須検証+USRSEC INSERT+重複検出) (完了)
│   ├── COUSR02C.sqlrpgle        ← ユーザ更新(取得+変更検知+楽観ロック更新) (完了)
│   ├── COUSR03C.sqlrpgle        ← ユーザ削除(取得表示+確認+USRSEC DELETE) (完了)
│   └── CORPT00C.sqlrpgle        ← レポート要求(種別/日付範囲+SBMJOB投入) (完了)
└── docs/ROADMAP.md              ← 本書
```

**A4/A5 完了 / オーソリ拡張 全完了**: オーソリ処理(COPAUA0C/MQ) + 照会2画面
(COPAUS0C/1C) + 不正マーキング(COPAUS2C) + 期限切れパージ(CBPAUP0C)。CBPAUP0C は
保持日数(既定5日)超過の PAUTDTL を集計して PAUTSUM の承認件数/額を戻し(与信解放)、
明細を削除、空サマリを削除。IMS GN/GNP 走査を SQL の集合演算に。

**Shift 第2段 着手**: Lift(忠実移植)完了後の IBM i 最適化に着手。第1弾は
**CBACT04S** — 利息計算を集合演算化(行単位カーソル＋制御ブレーク → INSERT
...SELECT 1本＋一括 UPDATE)し、**最終口座が漏れる潜在不具合を構造的に是正**
(集合演算には制御ブレークが無く全口座が対象)。利率の DEFAULT グループ
フォールバックは COALESCE のサブクエリ2段で表現、利息=catbal*rate/1200 の
算術は不変。CBACT04C(忠実版/不具合再現)は回帰比較用に保持、CBACT04S が
本番採用候補。BUILDALL に追加済み。

**Shift 進行**: CBACT04S(利息/是正) + VRFINT(利息回帰) + CBTRN02S(日次集合演算)
+ **VRFTRN(日次回帰基準)** 完了。VRFTRN は DALYTRAN を独立に一括分類し、合格
件数・理由別ヒストグラム(100/101/102/103)・総ポスト額・口座別の残高/cyc-credit/
cyc-debit デルタを算出、CBTRN02C(Lift)/CBTRN02S(Shift) 双方が再現すべき基準を
read-only で提示。利息(VRFINT)に続く回帰の枠組み。

**Shift ほぼ完了**: CBACT04S(利息) + CBTRN02S(日次) + CBSTM03S(ステートメント)の
3中核バッチを集合演算化、VRFINT/VRFTRN の回帰基準2種を整備。CBSTM03S は
口座ごとに取引カーソルを開く N+1 を、(a)口座別合計の GROUP BY 事前集計 +
(b)全取引の単一順次カーソルをカード番号の制御ブレークで併合、の2パスに
組み替え(出力 TXT/HTML は不変)。

Shift 残(横断仕上げ):
- コミット境界/ジャーナル最適化、SQL naming・SET OPTION 統一の方針文書化
- Lift版/Shift版の二系統運用ガイド(本番は Shift、回帰は Lift で突合)

**回帰検証 完了**: VRFINT(+起動 VFYINT)を整備。Lift(CBACT04C/不具合再現)と
Shift(CBACT04S/是正)の利息を口座別に突合し、不具合の金額的影響(最終口座=
MAX(TRANCAT_ACCT_ID)の未反映利息)を定量化・可視化(read-only、CDPRT出力)。
delta=0 が全口座(脱落口座を除く)で成立すれば一致、脱落口座の delta が
その口座の全利息=バイトレベルの差分。ユーザの既往検証(CBACT04C 69,402件
ゼロ不一致)の系譜に連なる回帰の枠組み。

**最終到達点**: AWS CardDemo を IBM i へ全面移植(Lift)+最適化/検証(Shift) —
オンライン17+バッチ11+オーソリ拡張4+アドオン4+Shift(CBACT04S/CBTRN02S/CBSTM03S
/VRFINT/VRFTRN)5=**全45プログラム**。3中核バッチ(利息/日次/ステートメント)を
集合演算化、回帰基準2種で Lift/Shift を突合可能。原本の潜在不具合(CBACT04C)は
忠実再現＋是正版を併存。BUILDALL でコンパイル可能な状態で完結。
