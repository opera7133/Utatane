# SHIORIの配布と開発

SHIORIの移植、dylibが公開する関数、ビルドと検証、SHIOLINKの接続手順は[Utatane Modulesの開発ガイド](https://github.com/opera7133/utatane-modules/blob/main/docs/shiori-development.md)にあります。このページでは、ゴーストへ同梱して配布するときのUtatane側の差分だけをまとめます。

## SSPとの差分（先にここだけ）

| 項目 | Utataneでの扱い |
| --- | --- |
| macOS版の指定 | `ghost/master/descript.txt`に`shiori.macos`を併記すると、Windows用DLLと一つのゴーストで配布できます |
| 指定なしの場合 | 既知のSHIORIを自動判別した場合、ゴースト内の`shiori.dylib`も探索します。指定DLLがサブフォルダにある場合は、その横の同名dylibも候補になります |
| 依存ライブラリ | macOS側に必要な依存ライブラリとライセンスも同梱してください |
| Windows DLLのみの場合 | YAYA 5・6、里々、華和梨など一部のWindows版は、利用者の許可で同梱ホスト実行できます。macOS用モジュール導入済みでも「SHIORI読み込み診断」からゴーストごとにWindows版を選べます。32ビット版KAGARIなど、`lua54.dll`を静的にインポートする栞では、同じフォルダに32ビット版の`lua54.dll`を配置してください。栞のフォルダ以下で`lua54.dll`をインポートし`luaopen_*`を公開する32ビット版の拡張DLLも一部利用できます。外部通信や別の依存DLLを使う場合は、設定済みWineで起動できる場合があります。互換性の保証ではないため、確実に動かすならmacOS版を用意してください |

## WindowsとmacOSを同じゴーストで配布する

```text
shiori,example.dll
shiori.macos,libexample.dylib
```

Utataneは`shiori.macos`を優先します。異なるSHIORIを併置する場合や確実に指定したい場合は、自動探索に頼らず`shiori.macos`を使ってください。配布済みSHIORIを使う場合は[各モジュールの導入案内](https://github.com/opera7133/utatane-modules)に従います。

ゴーストの構成とNARの作成は[コンテンツ制作ガイド](Content-Authoring.md)、イベントとスクリプトは[SHIORIイベント互換表](../Reference/UKADOC-SHIORI-Event-Compatibility.md)・[SakuraScript互換表](../Reference/UKADOC-SakuraScript-Compatibility.md)を参照してください。
