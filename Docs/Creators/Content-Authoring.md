# Utatane対応ガイド（ゴースト・SHIORI・SAORI制作者向け）

Utataneで動くコンテンツを新しく作る場合と、SSPなどで動いている既存コンテンツを対応させる場合の手順をまとめます。Utatane専用形式へ作り直す必要はありません。まず一般的な伺かのディレクトリ構成と電文を保ち、macOSで実行できない部分だけを切り分けてください。

Utataneは開発中で、SSPの全機能を再現しているわけではありません。対応の有無は[互換性の確認](../Support/Compatibility.md)、[Native SHIORI / SAORI](../Support/Native-SHIORI.md)、[UKADOC互換表](../Reference/UKADOC-Text-File-Compatibility.md)から確認できます。

## 作るものに合わせて進める

| 作るもの | 新規に作る場合 | SSP向けの既存資産がある場合 |
| --- | --- | --- |
| ゴースト | カタログから導入できるYAYA、里々、華和梨、美坂などを使うと、Windows DLLを同梱したままでも辞書をmacOS上で実行できます | 構成を変えずにNARまたはSSPフォルダから取り込み、導入したSHIORIで動く範囲を先に確認します |
| SHIORI | 辞書型の既知SHIORIを使うか、標準SHIORI ABIのmacOS用dylib、またはSHIOLINK外部プロセスとして作ります | Windows固有コードを分離してmacOS用dylibを追加します。未移植DLLは設定済みWineでの互換確認に限られます |
| SAORI | カタログの対応SAORIを使うか、標準SAORI ABIのmacOS用dylibとして作ります | SHIORIから送るSAORI/1.0電文を維持し、Windows API部分だけをmacOS向けに移植します |

「Windows版を残しつつUtataneにも対応する」なら、OSごとに配布物を完全分離する前に、同じ辞書・設定を両方で使えるか試すのが近道です。Utataneは、代表的なWindows DLL名と辞書構成を見て導入済みのmacOS用dylibを選びます。

## ゴーストを新しく作る

最低限、次の形で用意します。実際には使用するSHIORIの辞書やシェル定義も必要です。

```text
example-ghost/
├── descript.txt
├── ghost/
│   └── master/
│       ├── descript.txt
│       ├── 使用するSHIORIの設定・辞書
│       └── SHIORI名.dll（対応dylibが導入済みなら識別用）
└── shell/
    └── master/
        ├── descript.txt
        ├── surfaces.txt
        └── surface0.png
```

`ghost/master/descript.txt`の`shiori`には使用するモジュール名を書きます。省略した場合は従来のベースウェアと同じく`shiori.dll`を探します。古いゴーストとの互換用に`alias.txt`の指定も読みますが、新規作成では`descript.txt`へ明記してください。

最初は次の小さい動作だけを作り、順番に増やすと原因を分けやすくなります。

1. `OnBoot`で短いSakuraScriptを返します。
2. `OnClose`、`OnAITalk`を返します。
3. `OnMouseDoubleClick`と`OnChoiceSelect`を追加します。
4. サーフェス、SERIKO、着せ替えを追加します。
5. SAORI、ネットワーク更新、ゴースト間通信など外部要素を追加します。

SakuraScriptやイベントごとの差は、[SakuraScript互換表](../Reference/UKADOC-SakuraScript-Compatibility.md)と[SHIORIイベント互換表](../Reference/UKADOC-SHIORI-Event-Compatibility.md)で確認してください。

## 既存のSSP向けゴーストを対応させる

最初からUtatane専用の分岐を足さず、元のNARをインストールするか、「SSPフォルダから取り込む」で確認します。次の順で問題を分けます。

1. ゴースト一覧に名前が出るか
2. `OnBoot`の会話とサーフェスが出るか
3. ランダムトーク、クリック、選択肢が動くか
4. 終了と再読み込み後に変数が保たれるか
5. 追加シェル、バルーン、着せ替え、更新が動くか
6. SAORIや外部プログラムを使う機能だけを個別に試します。

