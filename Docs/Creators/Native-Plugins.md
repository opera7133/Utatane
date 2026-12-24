# ネイティブプラグイン

SSP向けプラグインの構成はそのまま使えます。Utataneでは`Plugins/<plugin>/descript.txt`の`filename`と、同じフォルダにあるSHIORI設定から実行方式を選びます。Windows用DLLをmacOSへ直接ロードすることはありません。

## SSPとの差分（先にここだけ）

| 項目 | Utataneでの扱い |
| --- | --- |
| YAYA、AKARI、里々、華和梨、MISAKA、KAGARI製プラグイン | 通常は対応する同梱または導入済みのdylibで実行します |
| macOS版の併記 | SSP向けの`filename`を残し、Utatane向けに`filename.macos`を追加できます（Utatane独自項目） |
| 独自プラグイン | macOS用dylibとして、通常の伺かモジュールと同じexport名で接続します（下記ABI） |
| Windows DLLプラグイン | 対応するPLUGIN/2.0のDLLは「プラグイン」メニューで許可すると同梱ホストで実行できます。一部はWine経由でも利用できます |
| プラグイン素材のパス | 画像・音声は発信元プラグインのフォルダ基準。相対パスとシンボリックリンクで基準フォルダの外へは出られません |

```text
filename,plugin.dll
filename.macos,libplugin.dylib
```

空でない`filename.macos`は辞書からのSHIORI自動判定より優先されます。指定ファイルがない・読み込めない場合も`filename`へ黙って戻らないため、配布前にmacOS版の同梱を確認してください。

## macOS dylib ABI

選択された`filename`または`filename.macos`が`.dylib`、`.so`、`.bundle`の場合は、一般的な伺かモジュールと同じexport名を探します。既存のオープンソースプラグインは、Windows固有処理とメモリ受け渡し部分だけを移植し、イベント処理を保ったままmacOS用`cdylib`としてビルドできます。

```c
#include <stdint.h>

int32_t loadu(void *plugin_directory, int32_t directory_length); /* または load */
int32_t unload(void);
void *request(void *request_message, int32_t *message_length);
```

- `loadu`ではUTF-8、`load`ではプラグインの`charset`を前提にします。UtataneはmacOSモジュールとのやり取りをUTF-8で行うため`loadu`を推奨します。
- 入力バッファの所有権は呼び出し時にモジュールへ移ります。`request`が返すバッファはUtataneがコピー後にmacOSの`free`で解放します。長さにNULは含めません。
- KAGARI製プラグインをmacOS用モジュールで実行する場合は、インスタンス単位の専用ABIを使います（`filename.macos,libkagari.dylib`指定時も同じ）。保存先はKAGARIの辞書が指定する場所で、本体の`State/Plugins`へ自動移動はしません。
- AKARI製プラグインにはModulesの灯（AKARI）2.003-r5以降が必要です。r4以前の外部モジュール入口はPLUGIN/2.0を受け付けません。

## PLUGIN電文と配送

要求は`PLUGIN/2.0`です。SSPと異なる点・押さえる点だけ挙げます。

- `Language`は`Japanese`などの英語表記の言語名を送ります。ホストからの通知では`Sender`を省略し、ゴーストからの呼び出しではそのゴーストの名前を送ります。
- `version`の成功応答に有効な`Charset`があれば、次の要求ヘッダへ反映します。macOSのネイティブABIで受け渡すバイト列はUTF-8です。
- 応答の`Target`は起動中のゴースト名・キャラクター名などに照合し、`__SYSTEM_ALL_GHOST__`なら全ゴーストへ配送します。省略時または一致しない場合は、呼び出し元、なければメインなどの起動中ゴーストを一つ選びます。
- `Event`に対してゴーストが返したスクリプトを優先し、無応答ならプラグインの`Script`を使います。`EventOption: notify`ではゴーストへNOTIFYし、その返答は再生しません。`ScriptOption`はプラグインの`Script`だけに適用します。
- `descript.txt`の`otherghosttalk,true|before|after`で会話通知を購読できます（`true`は再生後）。同じプラグイン自身が返したスクリプトは、そのプラグインへ再通知しません。`othersurfacechange,true`ではサーフェス変更を通知します。
- プラグイン由来の`inputbox`・`passwordinput`・`textareabox`は、入力・キャンセル・時間切れを発信元プラグインへ返します。入力候補は`inputbox.autocomplete`を発信元へ問い合わせます。プラグイン再読み込み時はその入力欄を閉じ、古い応答・選択肢を破棄します。
- 割り込み時のすべてのイベントをプラグインへ中継する機能は未対応です。

プラグイン自身の画像・音声は発信元プラグインのフォルダを基準に読み込みます。他のプラグインの画像フォルダは一律に許可しません。ゴーストが返したEvent応答はゴースト側の素材を使います。

