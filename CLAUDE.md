# Claude Code Launcher

タスクトレイ常駐型のClaude Codeランチャー（Windows向け）。

## 前提条件

- Windows 10/11
- `claude` コマンドがPATHに存在すること
- メインクレートは winreg・windows クレート等に無条件依存しており Linux ではビルドできない（Rust のビルド・テストは Windows か CI で回す）

## 開発コマンド

```bash
pnpm install        # 依存関係インストール
pnpm tauri dev      # 開発モード
pnpm tauri build    # 本番ビルド
pnpm bump <version> # バージョン一括更新（CHANGELOG.md・Cargo.lock も自動更新）
pnpm tag            # 現在バージョンのgitタグを作成してmain・タグをpush
```

リリースは `pnpm bump <version>` → コミット → `pnpm tag` の順。

## pnpm の版とビルドスクリプトの承認

- pnpm の版は `package.json` の `packageManager` が正。ワークフローの `pnpm/action-setup` には `version:` を書かない（両方に書いて食い違うと action がエラーで止まる）。
- 依存のビルドスクリプトは `pnpm-workspace.yaml` の `allowBuilds` で承認したものだけが動く。承認しているのは esbuild（vite 経由）と lefthook（`prepare` の `lefthook install` が使う）の 2 件で、どちらも pnpm 9 の頃から既定で実行されていた。未承認の依存が増えると install が `ERR_PNPM_IGNORED_BUILDS` で落ちるので、緩和フラグで避けず、承認するかどうかをユーザーに確認する。

## コミットの決まり

- **イシューごとに1コミットする。** git-cliff は Git 履歴からリリースノートを生成するため、`pnpm bump` 実行時に未コミットの変更があると CHANGELOG.md に反映されない（`pnpm bump` は未追跡ファイルを含む未コミットの変更があると、何も書き換えずに止まる）。
- **イシュー対応時は `Closes #N` をコミットメッセージに含める。** GitHub が閉じるのはクローズキーワード直後の番号 1 件だけで、`(#4)` は閉じず、`fix: #6 #7` は #6 しか閉じない。例: `fix: 説明 (Closes #N)`。閉じずに参照するなら `(Refs #N)`。
- 件名の `#N` にキーワードが無いコミットと、2 件以上のイシューを閉じるコミットは、commit-msg（`scripts/check-commit-msg.sh`）と CI の `commit-msg.yml`（PR のコミットと PR タイトル）が止める。イシューに触れないコミットは `#N` を書かないので、検査に掛からない。

## Rust 型と TypeScript 型

- フロント共有型は ts-rs で `src-tauri/bindings/` に自動生成する（属性の付け方と AppConfig にフィールドを足したときの `Settings.tsx` の扱いは `.claude/rules/rust-models.md`）。`src/types.ts` は手動定義なので、生成された型があれば import に置き換える。
- `src-tauri/bindings/` は手動編集しない（`.claude/settings.json` の PreToolUse フックが止める）。再生成は `pnpm ts:generate`（models.rs / config.rs の変更時は pre-commit が自動実行して git add する）。

## テストと品質チェック

```bash
pnpm test:all       # 全テスト一括（フロントエンド + Rust）
pnpm test           # フロントエンドテストのみ (Vitest)
pnpm hook:final     # 静的解析全チェック（ts/js の typecheck・lint・fmt と rs の clippy・fmt）
pnpm ts:generate    # Rust型からTypeScript型定義を生成
```

- After a change, run `pnpm exec vitest run --since-last-run` to test only what the change affects (experimental in Vitest 5.1; `vitest run --changed <ref>` does the same against a Git ref).
- Before you finish, run the whole suite once with `pnpm test`.

実際に止めるのは次の2つ。Claude の Stop フックは使わない（応答のたびに全体の clippy を回すことになり、Rust をビルドできない Linux では毎回落ちるため）。

- lefthook の pre-commit（`lefthook.yml`）: 変更したファイルの種類に応じて typecheck・lint・fmt・test、clippy・fmt、ts:generate を回す。commit-msg は件名の Conventional Commits 形式と、上記のイシュー参照を検査する。
- CI（`.github/workflows/`）: `ci.yml` の frontend ジョブ（ubuntu-latest で ts/js の typecheck・lint・fmt と `pnpm test`）と rust ジョブ（windows-latest で clippy・fmt・cargo test）ほか、下記のゲート。`pnpm hook:final` に検査を足したら `ci.yml` の該当ジョブにも足す。

失敗時の止まり方と commit 失敗の切り分けは `.claude/rules/troubleshoot.md`。

### CI のゲート

閾値・設定はそれぞれの設定ファイルとワークフロー冒頭のコメントが正。cccc と jscpd の閾値はラチェットで、複雑度や重複を減らして実測が下がったら閾値も下げる。

- 複雑度（cccc、`ci.yml` の complexity ジョブ、閾値は `cccc.toml`）: ローカルは `cccc .`（`--table` で表形式）。
- 重複（jscpd、`jscpd.yml`、設定は `.jscpd.json`）: 手元で測るときは CLI の `--ignore` を渡さず `.jscpd.json` を使う（`--ignore` は設定の ignore を置き換えて数値がずれる）。
- 依存の engines・os・cpu（`pnpm audit engines`、`audit.yml`）: pnpm 12.24.0 以降が要る。
- Rust 依存（`cargo deny`、`cargo-deny.yml`、設定は `src-tauri/deny.toml`）: licenses・bans・sources は PR と main push ごと。advisories は RustSec DB の更新でコード無変更の PR も落ちうるため、週1回の定期実行と手動実行だけ。落ちたら ignore せず依存更新で直す。

## ミューテーションテスト

cargo-mutants でテストがミュータントを検出できるかを確かめる。対象は `src-tauri/.cargo/mutants.toml` の `examine_globs`（scheduler / config / models / subscription）だけ。CI（`mutation.yml`）は main との差分に掛かるミュータントだけを windows-latest で試す。

```bash
# 道具（CI と同じ版。Cargo.toml の依存には入れない）
cargo install --locked cargo-mutants@27.1.0 cargo-nextest@0.9.152

# src-tauri/ で実行。差分は --relative=src-tauri が必須（根からのパスのままだと無言で 0 件）
cd src-tauri
git diff --relative=src-tauri origin/main...HEAD > /tmp/mutants.diff
cargo mutants --list --in-diff /tmp/mutants.diff
cargo mutants --in-diff /tmp/mutants.diff --in-place
```

- `--in-place` が要るのは、木をコピーすると .gitignore された `plugins/bin/*.exe` が無くなりビルドできないため。作業ツリーを直接書き換えて戻すので、中断したら `git diff` で残りが無いか確かめる。
- 結果は `src-tauri/mutants.out/`（`missed.txt` が生き残り、`outcomes.json` が集計）。ゲートは差分の生き残りが `MAX_MISSED` を超えると落ちる。落ちたらテストを足す。テストで殺せない等価ミュータントなら PR に理由を書いて上限を見直す（`#[mutants::skip]` は関数単位で検出力を失うので使わない）。

## UI確認

`pnpm tauri dev` 起動後、`playwright-cli` でTauri APIモックを注入してブラウザ上で確認する。手順は [docs/ui-check.md](docs/ui-check.md)（フロント変更後の実行は `.claude/rules/frontend.md`）。

## 設定

設定ファイル: `%APPDATA%\cc-launcher\config.json`（Rust 側は `src-tauri/src/config.rs`、TS 側は `src/types.ts` の `AppConfig`）