起動しない場合は、まず`ghost/master/descript.txt`の`shiori`、ファイル名の大文字小文字、辞書の文字コードを確認します。macOSのファイルシステムでは、配布先によって大文字小文字の違いが問題になることがあります。

Windows DLL、EXE、COM、レジストリ、Windowsのウィンドウハンドルに依存する機能は、そのままでは動きません。問題がある機能ごとに、次の順で検討してください。

1. 同じ機能を持つ対応SAORIへ置き換えます。
2. その機能を使わずに済む代替動作を用意します。
3. 必要ならmacOS版モジュールを追加します。

Wineは利用者側の追加設定が必要です。通常の会話までWineを必須にする前に、内蔵実装で動く範囲を確認してください。

SSPとUtataneで応答を変える必要がある場合でも、まず実際に異なる項目だけに限定してください。OS判定、HWND、プロセス操作などは互換値や未対応値になることがあります。共通のSHIORIイベントとSakuraScriptで済む処理は共通化します。

## 音声のEQとスペクトラム

`\![sound,play/load/option,...]`で、音声ごとのグラフィックEQを指定できます。

```text
\![sound,play,bgm.wav,--eq=0:0:-6:0:0,--eq-preamp=-3,--spectrum=50,--spectrum-bands=5]
\![sound,option,--eq=0:0:3:0:0]
\![sound,option,--eq=,--eq-preamp=0]
```

`--eq=`は低い帯域から順に、5・10・15・31個のゲインをコロンで区切ります。整数・小数を受け付け、各値は±24dBに丸めます。空なら帯域を0dBへ戻します。5・10・15・31個の有限な数値を受け付け、それ以外の指定では現在の設定を保ちます。`--eq-preamp=`は別の全体ゲインで、同じく±24dB、既定は0です。帯域を戻してもpreampは保持されるので、両方戻す場合は上の例のように指定します。

