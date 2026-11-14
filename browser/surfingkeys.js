// Surfingkeys の設定。ブラウザの Surfingkeys の「Load settings from」にこのファイルの GitHub raw URL を入れて読む:
//   https://raw.githubusercontent.com/PiaScot/dotfiles/master/browser/surfingkeys.js
// このリポジトリは公開なので、tailnet のホスト名・秘密情報は書かない（ホストは正規表現でぼかす）。

// rungrace の noVNC の画面（/rungrace/view/）では無効にする。キー入力を VNC にそのまま渡すため。
// /rungrace は /rungrace/view/ へ 302 で飛ぶので、view だけ見れば足りる。/rungrace/dashboard/ などでは効く。
settings.blocklistPattern = /^https:\/\/god77\.[^/]+\.ts\.net\/rungrace\/view(?:[/?#]|$)/i;

// an example to create a new mapping `ctrl-y`
api.mapkey('<Ctrl-y>', 'Show me the money', function() {
    api.Front.showPopup('a well-known phrase uttered by characters in the 1996 film Jerry Maguire (Escape to close).');
});

// an example to replace `T` with `gt`, click `Default mappings` to see how `T` works.
api.map('gt', 'T');

// an example to remove mapkey `Ctrl-i`
api.unmap('<Ctrl-i>');
api.unmap('<Space>t');

// set theme
settings.theme = `
.sk_theme {
    font-family: Input Sans Condensed, Charcoal, sans-serif;
    font-size: 10pt;
    background: #24272e;
    color: #abb2bf;
}
.sk_theme tbody {
    color: #fff;
}
.sk_theme input {
    color: #d0d0d0;
}
.sk_theme .url {
    color: #61afef;
}
.sk_theme .annotation {
    color: #56b6c2;
}
.sk_theme .omnibar_highlight {
    color: #528bff;
}
.sk_theme .omnibar_timestamp {
    color: #e5c07b;
}
.sk_theme .omnibar_visitcount {
    color: #98c379;
}
.sk_theme #sk_omnibarSearchResult ul li:nth-child(odd) {
    background: #303030;
}
.sk_theme #sk_omnibarSearchResult ul li.focused {
    background: #3e4452;
}
#sk_status, #sk_find {
    font-size: 20pt;
}`;
