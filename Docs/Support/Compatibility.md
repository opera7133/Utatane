# 互換性の確認

Utataneで使える機能は、ゴーストのSHIORI、シェルの定義、外部モジュールによって異なります。同じSHIORIを使うゴーストでも、Windows固有の機能や独自SAORIに依存する部分には違いがあります。

[公開NARの互換性調査](Corpus.md)で、配布ファイルの取得と静的検査の結果を作品別に確認できます。

## 導入前に確認する

[Utatane NAR検査](https://utatane-validate.wmsci.com/)では、NARに含まれるSHIORIと基本的な対応状況を確認できます。実行前の目安として利用してください。導入後はエクスプローラでゴーストを選び、「互換性を検査」から不足ファイルや未対応命令を確認できます。

検査結果に問題がなくても、会話の分岐や外部プログラムとの連携には実際の操作が必要です。まず次を試すと、普段の利用で困る部分を見つけやすくなります。

1. 起動して会話とメニュー操作を試す
2. クリック・撫で・選択肢が反応するか確認する
3. シェルや着せ替え、バルーンを切り替える
4. 終了して再起動し、名前や設定などの保存内容を確認する
5. 音声・ニュース・ネットワーク更新など、普段使う機能を試す

## SHIORI・SAORIを確認する

YAYA・里々などのmacOS用SHIORIは、モジュールカタログから導入できます。起動できない場合は「SHIORI読み込み診断」で、選択先のファイル、CPUの種類、直近の読み込み結果を確認してください。

SAORIは、ゴーストが音声再生、クリップボード、外部プログラムなどを使うための追加モジュールです。macOS用の互換モジュールがある場合は、共通導入して利用できます。Windows DLLを使う機能にはWineなどの設定が必要な場合があります。

詳しい選択方法、対応モジュール、必要な版は[SHIORI・SAORIの利用](Native-SHIORI.md)を参照してください。YAYA 6から5へ切り替える場合は、同ページの保存データの復元手順も確認してください。

## 表示・操作の対応範囲

SakuraScriptの命令、SHIORIイベント、シェルの定義については、次の表で対応内容と制約を確認できます。

- [SakuraScript互換表](../Reference/UKADOC-SakuraScript-Compatibility.md)
- [SHIORIイベント互換表](../Reference/UKADOC-SHIORI-Event-Compatibility.md)
- [テキストファイル互換表](../Reference/UKADOC-Text-File-Compatibility.md)
- [SSTP互換表](../Reference/UKADOC-SSTP-Compatibility.md)

表の「対応」は、対象機能の実装状況を示します。すべてのコンテンツや操作の組み合わせでの動作保証とは異なります。表示や操作に問題がある場合は、[トラブル対処と報告方法](Troubleshooting.md)を参照してください。

## Materia付属FIRSTを使う場合

対応版の`first.dll`を用意すると、Wineを介さずに実行できます。配置方法は[READMEの導入手順](../../README.md)を参照してください。会話・マウス操作・主要メニューに加え、Todo、通知、天気、メール確認などを利用できます。

Todoと通知は会話メニュー・入力欄から操作します。通知は対象のゴーストを起動している間に表示され、繰り返しやファイルの起動も指定できます。リストは各100件、内容は500文字までです。通知時に開くファイルには絶対パスを指定し、`~/`も利用できます。コマンドライン引数や、カンマ・角括弧・引用符などを含むパスは対応範囲外です。

現在の天気にはmacOSの位置情報とOpen-Meteoを利用します。メール確認はPOP3の`TOP`に対応したサーバーから、最大20件の送信者・件名を取得します。メール本文と削除操作は対象外です。元版のTodo・通知ファイルの移行は今後の対応項目です。

ごみ箱の清掃はログインユーザーのホーム内を、履歴整理とメモリ解放はUtatane自身を対象にします。Macの終了・再起動にはゴーストの確認選択肢と、macOSのオートメーション許可が必要になる場合があります。

## コンテンツのネットワーク更新

旧来の配布サイトとの互換性のため、HTTPの更新URLも利用できます。HTTPでは更新一覧とファイルのMD5照合だけでは通信経路の改ざんを防げないため、信頼できる配布元を利用してください。

HTTPSの証明書検証は有効です。Utatane本体の更新にはHTTPSとSparkleの署名検証を使用します。

## 開発版で使える機能と制限

2026年12月19日時点で利用できる機能と確認範囲をまとめました。通信オプションやエクスプローラの仕様は、[SSP 2.9.46](https://changelog.de10.moe/entry/2026/12/09/165115) と [2.9.47](https://changelog.de10.moe/entry/2026/12/13/083606) の変更履歴も参照しています。

| 項目 | 確認した範囲 |
| --- | --- |
| 起動時の選択・位置 | 起動するゴーストを選択でき、ウィンドウ位置も保存できます。前回起動枠とお気に入りを組み合わせた選択画面は未対応 |
| スナップ距離・予定通知の時刻 | 任意指定は保留。複数画面の座標基準と既存の通知ルールとの優先順位を要確認 |
| 読み上げ | 速度を調整でき、外部音声サービスにも接続できます。ローカルTTSサーバ指定は接続仕様の確認が必要 |
| HTTP系 | [情報通知・HTTP/3試行・HTTPエラー本文](../Reference/UKADOC-SHIORI-Event-Compatibility.md)を追加。実ネットワークでの比較は未実施 |
| エクスプローラ | SakuraScriptから開けます。検索、Finder表示、お気に入り登録と絞り込みに対応。キー操作は未検証 |
| 画像出力 | 実行中のサーフィス・バルーン出力に加え、シェル単体のコマンドを追加 |
| 同名ゴースト・ツール連携 | [SSTPのID指定とローカル通知例](../Reference/UKADOC-SSTP-Compatibility.md)を追加。IDと OnClaudeCode の引数はUtatane向けの取り決め |
| その他 | アーカイブの作成・展開と非同期移動に対応。Windowsの描画モードやトレイ操作はOSごとの差があり保留。外部起動系の追加は実行許可の範囲を要確認 |

開発環境では、次の例でSHIORIを起動せずサーフィス0と10をPNGに書き出せます。シェルのディレクトリと新しい出力先を指定してください。

```sh
swift run --package-path packages utatane-dump-surface "/path/to/shell/master" "0,10" "/path/to/new-output"
```

## 互換SAORIの対応範囲

[UKADOCの互換SAORI](https://github.com/ukatech/ukadoc-spec/blob/main/spec/saori-ex/compat.md)では、個別の引数は各作者の仕様に委ねられています。mciaudio は load・play・loop・stop に絞り、既存の mciaudior の再生処理を使う試験版をModules側に追加しました。原版との再生状態の差は未検証です。

[mciaudio 0.1.0-r1](https://github.com/opera7133/utatane-modules/blob/fc51ac4f15f95cd7fbb2e6b47a9ac71f3b86aac1/catalog/modules/mciaudio.json) は開発版の定義です。2026年12月19日に確認した[安定版カタログ](https://dl.wmsci.com/utatane/modules/index.json)には mciaudior のみ掲載されています。Utataneが mciaudio を検出しても、カタログからの導入は掲載後に利用できます。

houchi はロード時の効果、string は変換・正規表現の引数と戻り値、cpuusage は計測間隔・単位、hanayu は統計の取得方法・グラフの描画と表示許可が未確認です。この4件は作者の資料や配布版の使用例を確認してから判断します。