帯域の中心周波数は[UKADOCの固定表](https://github.com/ukatech/ukadoc-spec/blob/0fc56cb0551a56e6da2f1ec3f27864b0f91076b0/list/sakura-script/sound/notes_sound_spectrum.md)に合わせています。中心で指定のゲインになるよう隣接帯域の重なりを補正します。Utataneではナイキスト周波数の90%以上にあるEQ帯域は無効です。全帯域0dBでは入力波形をそのまま使います。

再生中の変更は約10msかけて移ります。EQ設定はその音声だけに適用し、停止・終了後に再生し直すと既定値へ戻ります。一時停止中の変更やシークでは待機状態を保持します。

`OnSoundSpectrum`の解析位置はEQ・preamp・volumeの処理後、左右balanceの処理前です。再生経路が実際に処理した波形を使います。同じゴーストでも複数の音声を同時に再生できます。EQの設定とスペクトラム解析は音声ファイルごとに独立しています。

音声のオプション全体は[UKADOCの正本](https://github.com/ukatech/ukadoc-spec/blob/0fc56cb0551a56e6da2f1ec3f27864b0f91076b0/list/sakura-script/sound/notes_sound.md)を参照してください。CD再生や動画ウィンドウなどの制限は[対応表](../Reference/UKADOC-SakuraScript-Compatibility.md)にあります。

## SHIORIを対応させる

### 既知の辞書型SHIORI

YAYA / AYA、里々、華和梨、美坂などは、ゴーストに同梱されたdylib、共通導入版の順に探します。既存ゴーストはWindows用DLLを識別名として残したまま動かせる場合があります。対応する辞書形式、制約、実験的機能は[Native SHIORI / SAORI](../Support/Native-SHIORI.md)を参照してください。

新規ゴーストでは、SSPでも同じ辞書を使える既知SHIORIを選ぶと一つの配布物にまとめやすくなります。ただし、内蔵実装が元のSHIORIの全機能を再現しているとは限りません。使う関数や構文は実際に両方で確認してください。

### 独自SHIORI

自分でSHIORIを開発する場合は、[SHIORI開発者向け対応ガイド](SHIORI-Development.md)を参照してください。新規開発と既存Windows版の移植、macOS用モジュールの関数の型・バッファの所有権、SHIOLINKの通信手順、配布前の確認を説明しています。

macOS用モジュールは`ghost/master`へ配置します。両OS向けに配布する場合は、`descript.txt`に`shiori,example.dll`と`shiori.macos,libexample.dylib`を併記してロード先を分けられます。Windows環境しか持っていない場合のmacOSビルド手順と、言語ごとの接続方法も専用ガイドにあります。

## SAORIを対応させる

まず[対応SAORIの一覧](../Support/Native-SHIORI.md#共通saoriブリッジ)に同じ機能がないか確認します。対応SHIORIがSAORI構文から呼び出す場合、`mciaudior.dll`などの既知名は導入済みのdylibへ接続されます。

独自SAORIは標準SAORI/1.0の電文と、SHIORIと同じ`loadu`（または`load`）、`request`、`unload`を持つmacOS用モジュールとして移植します。既存版と要求・応答の意味を揃え、ファイル、音声、クリップボードなどOS依存部分だけを差し替えると、呼び出す辞書を共通化できます。

注意点は次の通りです。

- モジュールと相対パスは`ghost/master`内へ置きます。
- macOS版はUTF-8の`loadu`を優先します。
- `Result`、`Value`、`ArgumentN`など、元のSAORIが返すヘッダーをテストします。
- 外部EXE、COM、独自ウィンドウ、Windows HWNDを前提にしません。
- 失敗や未対応操作は、空の成功応答ではなく呼び出し側が判別できる応答にします。

Windows版とmacOS版でファイル名を変える場合は、利用するSHIORI側でOSに応じてロード先を選ぶ必要があります。Utataneが任意のWindows SAORI名からmacOS版を自動推測するわけではありません。

## Utataneでの確認方法

配布前の確認には、NARを使う方法と展開済みフォルダを使う方法があります。CLIとNAR検査サイトは、stored・deflate・LZMA圧縮のZIP/NARを扱います。アーカイブ50MB、展開合計200MB、1ファイル64MB、テキスト1ファイル8MBなどの制限があり、LZMA辞書は64MBまでです。

- macOS環境がない場合や、まず構成だけ確認したい場合: [Utatane NAR検査](https://utatane-validate.wmsci.com/)へNARをアップロードします。SHIORIの判定、Utataneでの対応状況、基本的な構成上の問題を確認できます。
- 利用者と同じ条件: NARをUtataneへドラッグ＆ドロップして新規インストールします。
- 既存環境から確認: Utataneの「SSPフォルダから取り込む」を使います。
- 繰り返し編集: UtataneのコンテンツフォルダをFinderで開き、対象を編集して「現在のゴーストを再読み込み」します。
- Utatane本体のDebugビルドで確認: `Content/Local/Ghosts/`へ置く（配布条件のある実物はコミットしない）

NARには一般的な`install.txt`を入れ、少なくとも`charset`、`type`、`name`、`directory`を設定します。Utatane専用のインストール定義は必要ありません。`refresh`、同梱シェル・バルーンなど対応済み項目と制約は[テキストファイル互換表](../Reference/UKADOC-Text-File-Compatibility.md#installtxt)で確認してください。

問題が起きたらデバッグ画面のログをコピーし、次を一緒に残してください。

- UtataneのバージョンとmacOS、CPU（Apple Silicon / Intel）
- ゴースト、SHIORI、SAORIの名前とバージョン
- 新規インストールか、既存環境からの取り込みか
- 再現に必要な操作と、期待した結果、実際の結果
- SHIORI要求・応答、モジュールの読み込み失敗、文字コード変換失敗が分かるログ

状態ファイルが影響する問題は、新規インストール時と継続利用時を分けて確認します。Utataneの内蔵実装は、元のゴーストを不用意に変更しないため、可変状態をApplication Support側へ分離して保存するものがあります。

## 配布前チェックリスト

配布するNARが完成したら、次を確認してください。

- SSPとUtataneの両方が対象なら、それぞれで新規インストールできること。
- 起動・終了、ランダムトーク、マウス反応、選択肢が動くこと。
- 再読み込みとアプリ再起動後も、保存した状態が保たれること。
- ファイル名の大文字小文字と文字コードが正しいこと。
- Windows専用機能に代替動作があるか、利用できないことを説明していること。
- Apple Silicon・Intelの両方が対象なら、macOSモジュールも両CPUに対応していること。
- 更新URLを使う場合は、インストール済みの環境からも更新できること。
- READMEに、確認したUtataneのバージョン、動く範囲、既知の制約を記載していること。

完全互換を確認できていない場合は、「Utatane対応」とだけ書くより、確認済みの操作と動かない機能を具体的に記載してください。問題報告や対応追加の相談では、再配布できないゴースト本体をリポジトリへ追加せず、最小の再現データとログを添えると調査しやすくなります。

Web上のNAR検査は静的な構成確認です。実際の表示、会話、SakuraScript、SERIKO、SAORIや外部プログラムの動作を保証するものではないため、配布前にはUtatane本体でも確認してください。


## 祝日の通知（0.2.18以降）

起動時、今日が表に載っている祝日なら`OnNotifyUserInfo`の直後に`OnNotifyHolidayInfo`をNOTIFYします。
Reference0は祝日名、1は`2026,01,01`形式の日付、2は国コードです。戻り値は表示しません。
開発用パレットの仮想日付で再現できます。日付が変わっただけでは再通知しません。

日本の1955〜2027年の表を同梱します。出典は[内閣府「国民の祝日について」](https://www8.cao.go.jp/chosei/shukujitsu/gaiyou.html)です。
未掲載の年は推測せず、アプリ更新または独自の表で対応します。
データ更新時は`Scripts/update-holidays-jp.py`を実行し、収録年と出典説明の取得日を確認してください。

独自の表はコンテンツフォルダの`calendar/holidays-JP.txt`等に置きます。
macOSの地域の2文字国コードを使い、国別の表がない場合は`holidays.txt`を使います。
国別の同梱表があれば既定表には切り替わりません。独自の国別表は同梱表より優先され、
その日に記載がなくても同梱表で穴埋めしません。
UTF-8の`YYYY-MM-DD,祝日名`または`YYYY/M/D,祝日名`を1行ずつ記載します。
`#`で始まる行と空行は無視します。国別でない既定表を使った場合、Reference2は空です。

## 必要な共通モジュールを明示する（0.2.18以降）

DLLを同梱しないSAORIなど、ファイルの存在から判定できない依存は、`ghost/master/utatane-modules.json`へ宣言できます。Utatane独自の補助ファイルで、既存のSHIORI・SAORI登録を置き換えるものではありません。

```json
{
  "schemaVersion": 1,
  "modules": [
    { "id": "httpc", "kind": "saori" },
    { "id": "clipcopy", "kind": "saori" }
  ]
}
```

`id`はModulesカタログのID、`kind`は`shiori`または`saori`です。共通導入が必要なものだけを指定してください。同じIDは重複できず、最大128件、ファイルは64KBまでです。プラグインの依存宣言には対応しません。形式が不正な場合は起動前に修正を案内します。ファイルを追加しても、他のベースウェア向けの辞書を変更する必要はありません。

「SHIORI読み込み診断」では不足モジュール、導入候補の有無、手動導入や対応CPU・OSの問題、設定済みWineの有無を確認できます。「再診断」で署名付きカタログを取得し直します。取得できなかった場合は未確認として表示します。通常SAORIの診断に古いSHIORIを使っている場合も、必要な版を案内します。引数・結果本文はこの診断へ記録しません。
