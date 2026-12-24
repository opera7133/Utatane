# Utatane対応ガイド（ゴースト・SHIORI・SAORI制作者向け）

SSP向けの構成・辞書・電文はそのまま使えます。Utatane専用形式への作り直しは不要です。まず元のNAR／フォルダで動く範囲を確認し、macOSで実行できない部分だけを切り分けてください。対応の有無は[互換性の確認](../Support/Compatibility.md)、[Native SHIORI / SAORI](../Support/Native-SHIORI.md)、[UKADOC互換表](../Reference/UKADOC-Text-File-Compatibility.md)で確認できます。

## SSPとの差分（先にここだけ）

| 項目 | Utataneでの扱い |
| --- | --- |
| 既知の辞書型SHIORI（YAYA、里々、華和梨、美坂など） | Windows DLLを同梱したままでも、導入済みのmacOS用モジュールで辞書を実行できる場合があります。YAYA 5・6、里々、華和梨は付属のWindows版も同梱ホストで起動・会話できる場合があり、macOS用モジュール導入済みでも「SHIORI読み込み診断」からゴーストごとにWindows版を選べます（手動で栞を指定している場合と、`shiori.macos`指定がある場合は選べません）。対応範囲は[Native SHIORI / SAORI](../Support/Native-SHIORI.md)へ |
| 独自SHIORI／SAORI | macOS用dylib（標準ABI）か、SHIORIはSHIOLINK外部プロセスで追加します。`shiori.macos`でWindows版と併記できます（[SHIORI開発ガイド](SHIORI-Development.md)） |
| Windows DLL／EXE、COM、レジストリ、HWND依存 | そのままでは動きません。一部のWindows版SHIORI・SAORIは、利用者が起動時に許可すると同梱ホストで実行できますが、互換性の保証ではありません。32ビット版KAGARIなどでは同じフォルダの`lua54.dll`と一部のLua拡張DLLも一緒に許可できます。これらはSAORIではなく、栞・プラグイン本体と一緒に許可する依存DLLとして扱います。Windows版プラグイン（PLUGIN/2.0）の一部は「プラグイン」メニューで許可すると同梱ホストで動きます（[ネイティブプラグイン](Native-Plugins.md)）。独自の依存DLLやWindows固有機能を使うものは起動できないことがあります。設定済みWineで起動できる場合もあります |
| ファイル名の大文字小文字 | 配布先のファイルシステムによって問題になることがあります。`descript.txt`の指定と実ファイル名を一致させてください |
| 状態ファイル | 内蔵実装は元のゴーストを変更しないため、可変状態をApplication Support側へ分離して保存するものがあります。新規インストール時と継続利用時で分けて確認してください |
| Utatane独自の追加 | 音声EQ／スペクトラム、祝日通知、共通モジュールの依存宣言（下記） |

同梱ホストは利用者の権限で動き、OSのサンドボックスによる隔離はありません。許可画面に表示されたDLLと、栞・プラグインが取り込む辞書やスクリプトなどの配布ファイルを照合します。許可は設定の「SHIORI」で取り消せます。

「Windows版を残しつつUtataneにも対応する」なら、配布物を分ける前に同じ辞書・設定を両方で使えるか試すのが近道です。SSPと応答を変える場合も、実際に異なる項目だけに限定してください。OS判定、HWND、プロセス操作などは互換値や未対応値になることがあります。

## 既存のSSP向けゴーストを対応させる

Utatane専用の分岐を足す前に、元のNARをインストールするか「SSPフォルダから取り込む」で確認します。

1. ゴースト一覧に名前が出るか
2. `OnBoot`の会話とサーフェスが出るか
3. ランダムトーク、クリック、選択肢が動くか
4. 終了と再読み込み後に変数が保たれるか
5. 追加シェル、バルーン、着せ替え、更新が動くか
6. SAORIや外部プログラムを使う機能だけを個別に試す

起動しない場合は`ghost/master/descript.txt`の`shiori`、ファイル名の大文字小文字、辞書の文字コードを先に確認してください。Windows依存の機能は、対応SAORIへの置き換え、その機能なしの代替動作、macOS版モジュールの追加の順で検討してください。通常の会話までWineやWindows DLL実行を必須にする前に、内蔵実装・導入済みモジュールで動く範囲を確認してください。

## ゴーストを新しく作る場合の差分

構成は通常の伺かと同じです。Utatane側で押さえる点だけ挙げます。

