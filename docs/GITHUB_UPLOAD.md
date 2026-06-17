# GitHub へのアップロード手順 / Pushing to GitHub

このリポジトリは git 初期化＋初期コミット済みです（`main` 相当の1コミット）。
以下のいずれかで GitHub に公開し、チームへ共有してください。

## A. 新規リポジトリを作って push（コマンド）

1. GitHub 上で空のリポジトリを作成（README/LICENSE は付けない）。
   例: `https://github.com/<org>/carddemo-ibmi`

2. ローカルで（このフォルダを展開した場所で）:

```bash
# ブランチ名を main に
git branch -M main

# リモート登録（HTTPS の例）
git remote add origin https://github.com/<org>/carddemo-ibmi.git

# push（初回。認証は Personal Access Token もしくは SSH 鍵）
git push -u origin main
```

SSH を使う場合のリモート例:
```bash
git remote add origin git@github.com:<org>/carddemo-ibmi.git
git push -u origin main
```

## B. GitHub CLI を使う場合

```bash
gh repo create <org>/carddemo-ibmi --private --source=. --remote=origin --push
```
（`--private` を `--public` にすれば公開リポジトリになります）

## C. 既に初期化済みなので不要なこと

- `git init` は実行済み。`git add` / 初回 `commit` も実行済みです。
- そのまま remote 追加 → push だけで共有できます。

## チーム共有のヒント

- README 冒頭にビルド（`CALL CARDDEMO/BUILDALL`）と初期化（DUSRSEC/LODMSTR/DEFMQ）の
  ワンライナーがあります。レビュー担当はまず `docs/BUILD.md` と `docs/ROADMAP.md` を。
- `.gitignore` でコンパイル後オブジェクト（*.PGM 等）と IFS 実行時出力（STMT.* 等）は
  除外済み。**ソースのみ**が追跡対象です。
- ライセンスは Apache-2.0（AWS CardDemo の派生）。`NOTICE` に出典表記。社外公開時は
  組織のOSSポリシーに沿って著作権表記（NOTICE 先頭行）を調整してください。
- Issues / PR を使う場合は、ブランチ運用（例: `feature/*` → PR → `main`）と
  コードレビュー観点（Lift=忠実性、Shift=等価性＋性能）をチームで合意すると進めやすいです。
