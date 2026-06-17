# CardDemo on IBM i — ビルド/デプロイ手順

z/OS COBOL/CICS/VSAM/IMS/MQ 版 AWS CardDemo を IBM i (RPG IV / DB2 for i /
DDS / CL) へ全面移植したソース一式のビルド手順です。

## 1. ソース構成（source physical files への対応）

| 本リポジトリ | IBM i ソースファイル | メンバ種別 |
|---|---|---|
| `qsqlsrc/*.sql`        | `CARDDEMO/QSQLSRC`   | DB2 DDL (RUNSQLSTM) |
| `qcpysrc/*.rpgleinc`   | `CARDDEMO/QCPYSRC`   | /COPY コピーブック |
| `qddssrc/*.dspf`       | `CARDDEMO/QDDSSRC`   | 画面 DDS |
| `qddssrc/*.prtf`       | `CARDDEMO/QDDSSRC`   | プリンタ DDS |
| `qrpglesrc/*.rpgle`    | `CARDDEMO/QRPGLESRC` | ILE RPG |
| `qrpglesrc/*.sqlrpgle` | `CARDDEMO/QRPGLESRC` | SQL 組込 ILE RPG |
| `qclsrc/*.clle`        | `CARDDEMO/QCLSRC`    | CL |

メンバ名は拡張子を除いたファイル名（例 `COSGN00C.sqlrpgle` →
メンバ `COSGN00C`）。`CDCOMMON` は `.rpgleinc` をメンバ `CDCOMMON` として
QCPYSRC に格納し、各プログラムの `/copy CARDDEMO/QCPYSRC,CDCOMMON` で参照。

## 2. ビルド（一括）

ソースを上記ソースファイルへ転送後、`BUILDALL` を実行すると依存順
（スキーマ → プリンタ/画面 → プログラム → CL）で全オブジェクトを作成します。

```
CALL CARDDEMO/BUILDALL
```

ビルド順序（BUILDALL 内）:
1. `CRTLIB CARDDEMO` + `RUNSQLSTM`（CRTSCHEMA, AUTHSCHEMA）= 16表＋索引
2. `CRTPRTF`（CDPRT）→ `CRTDSPF`（画面21本）
3. `CRTBNDRPG`（非SQLの RPGLE 3本）
4. `CRTSQLRPGI`（SQLRPGLE 34本）
5. `CRTBNDCL`（CL 15本）

すべて `ACTGRP('CARDDEMO')` で活性化グループを統一。SQLRPGLE は
`SET OPTION COMMIT=*CS/*NONE, CLOSQLCSR=*ENDMOD` を各ソースに埋め込み済み。

## 3. 初期化（データ投入 + サービス定義）

```
CALL CARDDEMO/DUSRSEC          /* 既定ユーザ 管理5/一般5 を USRSEC へ */
CALL CARDDEMO/LODMSTR          /* 9マスタを IFS インポートファイルから  */
CALL CARDDEMO/DEFMQ            /* MQ REQUEST/REPLY キュー + トリガ定義   */
```

LODMSTR は `/home/carddemo/import/*.csv` を CPYFRMIMPF で取込（固定長
ゾーン10進データは転送時に区切り形式へ整形、または DDS ステージ →
INSERT SELECT で zoned→packed 変換）。

## 4. 実行

オンライン: 5250 セッションから `CALL CARDDEMO/COSGN00C`（サインオン）。
管理者(type=A)は管理メニュー、一般は主メニューへ分岐。動的 CALLP で各画面へ
ルーティング。

バッチ/運用（CL）:
| CL | 内容 |
|---|---|
| `INTCALC &DATE`        | 利息計算（CBACT04C） |
| `POSTTRAN`             | 日次取引ポスティング（CBTRN02C） |
| `TRANREPT &S &E`       | 取引明細レポート（CBTRN03C、SORT省略） |
| `CREASTMT`             | ステートメント生成 TXT/HTML（CBSTM03A → IFS） |
| `EXPORTBR` / `IMPORTBR`| 支店移行データ移出 / 移入 |
| `TRANBKP`              | 取引バックアップ（GDG相当=日付サフィックス世代） |
| `TRANIDX`              | アクセスパス再編成（VSAM AIX 不要） |
| `OPENFIL`/`CLOSEFIL`/`WAITSTEP` | 環境準備/解放/待機 |

MQ サービス（トリガ起動）: `STRMQMTRM INITQNAME(CARDDEMO.INIT)` で
COPAUA0C（オーソリ）/ COACCT01（口座照会）が要求到着時に自動起動。

## 5. 移植パターン要約（z/OS → IBM i）

- 擬似会話(RETURN TRANSID+COMMAREA) → 対話型 RPG の EXFMT ループ
- COMMAREA → RPG データ構造パラメータ（CDCOMMON）
- XCTL PROGRAM(var) → 動的 CALLP（EXTPGM 変数）
- BMS 一覧(OCCURS) → サブファイル(SFL)、前方N+1先読み/後方降順でページング
- READ UPDATE→REWRITE → 楽観ロック（UPDATE…WHERE 旧値一致、0件で競合）
- WRITE(採番) → SELECT MAX()+1 → INSERT（23505 リトライ）
- VSAM KSDS → DB2 物理ファイル、代替索引 → CREATE INDEX
- JCL/INTRDR → SBMJOB（QCMDEXC）、SORT → SQL ORDER BY
- IMS 階層 DB(GU/GN/GNP) → DB2 親子表 + 複合キーカーソル/集合演算
- QSAM → IFS ストリーム（open/write/close）、DISPLAY → プリンタ CDPRT
- MQI（MQCONN/OPEN/GET/PUT/CLOSE/DISC）→ IBM MQ for i（同一、CMQ*コピーブック）
- CEEDAYS → %date + monitor、GDG → 日付サフィックス + 世代カウンタ・データエリア

## 6. 既知の論点

- **CBACT04C**: COBOL原本の潜在不具合（最終口座の利息が未反映になる不到達
  ELSE分岐）を忠実に再現し、`*** FIX ***` 行で修正版へ切替可能。Shift段で
  正式是正を採用予定。
- 固定長ゾーン10進データのロードは転送時整形 or DDSステージ方式の二択（§3）。
