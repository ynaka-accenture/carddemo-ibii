# CardDemo for IBM i

AWS Mainframe Modernization の **CardDemo**（z/OS / COBOL・CICS・BMS・VSAM・JCL・IMS・MQ）を、
**IBM i（ILE RPG / SQLRPGLE・DB2 for i・DDS・CL）** へ全機能・全業務もれなく移植したリファレンス実装です。

> A faithful, full-coverage port of the AWS Mainframe Modernization **CardDemo**
> sample from z/OS (COBOL/CICS/BMS/VSAM/JCL/IMS/MQ) to **IBM i**
> (ILE RPG / SQLRPGLE / DB2 for i / DDS / CL).

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-IBM%20i-success.svg)]()
[![Lang](https://img.shields.io/badge/lang-RPGLE%20%7C%20SQLRPGLE%20%7C%20CL%20%7C%20DDS-informational.svg)]()

---

## 概要 / Overview

クレジットカード管理デモアプリ CardDemo を、Lift（忠実移植）→ Shift（IBM i 最適化）の
二段で IBM i 化しています。オンライン（5250）、バッチ、オーソリ拡張（MQ/IMS）、
アドオン（取引種別・口座照会・日付サービス）まで網羅し、運用 JCL も CL に変換済みです。

| 区分 | 本数 | 主な内容 |
|---|---|---|
| オンライン (DDS+RPGLE) | 17 | サインオン/メニュー2/口座2/カード3/取引3/支払/ユーザ4/レポート要求 |
| バッチ (SQLRPGLE) | 11 | 口座/カード/XREF/顧客出力、日次取引3、利息計算、明細、ステートメント、日付検証、移出入 |
| オーソリ拡張 | 4 | MQオーソリ処理、照会2画面、不正マーキング、期限切れパージ |
| アドオン | 4 | 取引種別 一覧/保守、口座照会(MQ)、日付サービス(MQ) |
| Shift 最適化/検証 | 5 | 利息/日次/ステートメントの集合演算版 + 回帰検証2種 |
| **合計** | **45** | + DB2 16表・画面DDS21・プリンタ1・CL17・コピーブック1 |

詳細な進捗と設計判断は [`docs/ROADMAP.md`](docs/ROADMAP.md)、
ビルド/デプロイ手順は [`docs/BUILD.md`](docs/BUILD.md) を参照。

---

## リポジトリ構成 / Repository layout

```
carddemo-ibmi/
├── qsqlsrc/     DB2 for i DDL              (CRTSCHEMA, AUTHSCHEMA)
├── qcpysrc/     /COPY コピーブック         (CDCOMMON = COMMAREA テンプレート)
├── qddssrc/     画面 DDS 21 + プリンタ 1   (CO*.dspf, CDPRT.prtf)
├── qrpglesrc/   ILE RPG / SQLRPGLE 38      (オンライン/バッチ/オーソリ/アドオン/Shift)
├── qclsrc/      CL 17                      (実行/環境/ロード/MQ定義/ビルド/検証)
└── docs/        ROADMAP.md, BUILD.md
```

ソースメンバ名は拡張子を除いたファイル名（例 `COSGN00C.sqlrpgle` → メンバ `COSGN00C`）。
各ソースファイルは IBM i のソース物理ファイルへ対応します（`docs/BUILD.md` の対応表参照）。

---

## ビルド / Build

ソースを IBM i のライブラリ `CARDDEMO` 配下のソース物理ファイル
（`QSQLSRC` / `QCPYSRC` / `QDDSSRC` / `QRPGLESRC` / `QCLSRC`）へ転送し、一括ビルド：

```cl
CALL CARDDEMO/BUILDALL
```

`BUILDALL` は依存順（スキーマ → プリンタ/画面 → RPGLE → SQLRPGLE → CL）で
`CRTLIB / RUNSQLSTM / CRTPRTF / CRTDSPF / CRTBNDRPG / CRTSQLRPGI / CRTBNDCL`
を実行し、全オブジェクトを作成します。

## 初期化 / Initialize

```cl
CALL CARDDEMO/DUSRSEC      /* 既定ユーザ(管理5/一般5) を USRSEC へ */
CALL CARDDEMO/LODMSTR      /* 9マスタを IFS インポートからロード   */
CALL CARDDEMO/DEFMQ        /* MQ REQUEST/REPLY キュー + トリガ定義 */
```

## 実行 / Run

- オンライン：`CALL CARDDEMO/COSGN00C`（サインオン）。type=A は管理メニュー、それ以外は主メニューへ。
- バッチ：`INTCALC`（利息）/ `POSTTRAN`（日次）/ `TRANREPT`（明細）/ `CREASTMT`（ステートメント）等の CL。
- MQ サービス：`STRMQMTRM INITQNAME(CARDDEMO.INIT)` で COPAUA0C/COACCT01/CODATE01 がトリガ起動。

既定ユーザ例：`ADMIN001 / PASSWORD`（管理者）、`USER0001 / PASSWORD`（一般）。

---

## Lift と Shift / Two-stage approach

- **Lift（忠実移植）**：z/OS の挙動をバイトレベルで再現。CICS擬似会話→EXFMT、COMMAREA→DS、
  XCTL→動的CALLP、BMS一覧→サブファイル、READ UPDATE→楽観ロック、WRITE採番→MAX+1 INSERT、
  VSAM→DB2、JCL/INTRDR→SBMJOB、IMS階層→DB2親子表、QSAM→IFS、CEEDAYS→%date、GDG→日付サフィックス。
- **Shift（IBM i 最適化）**：利息 `CBACT04S`、日次 `CBTRN02S`、ステートメント `CBSTM03S` を
  集合演算化。回帰検証 `VRFINT`/`VRFTRN` で Lift 版と突合可能。

> **既知の互換挙動**：利息計算 `CBACT04C` は原本COBOLの潜在不具合（最終口座の利息が
> 未反映になる不到達ELSE分岐）を忠実に再現しています。是正版は `CBACT04S`。
> 差分は `VFYINT`（→`VRFINT`）で口座単位に定量化できます。

---

## ライセンス / License

Apache License 2.0（[`LICENSE`](LICENSE)）。本リポジトリは AWS Mainframe Modernization
CardDemo（Copyright Amazon.com, Inc.；Apache-2.0）の派生物です。出典表記は [`NOTICE`](NOTICE)。

This is a derivative work of the AWS Mainframe Modernization CardDemo sample
(Apache-2.0). See [`NOTICE`](NOTICE) for attribution.
