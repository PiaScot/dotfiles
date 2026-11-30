# dotfiles

端末・エディタの環境設定（zsh・tmux・nvim・fish・htop・zellij・cargo）を、自作の backup / restore で複数の Ubuntu（god77・WSL2）に再現する。
台帳（`~/projects/.docs/ownership.md`）での持ち物は「端末・エディタの環境設定」。概要と使い方は `README.md`。

## 構成

- `home/`: `$HOME` に **symlink** で置かれる実体。`home/.zshrc` を編集する = god77 の `~/.zshrc` を直接変えること（保存した時点で効く）。
- `scripts/`（`lib.sh`・`backup.sh`・`restore.sh`・`install.sh`・`toolchains.sh`）、`profiles/`（`desktop`・`server`・`wsl`）、`packages/`（apt の一覧）、`setup.sh`。
- `windows-host/`: Windows 側で使うもの。Linux の restore の対象外。
- nvim: `home/.config/nvim/`（`init.lua`・`plugin/`・`lua/`・`lsp/`）。Claude Code は普段、tmux のウィンドウの中の nvim の端末（`:terminal`）で動いている。

## 注意

- 作業ツリーにユーザーの未 commit の変更があることが多い。commit は自分が変えたファイルだけを `git add <file>` で選ぶ（`git add -A` をしない）。
- `home/` の変更は即座に実環境に効く。壊れると次のログイン・次の nvim の起動から影響が出るので、zsh・nvim は起動して確かめてから commit する。
- 検査: シェルは `shellcheck`。

## 開発の進め方: Claude（司令塔）+ OpenCode（実装担当）

god77 の共通ルールは親の `~/projects/CLAUDE.md`（このファイルと一緒に読み込まれる）。**このプロジェクトのセッションはコードを編集してよい**。

- 仕様が決まった実装は OpenCode に任せる: `oc-delegate run -m <model> -a <変更してよいファイル> <指示文ファイル>`（プロジェクトの中で実行）。
  使い方・出口の検査は `~/projects/.docs/opencode-delegation.md` §5〜§6。取り込まずに捨てるときは `oc-delegate discard <task> "<理由>"`（委譲の記録に残る）。
- **自分で書く前に、まず委譲する**（Claude の利用枠を節約するため。ユーザーの指示、2026-10-11）。Claude が直接編集してよいのは次だけ:
  直す場所が特定済みで 1 ファイル・10 行程度までの修正／ドキュメント・設定・CLAUDE.md／実データ・本番に触れる作業／委譲が 2 回失敗したもの。
  それ以外（リファクタリング・名前の変更・複数ファイルにまたがる修正・テストの追加・機能の実装）は、小さくても `oc-delegate` に出す。
  `sed -i`・`python3 -` などでの書き換えも直接編集に数える。調べて分かったこと（ファイル・行・直し方）は指示文に書き、OpenCode に調べ直させない。
- モデルは、こなせる一番安いものから選ぶ（失敗したら一段上げて 1 回だけやり直す）:
  1. `deepseek-v4.1-flash`: 機械的な作業（名前の変更、型どおりのリファクタリング、原因が分かっているバグ修正、テストの追加）と普段の実装（仕様から新しいコードを書く）
  2. `minimax-m3`: 1 が失敗したときのやり直し（拒否されたコマンドを言い換えて試し続けることが多いので 2 番手。2026-10-12）
  3. 重要な実装: 1 と 2 に同じ指示を出して良い方を取る → 駄目なら `glm-5.3`（遅く高い）→ Claude が自分で
- 原因の調査・指示文・設計・レビュー・commit・`docker compose` などの反映は Claude が行う。
- コードを調べるときは、定義・参照・呼び出し元・型を LSP のツールで引く（Go・TypeScript・Python。rg は文字列・設定・ドキュメント、LSP の無い言語に使う）。LSP のツールは最初は名前しか読み込まれていないので、`ToolSearch` で `select:LSP` を読み込んでから使う（2026-10-17、ユーザーの判断）。
- `opencode` を直接実行しない（`oc-delegate` だけが入口）。
- 言語環境・準備のコマンドは `god77-agent.json`。OpenCode 向けの約束は `AGENTS.md`。
