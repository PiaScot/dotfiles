---
name: leak-check
description: push の前に、まだ push していない commit に公開したくないもの（秘密情報・個人情報・ユーザーが会話で明かした私的なこと）が入っていないかを検査し、見つけたら直し方と、私的な規則（~/.config/gitleaks/private.toml）に足す候補を出す。「push 前に確認」「漏れてないか見て」と頼まれたとき、commit をまとめて push の準備をしたとき、ユーザーが公開したくない情報を会話で明かしたときに使う。
---

# leak-check: push 前の漏えい検査

仕組みは 2 層。**機械の層**は gitleaks（`~/.config/git-hooks/pre-push` が push のたびに自動で走る。
`core.hooksPath` でこれを指したリポジトリだけ。リポジトリ自身の `.git/hooks/pre-push` があれば検査の後にそれも走る）。
**この skill の層**は Claude の判断で、規則に書けないもの・まだ規則に無いものを拾い、規則を育てる。
ユーザーに一覧を書かせない。候補は Claude が出し、ユーザーは了承するだけ。

## 規則の置き場所（すべてリポジトリの外）

| ファイル | 中身 | 効く範囲 |
|---|---|---|
| `~/.config/gitleaks/private.toml` | 全プロジェクトで公開したくない値（ユーザーのメール・tailnet のホスト名など） | 全リポジトリ |
| `~/.config/gitleaks/projects/<ディレクトリ名>.toml` | そのプロジェクトだけの値・誤検知の除外。`[extend] path` で private.toml を取り込む | そのリポジトリだけ |

`git leak-check` は `projects/<名前>.toml` があればそれ、無ければ `private.toml` を使い、最初に `規則: …` と出す。
`projects/<名前>.toml` はひな型 `project-template.toml`（この skill の隣）から作る:
`mkdir -p ~/.config/gitleaks/projects && sed "s|__HOME__|$HOME|" <ひな型> > ~/.config/gitleaks/projects/<名前>.toml`
（`[extend] path` は絶対パスでないと失敗する）。足す値がどのプロジェクトにも当てはまるなら private.toml、そのプロジェクトだけなら projects へ。

## 守ること

- 私的な値（ホスト名・メール・本名・住所など）は **`~/.config/gitleaks/` の toml にだけ**書く。リポジトリ・commit メッセージ・
  ticket・この SKILL.md・メモリーには書かない（書くのは「何の種類か」だけ）。返答で触れるときも、必要な範囲でぼかす。
- `.env` などの秘密のファイルは読まない（共通の安全ルール）。gitleaks は `--redact` で動かす。
- 直してよいのは **まだ push していない commit** だけ（`git commit --amend`、`git rebase` は合意してから）。push 済みの履歴の書き換え・
  `--force` はしない。push 済みの漏えいは、事実と取れる手（鍵の失効・リポジトリの対応）をユーザーに伝える。

## 手順

1. **範囲**: `git log --oneline @{u}..HEAD`（上流が無ければ `HEAD --not --remotes`）。commit が無ければ「push するものは無い」で終わり。
2. **機械の検査**: `git leak-check`（`home/.local/bin/git-leak-check`。pre-push と同じ規則で、push される commit だけを見る。push はしない）。
   **作業の区切りでユーザーに push を勧めるときは、必ずこれを走らせ、結果（OK/NG と検査した commit の数）を返答に書いてから勧める**
   （2026-11-15 ユーザーの指示: push してから漏れに気づくと直すのが遅い）。
3. **Claude の目での検査**: `git log -p @{u}..HEAD` の差分と commit メッセージを読み、次を探す。
   - 会話・メモリー・CLAUDE.md から分かる、ユーザーが公開したくなさそうなもの（tailnet のホスト名、内部の URL・IP、個人のメール、
     本名・住所・勤務先・予定、他人の名前、家族・健康・お金の話、私的なプロジェクトの中身）
   - 規則に無い形の秘密（設定ファイルに貼られたトークン、URL のクエリの鍵、スクリーンショット・ログの中の値）
   - 作業ツリーの未 commit の変更は範囲外（ただし push の前に commit されそうなら一言添える）
4. **報告**: 見つかったものを「どの commit・どのファイル・何の種類」で並べる（値そのものは出さないか、ぼかす）。それぞれに
   直し方（ぼかす・消す・正規表現にする・別ファイルに出して gitignore）を付ける。何も無ければ「push してよい」と言い切る。
5. **規則を育てる**: 3 で見つけたもの、会話でユーザーが明かした「公開したくないもの」を、`private.toml` か `projects/<名前>.toml` の `[[rules]]` の候補として出す
   （`id`・`description`・`regex`・`keywords`）。**了承を得てから**足し、足したあと手順 2 をもう一度走らせて効くことを確かめる。
   誤検知が出たら、その規則を狭める（正規表現の見直し、プロジェクトの toml の `[[allowlists]]`・`[extend] disabledRules`）。
6. **知見を残す**: 下の「育てた知見」に、一般化した教訓だけを足す（値は書かない）。ある程度たまったらコーディネーターに報告して、
   他のプロジェクトの skill として共有する（2026-11-15 ユーザーの方針）。

## フックで止められたとき

`~/.config/git-hooks/pre-push` が止めたら、出力の RuleID・File・Line を見て手順 4 と同じく直し方を出す。誤検知だと確かめられたら、
`~/.config/gitleaks/projects/<名前>.toml` の `[[allowlists]]`（無ければひな型から作る）に足す候補を出し、了承を得て足す。
`git push --no-verify` は案内しない（~/projects・god77-gateway などリポジトリ自身の「push 禁止」のフックも飛ばしてしまう）。

## 育てた知見

- （2026-11-15）commit の作者の欄のメールは gitleaks の対象外（差分だけを見る）。dotfiles では push 済みの全 commit に既に入っているので、
  隠すなら今後の commit を GitHub の noreply アドレスにするしかない。
- （2026-11-15）ユーザーから貼られた設定に私的なホスト名がそのまま入っていることがある。取り込むときに正規表現でぼかす
  （Surfingkeys の blocklistPattern の例）。
- （2026-11-15）gitleaks の `[extend] path` は相対パスだと cwd から引かれて失敗する。絶対パスで書く。
- （2026-11-15）リポジトリが自分の `.git/hooks/pre-push` を持つことがある（god77-gateway）。共通のフックはそれを後から呼ぶので、
  `core.hooksPath` を変えても元のフックは止まらない。