## Windows DLLプラグイン

[PLUGIN/2.0](https://github.com/ukatech/ukadoc-spec/blob/main/spec/plugin.md)の`request`を公開するWindows版DLLの一部は、Wineなしで同梱ホストから使えます。「プラグイン」メニューで対象を選び、「Windows版を許可して使う」を押します。確認画面ではプラグイン名、用途（PLUGIN）、ファイルの場所を確認してください。許可するとプラグイン一覧を再読み込みし、選んだプラグインに`OnMenuExec`を送ります。

- プラグインに`filename.macos`がある場合は、その指定先が対象です。選択先がDLLなら、許可したWindows版が辞書から推定したmacOS用モジュールに優先します。
- 許可はDLLの場所・SHA-256・用途ごとに記録します。SHIORIやSAORIの許可とは独立しています。取り消しは設定の「SHIORI」→「Windows版DLLの実行許可」から行い、次の読み込みから反映されます。
- 同梱ホストは利用者の権限で動き、OSのサンドボックスによる隔離はありません。DLLと同じフォルダ以下から取り込む辞書やスクリプトもハッシュ照合の対象です。変更後は「プラグイン」メニューから再び許可してください。配布物全体を信頼できる場合だけ許可してください。
- 起動時の`version`応答で文字コードを設定し、以後のGET・NOTIFYを同じプロセスに送ります。DLLフォルダの配布ファイルは読み取り専用です。仮想フォルダで作成した保存データは、正常終了時に`State/Plugins`以下へプラグインごとに記録します。macOS版やWineとは別の保存先です。
- 32ビット版KAGARIなどが同じフォルダの`lua54.dll`を静的にインポートする場合は、プラグイン本体とLuaランタイム、同じフォルダ以下で見つかった対応するLua拡張DLLをまとめて許可します。拡張DLLの追加・削除や内容の変更があれば、再び許可が必要です。LuaSocketの接続はオフライン扱いで、タイマー処理はゴーストとのやり取りに合わせて進むため、常時通信やバックグラウンドでの並列処理を必要とする機能には制約があります。
- PLUGIN/1.0専用DLL、その他の独自の依存DLL、外部EXE、COM、Windowsの画面、通信やプラグインDLLからのSAORI直接読み込みが必要な処理は同梱ホストの対象外です。

汎用のWindows DLLとして認識されたプラグインでは、Wineと`utatane-dll-host.exe`を使う経路もあります。場所は`UTATANE_WINE_EXECUTABLE`、`UTATANE_WINE_PREFIX`、`UTATANE_WINDOWS_DLL_HOST`で指定できます。Wineの初回設定が完了するまで起動に時間がかかることがあります。

## BalloonSelector（macOS移植版）

[導入手順](https://github.com/opera7133/utatane-modules/blob/main/docs/balloonselector.md)に沿ってNARを生成します。Utatane 0.2.16以降とmacOS版YAYAが必要です。Modulesからのプラグイン自動導入にはまだ対応していません。

macOS版YAYAをModulesから導入し、生成したNARをUtataneへインストールしてください。右クリックメニューのプラグインから実行すると、バルーンのプレビュー付き一覧を開きます。原版の3×3配置の代わりに1ページ9件の一列リストで表示します。プラグインIDと、選択・キャンセル時にゴーストへ送るイベントは原版と同じです。

- 初期化時とメニューを開く前に、`installedballoonname`・`balloonpathlist`・`pluginpathlist`をNOTIFYします。
- プラグイン由来のスクリプトでは`get,property`の結果をそのプラグインへ返します。`currentghost.balloon.scope(N).validwidth`／`validheight`は現在のバルーン書式の文字領域を返します。
- 選択肢・アンカーには発信元プラグインを保持します。最初の選択時はゴーストとプラグインへ同じイベントを送り、プラグインの応答を優先して再生します。
- `ScriptOption: notranslate`はデフォルトスクリプトの翻訳を省き、`nobreak`は再生待ち行列へ入れます。
- 画像の絶対パスはゴーストの素材フォルダと、アプリが指定したバルーン格納先だけを読み込みます。シンボリックリンクで格納先の外へ出る画像は読み込みません。

## SAORI BASICの音声タグ取得

Modulesの[proxy_ex移植版](https://github.com/opera7133/utatane-modules/blob/main/docs/proxy-ex.md)は共通SAORI格納先へ導入して使います。ゴーストごとの辞書変更は不要です。`proxy_ex.dll`経由の`mp3tag.exe`要求を同梱のmacOS用ヘルパーで処理し、タイトルや長さを読み取ります。音声を再生して長さを調べることはありません。華和梨では9.1.0-r3以降を使用してください。対応形式はAudioToolbox/AVFoundationに依存します。日本語タグを取得できても、ゴースト自身の画像フォントに字形がない場合は表示できません。
