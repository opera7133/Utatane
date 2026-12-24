# Utatane / 転寝

伺かのゴーストをmacOSで動かすアプリです。SSP向けに配布されているゴーストを、Macのデスクトップに立たせて話せます。

[公式サイト・ダウンロード](https://dl.wmsci.com/utatane/) · [使い方](https://dl.wmsci.com/utatane/docs/) · [変更履歴](CHANGELOG.md)

![Utataneのスクリーンショット](Design/SampleScreenShot.png)

## インストール

macOS 14以降が必要です。

1. [公式サイト](https://dl.wmsci.com/utatane/)からmacOS版をダウンロードする
2. DMGを開き、`Utatane.app`をApplicationsへドラッグする（ZIPの場合は展開して「アプリケーション」フォルダへ）
3. 起動し、画面の案内に従ってSHIORIモジュールを導入する

導入が終わると、同梱ゴースト「りあ」とバルーン「Ria」が使えます。公式配布版はDeveloper ID署名・公証済みです。過去の版は[Releases](https://github.com/opera7133/Utatane/releases)にあります。

## できること

- ゴーストとの会話、選択肢、マウス操作への反応
- シェル・バルーンの切り替え、着せ替え、アニメーション
- 複数ゴーストの同時起動、ウィンドウモード、発話履歴
- NARのインストール、SSPフォルダからの取り込み、コンテンツの更新・管理
- YAYA・里々・華和梨などのmacOS用SHIORI、SAORI、プラグインの利用
- 音声の読み上げ・認識、カレンダー、ヘッドライン、SSTP連携

表示言語は日本語・英語・簡体字中国語・繁体字中国語・韓国語に対応しています。

## ゴーストを追加する

配布されているNARをUtataneへドラッグ＆ドロップしてください。展開済みのSSPフォルダからゴーストやバルーンを取り込むこともできます。詳しくは[コンテンツの管理](Docs/Guide/Content.md)へ。

ゴーストが使うSHIORIや外部モジュールによって、動く範囲は変わります。対応するWindows版SHIORI・SAORIはゴーストの起動時に、Windows版プラグインは「プラグイン」メニューから許可すると、同梱ホストで使えます。必要なDLLや実行ファイルによっては、macOS用モジュールやWineの設定が必要です。同梱ホストは利用者の権限で動き、OSのサンドボックスによる隔離はありません。許可画面に表示されたDLLと、栞・プラグインが取り込む辞書やスクリプトなどの配布ファイルを照合します。許可は設定の「SHIORI」で取り消せます。自分のゴーストが動くかどうかは[互換性の確認](Docs/Support/Compatibility.md)で、モジュールの入れ方は[SHIORI・SAORIの利用](Docs/Support/Native-SHIORI.md)で確認できます。

## 関連リンク

- [ドキュメント一覧](Docs/README.md)・[トラブル対処](Docs/Support/Troubleshooting.md)
- [モジュールカタログ](https://dl.wmsci.com/utatane/modules/)：SHIORI・SAORI・プラグインの配布と導入手順
- [NAR検査](https://utatane-validate.wmsci.com/)：NARの構成や対応状況の確認
- [制作者向けガイド](Docs/Creators/Content-Authoring.md)・[ビルド・開発の手順](Docs/Development/Development.md)

## ライセンス

Utatane本体は[MIT License](LICENSE)です。NAR検証にはIgor Pavlovによるpublic domainの[LZMAデコーダー](packages/content-validator-lzma/NOTICE.txt)も使っています。

同梱の[Windows DLLホスト](tools/windows-dll-emulator/README.md)は[Unicorn 2.1.4](https://github.com/unicorn-engine/unicorn/tree/2.1.4)と静的にリンクし、GPL v2の条件で配布します。ライセンス本文、著作者一覧、ソースとビルド手順はアプリ内の `Contents/Resources/WindowsDLLHost` にあります。

SHIORI・SAORIの配布物とライセンスは[Utatane Modules](https://github.com/opera7133/utatane-modules)で確認できます。モジュールはカタログから追加できます。

同梱ゴースト「りあ」のシェルには、ボトル猫さんの「p016（寝不足）」を使用しています。専用バルーン「Ria」は、ろすえんさんの「[something like Template](https://github.com/lost-nd-xxx/something_like_balloon)」を元に制作しています。詳しい規約とクレジットは、それぞれの同梱READMEを参照してください。
