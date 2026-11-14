// Surfingkeys の設定。ブラウザの Surfingkeys の「Load settings from」にこのファイルの GitHub raw URL を入れて読む:
//   https://raw.githubusercontent.com/PiaScot/dotfiles/master/browser/surfingkeys.js
// このリポジトリは公開なので、tailnet のホスト名・秘密情報は書かない（ホストは正規表現でぼかす）。

// rungrace の noVNC の画面（/rungrace/view/）では無効にする。キー入力を VNC にそのまま渡すため。
// /rungrace は /rungrace/view/ へ 302 で飛ぶので、view だけ見れば足りる。/rungrace/dashboard/ などでは効く。
settings.blocklistPattern = /^https:\/\/god77\.[^/]+\.ts\.net\/rungrace\/view(?:[/?#]|$)/i;

// ---- ここから下は今の設定（ユーザーから受け取って移す） ----