- `ghost/master/descript.txt`の`shiori`に使用モジュール名を明記してください。省略時は`shiori.dll`を探します。古いゴースト互換用に`alias.txt`の指定も読みますが、新規作成では使いません。
- 既知の辞書型SHIORIを選ぶと、SSPと一つの配布物にまとめやすくなります。ただし内蔵実装が元のSHIORIの全機能を再現しているとは限りません。使う関数や構文は両方で確認してください。
- 動作確認は`OnBoot`→`OnClose`・`OnAITalk`→`OnMouseDoubleClick`・`OnChoiceSelect`→サーフェス・SERIKO・着せ替え→SAORI・更新・ゴースト間通信の順に増やすと原因を分けやすくなります。
- SakuraScriptやイベントごとの差は[SakuraScript互換表](../Reference/UKADOC-SakuraScript-Compatibility.md)と[SHIORIイベント互換表](../Reference/UKADOC-SHIORI-Event-Compatibility.md)で確認してください。

## SAORIを対応させる

まず[対応SAORIの一覧](../Support/Native-SHIORI.md#saori)に同じ機能がないか確認してください。音声再生の`mciaudio`はモジュールカタログから試験版を導入できます。`mciaudior.dll`などの既知名は、対応SHIORIがSAORI構文から呼び出す場合に導入済みdylibへ接続されます。

独自SAORIは、SAORI/1.0電文と`loadu`（または`load`）、`request`、`unload`を持つmacOS用モジュールとして移植します。要求・応答の意味は既存版と揃え、OS依存部分だけを差し替えると辞書を共通化できます。

- モジュールと相対パスは`ghost/master`内へ置きます。
- macOS版はUTF-8の`loadu`を優先します。
- `Result`、`Value`、`ArgumentN`など元のSAORIが返すヘッダーをテストしてください。
- 外部EXE、COM、独自ウィンドウ、Windows HWNDを前提にしないでください。
- 失敗や未対応操作は、空の成功応答ではなく呼び出し側が判別できる応答にしてください。
- Windows版とmacOS版でファイル名を変える場合、ロード先の選択はSHIORI側で行ってください。Utataneが任意のWindows SAORI名からmacOS版を自動推測することはありません。

DLLを同梱しないSAORIなど、ファイルの存在から判定できない依存は`ghost/master/utatane-modules.json`へ宣言できます。Utatane独自の補助ファイルで、既存のSHIORI・SAORI登録を置き換えるものではありません。

```json
{
  "schemaVersion": 1,
  "modules": [
    { "id": "httpc", "kind": "saori" },
    { "id": "clipcopy", "kind": "saori" }
  ]
}
```

`id`はModulesカタログのID、`kind`は`shiori`または`saori`です。共通導入が必要なものだけを指定してください。同じIDは重複できず、最大128件、ファイルは64KBまでです。プラグインの依存宣言には対応しません。形式が不正な場合は起動前に修正を案内します。「SHIORI読み込み診断」では不足モジュールや導入候補の有無を確認できます。

## 音声のEQとスペクトラム（Utatane独自）

`\![sound,play/load/option,...]`で音声ごとのグラフィックEQを指定できます。

```text
\![sound,play,bgm.wav,--eq=0:0:-6:0:0,--eq-preamp=-3,--spectrum=50,--spectrum-bands=5]
\![sound,option,--eq=0:0:3:0:0]
\![sound,option,--eq=,--eq-preamp=0]
```

- `--eq=`は低い帯域から順に5・10・15・31個のゲインをコロンで区切ります。整数・小数を受け付け、各値は±24dBに丸めます。空なら帯域を0dBへ戻します。それ以外の個数や有限でない数値では現在の設定を保ちます。
- `--eq-preamp=`は全体ゲインで、同じく±24dB、既定は0です。帯域を戻してもpreampは保持されるので、両方戻す場合は上の例のように指定してください。
- 帯域の中心周波数は[UKADOCの固定表](https://github.com/ukatech/ukadoc-spec/blob/0fc56cb0551a56e6da2f1ec3f27864b0f91076b0/list/sakura-script/sound/notes_sound_spectrum.md)に合わせています。ナイキスト周波数の90%以上にあるEQ帯域は無効です。
- EQ設定はその音声だけに適用し、停止・終了後に再生し直すと既定値へ戻ります。一時停止中の変更やシークでは待機状態を保持します。
- `OnSoundSpectrum`は指定間隔で送ります。帯域数は0・5・10・15・31、ピーク保持は`--spectrum-hold`で指定します。チャンネル別・帯域別のレベルと再生位置を取得できます。一時停止中は通知を止め、停止時はゼロのレベルを返します。MIDI・CD・動画の解析と、SSPとの数値の完全一致は未対応です。
- 複数の音声を同時に再生でき、EQとスペクトラム解析は音声ファイルごとに独立しています。
- スペクトラム解析はEQ・preamp・volumeの処理後、左右balanceの処理前の波形に対して行います。ミュート中も解析結果は出ます。

音声オプション全体は[UKADOCの正本](https://github.com/ukatech/ukadoc-spec/blob/0fc56cb0551a56e6da2f1ec3f27864b0f91076b0/list/sakura-script/sound/notes_sound.md)を、CD再生や動画ウィンドウなどの制限は[対応表](../Reference/UKADOC-SakuraScript-Compatibility.md)を参照してください。

## 祝日の通知（Utatane独自）

起動時、今日が表に載っている祝日なら`OnNotifyUserInfo`の直後に`OnNotifyHolidayInfo`をNOTIFYします。Reference0は祝日名、1は`2026,01,01`形式の日付、2は国コードです。戻り値は表示しません。開発用パレットの仮想日付で再現できます。日付が変わっただけでは再通知しません。

日本の1955〜2027年の表を同梱します（出典: [内閣府「国民の祝日について」](https://www8.cao.go.jp/chosei/shukujitsu/gaiyou.html)）。未掲載の年は推測しません。

独自の表は、コンテンツフォルダ（標準では`~/Library/Application Support/Utatane`。「機能」→「コンテンツ管理」からFinderで開けます）の`calendar/holidays-JP.txt`等に置きます。`calendar`フォルダがなければ作ってください。macOSの地域の2文字国コードを使い、国別の表がない場合は`holidays.txt`を使います。国別の同梱表があれば既定表には切り替わりません。独自の国別表は同梱表より優先され、その日に記載がなくても同梱表で穴埋めしません。UTF-8の`YYYY-MM-DD,祝日名`または`YYYY/M/D,祝日名`を1行ずつ記載し、`#`で始まる行と空行は無視します。国別でない既定表を使った場合、Reference2は空です。

## Utataneでの確認方法

- 構成だけ先に確認: [Utatane NAR検査](https://utatane-validate.wmsci.com/)へNARをアップロード。SHIORIの判定、対応状況、基本的な構成上の問題を確認できます。静的な確認なので、表示・会話・SERIKO・SAORIの動作保証ではありません。
- 利用者と同じ条件: NARをUtataneへドラッグ＆ドロップして新規インストール。
- 既存環境から: 「SSPフォルダから取り込む」。
- 繰り返し編集: コンテンツフォルダをFinderで開いて編集し、「現在のゴーストを再読み込み」。

CLIとNAR検査サイトはstored・deflate・LZMA圧縮のZIP/NARを扱います。アーカイブ50MB、展開合計200MB、1ファイル64MB、テキスト1ファイル8MBなどの制限があり、LZMA辞書は64MBまでです。

NARには通常の`install.txt`を入れ、少なくとも`charset`、`type`、`name`、`directory`を設定してください。Utatane専用のインストール定義は不要です。`refresh`、同梱シェル・バルーンなどの対応項目と制約は[テキストファイル互換表](../Reference/UKADOC-Text-File-Compatibility.md#installtxt)で確認してください。

問題報告にはデバッグ画面のログと一緒に、Utataneのバージョン、macOS、CPU（Apple Silicon / Intel）、ゴースト・SHIORI・SAORIの名前とバージョン、新規インストールか取り込みか、再現手順と期待／実際の結果を残してください。

## 配布前チェックリスト

- SSPとUtataneの両方が対象なら、それぞれで新規インストールできること。
- 起動・終了、ランダムトーク、マウス反応、選択肢が動くこと。
- 再読み込みとアプリ再起動後も保存した状態が保たれること。
- ファイル名の大文字小文字と文字コードが正しいこと。
- Windows専用機能に代替動作があるか、利用できないことを説明していること。
- Apple Silicon・Intelの両方が対象なら、macOSモジュールも両CPUに対応していること。
- 更新URLを使う場合は、インストール済みの環境からも更新できること。
- READMEに、確認したUtataneのバージョン、動く範囲、既知の制約を記載していること。

完全互換を確認できていない場合は「Utatane対応」とだけ書くより、確認済みの操作と動かない機能を具体的に記載してください。相談時は再配布できないゴースト本体をリポジトリへ追加せず、最小の再現データとログを添えてください。
