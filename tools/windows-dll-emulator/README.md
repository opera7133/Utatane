# Windows SHIORI・SAORI・PLUGIN 互換ホスト

Wine なしで、明示的に許可した x86・x64 Windows DLL を別プロセスで実行する。Swift が PE の解析、Windows API の一部、仮想ファイル、アプリとの通信を担当する。C から [Unicorn 2.1.4](https://github.com/unicorn-engine/unicorn/tree/2.1.4) を呼び出し、DLL の CPU 命令をエミュレートする。DLL 名やゴースト名による登録は不要。DLL が要求する Windows API と、栞から SAORI を呼び出す経路によって対応範囲が変わる。

ヘルパーは利用者の権限で動作し、OSのサンドボックスによる隔離はありません。仮想ファイルなどの制限はエミュレーション内に限られるため、出所と内容を信頼できるDLLだけを許可してください。

許可リストのJSONは、ゴーストの配布物や同期フォルダの外にある、利用者本人だけが書き込める場所に保管してください。

## アプリで使う

配布アプリには両CPU向けのホストを同梱。ゴーストの起動時に「Windows版を許可して使う」を選ぶと、場所・SHA-256・用途を記録する。設定の「SHIORI」で次回以降の許可を取り消せる。

ホストの実行ファイルはUnicornと静的にリンクし、GPL v2の条件で配布する。ライセンス、Unicornのソース、ホストのソースとビルドスクリプトはアプリの `Contents/Resources/WindowsDLLHost` に収録する。ビルド時のJIT権限はホストに限定する。

## 開発用にホストを差し替える

以下の設定はアプリ内の許可とは別に扱う。

Xcode と CMake を用意し、リポジトリのルートで次を実行する。ホストはアプリとは別に、手元の Mac の CPU 向けにビルドする。実行時はこのファイルと macOS のシステムライブラリで動く。

```sh
mise run build-native-dll-host
export UTATANE_WINDOWS_DLL_NATIVE_HOST="$PWD/.generated-hosts/utatane-windows-dll-host"
```

ビルドは Unicorn のソースを取得して SHA-256 を照合し、x86 系のエミュレーターだけを静的にリンクする。上流のアーカイブから事前ビルド済みのテスト実行ファイル `tests/regress/x86_vex` だけを除き、対応する `x86_vex.c` を含むソース一式をビルドと配布に使う。オフラインでは `UNICORN_SOURCE_ARCHIVE` に上流のアーカイブまたはアプリ内の `unicorn-2.1.4.tar.gz` の絶対パスを指定する。Unicorn のライセンスは [COPYING](https://github.com/unicorn-engine/unicorn/blob/2.1.4/COPYING) を参照。

信頼する DLL の実パス（シンボリックリンク解決後の絶対パス）と小文字の SHA-256 を、配布物と分けた JSON に登録する。値は `shasum -a 256 /path/to/module.dll` で確認できる。栞・SAORI・プラグインの用途ごとに別々のファイルを使い、試す側だけ指定できる。

macOS の一時フォルダでは `/private/tmp` が `/tmp` として扱われることがある。許可リストのキーは次のコマンドでアプリと同じ表記を確認できる。

```sh
swift -e 'import Foundation; print(URL(filePath: CommandLine.arguments[1]).resolvingSymlinksInPath().path)' /path/to/module.dll
```

```json
{
  "/path/to/ghost/master/module.dll": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
}
```

```sh
UTATANE_WINDOWS_DLL_NATIVE_HOST="$PWD/.generated-hosts/utatane-windows-dll-host" \
UTATANE_WINDOWS_SHIORI_APPROVALS=/path/to/shiori.json \
UTATANE_WINDOWS_SAORI_APPROVALS=/path/to/saori.json \
UTATANE_WINDOWS_PLUGIN_APPROVALS=/path/to/plugin.json \
  /path/to/Utatane.app/Contents/MacOS/Utatane
```

- SHIORI は `ghost/master` 内の宣言先 DLL が対象。利用者によるネイティブ栞の指定、設定済みの Wine 優先指定、作者による macOS 版の指定が先に適用される。その後、許可した DLL が辞書による栞推定より優先される。
- SAORI は美坂など共通 SAORI レジストリを使う栞が対象。macOS 用の候補が優先される。開発用パレットの通常 SAORI 診断で `Windows DLL (emulated)`、未対応 API、ハッシュの不一致を確認できる。
- PLUGIN はプラグインの宣言先 DLL が対象。プラグインメニューから個別に許可する。[PLUGIN/2.0](https://github.com/ukatech/ukadoc-spec/blob/main/spec/plugin.md) の電文を扱い、SHIORI 用の SAORI 許可とは独立したプロセスで実行する。
- DLL の更新時は新しい内容を確認し、JSON を更新してからゴーストを再読み込みする。実行時にヘルパーがイメージの SHA-256 を照合する。

## 対応範囲

`loadu` または `load`、`request`、`unload` を扱う。静的 TLS、ヒープ、時刻、文字コード変換、乱数、単一スレッド向け同期処理、仮想ファイル操作は一部の API に対応。未対応の依存 DLL、UPX 圧縮、CLR、通信、独自の Windows 画面、外部プロセスは対象外。

DLLには仮想フォルダ内の実際のファイル名を渡す。ファイル名に合わせて設定や辞書を選ぶ栞も同じ経路で扱える。PE32では `msvcrt.dll`・`vcruntime140.dll`・Universal CRT の静的インポートのうち、[初期化関数の呼び出し](https://learn.microsoft.com/en-us/cpp/c-runtime-library/reference/initterm-initterm-e)、メモリ操作、Cロケールの文字列処理、[ファイル入出力](https://learn.microsoft.com/en-us/cpp/c-runtime-library/reference/fopen-wfopen)の一部に対応する。入出力先はWin32 APIと共通の仮想ファイル。未実装の関数を呼ぶとライブラリ名と関数名を返して停止する。

### Windows 栞からの SAORI 呼び出し

許可した栞のフォルダ以下にある同じビット数の SAORI を、別の仮想マシンに読み込む。栞のプロセス内にあるため、SAORI のエラーで栞も停止する場合がある。アプリが送るファイル名と SHA-256 の組を最大8件まで登録し、同時に開けるのは2件。起動確認では既知の SAORI、栞のフォルダ直下や `saori/` 内で `request` を公開する DLL を候補にする。ゲストから指定されたパスは照合キーに使い、実ファイルは登録時の相対パスで開いて内容を再検証する。

[LoadLibraryW](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryw)、[GetProcAddress](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-getprocaddress)、[FreeLibrary](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-freelibrary) の一部を使う動的ロードが対象。名前で参照した `loadu`、`load`、`request`、`unload` を仲介する。ゲスト間のデータは[DLL共通仕様](https://ssp.shillest.net/ukadoc/manual/spec_dll.html)に沿って各メモリ空間へコピーし、SAORI には独立した仮想ルートを渡す。再帰ロード、静的リンク、独自関数やコールバックは対象外。

`LoadLibraryExA/W` はフラグ0のほか、仮想ルートからの絶対パスに限り `LOAD_WITH_ALTERED_SEARCH_PATH` を受け付ける。解決先は登録済みのDLLとホスト内のAPIに限る。`--diagnostics` を指定した同梱ホストでは、栞のフォルダ直下にある未登録DLLや `saori/` 内の未登録DLLのロードが拒否されると、通常の応答フレームの前に一度だけ長さ欄の予約値 `0xFFFFFFFE` を送る。栞には読み込み失敗が返る。任意の場所のDLL探索や、栞自身が処理したエラーは通知の対象外になることがある。

### Windows API と実行範囲

PE32・PE32+ のインポート表では、名前と関数番号の両方を読み取る。対応するライブラリのうち、関数番号で参照する API と Winsock（`ws2_32.dll`）の API は呼び出し時に未対応として停止する。これにより通信機能を持つ栞でも、通信を使わないイベントを試せる。

動的な関数検索は、ホスト内に実装があるライブラリと関数名の組み合わせに限定する。拡張子を省いたライブラリ名、単一スレッドでの SRW ロックの排他取得と解放に対応。32ビット栞では一部のランタイムが電文のヘッダーを読み取れないため、`IsProcessorFeaturePresent` で SSE2 を利用不可と返す。64ビット栞は利用可能と返す。

フォント一覧など、多数の Reference を受け取る通知に備え、[HeapAlloc](https://learn.microsoft.com/en-us/windows/win32/api/heapapi/nf-heapapi-heapalloc) の領域を16バイト単位で管理する。[VirtualAlloc](https://learn.microsoft.com/en-us/windows/win32/api/memoryapi/nf-memoryapi-virtualalloc) はページ単位で確保する。仮想ヒープ全体で64 MiB、同時に65,536個まで。

[VirtualQuery](https://learn.microsoft.com/en-us/windows/win32/api/memoryapi/nf-memoryapi-virtualquery) はゲストのメモリ配置を返す。予約と分割コミットに対応する範囲は仮想ヒープ内。ファイル API は [CreateFileA](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilea) など一部の ANSI 版でも CP932 を使う。ホストの起動待ちは辞書を読み込む栞で18秒、単独のSAORIで8秒、要求・保存は各5秒が上限。要求の開始時と API 呼び出し中にプロセスの最大常駐メモリを確認し、512 MiB を超えた場合は停止する。これは定期的な検査であり、OS によるメモリ割当制限とは異なる。

### 仮想ファイルと信頼範囲

SHIORI と PLUGIN では DLL と同じフォルダ以下にある通常ファイルを起動時に読み取り専用で取り込む。栞がこれらを辞書や実行可能なスクリプトとして扱う場合がある。アプリでの許可は、取り込むファイルごとの相対パスと SHA-256 も記録する。ホストは `--content-sha256` で受け取った一覧のダイジェストを読み込み済みの内容と照合してから実行する。会話中の書き込みは別の State 領域に保存する。開発用の許可 JSON は DLL 単体の照合に限られる。

- 入力はファイルごとに 8 MiB、合計 32 MiB、フォルダを含めて最大 4,096 項目。ドットで始まる名前、シンボリックリンク、複数のハードリンクを持つファイル、拡張子が dll・exe・dylib・so のファイル、8 MiB を超えるファイルは対象外。
- Windows 側では仮想ルート以下の相対パスと仮想絶対パスを扱う。大文字と小文字を同一視し、最大 32 階層。親への移動、別ドライブ、ネットワークパスは対象外。ファイル検索は A 系と W 系 API の単一フォルダ内で `*` と `?` に対応。
- 書き込み先はメモリ上の仮想領域。配布ファイルは読み取り専用。仮想ファイルは最大 64 個、各 1 MiB、合計 4 MiB、作成するディレクトリは 128 個まで。SAORI は配布ファイルの取り込み対象外で、仮想領域はセッション内だけで有効。
- SHIORI の正常終了時に作成したディレクトリと仮想ファイル（`.log` を除く）をゴーストの State 配下に原子的に保存する。アプリの許可では同じ実パスの更新後も再許可で以前の保存を引き継ぐ。開発用 JSON では実パスと SHA-256 ごとに分ける。保存時には読み込み時点の内容と照合し、前回分を .bak に保存する。保存用 JSON は Base64 変換後 1 MiB まで。

### Lua 5.4

アプリで許可した x86 SHIORI・PLUGIN の静的インポートに `lua54.dll` がある場合、同じフォルダの x86 版を一緒に照合する。ホストはそれぞれの SHA-256 を検証し、同じ仮想アドレス空間に配置して名前付きの関数を解決する。開発用の単体 DLL 許可 JSON は依存 DLL の許可と別扱い。

[Lua の C モジュール](https://www.lua.org/manual/5.4/manual.html#pdf-package.searchers)は同じフォルダ以下の x86 DLL が対象。`lua54.dll` をインポートし、`luaopen_*` を公開するものを最大16件まで許可画面に表示する。候補のファイルサイズと展開後のイメージは各4 MiBまで。拡張候補を探す際の DLL 読み込みは合計32 MiBまで。許可した拡張を [Lua が読み込む時](https://www.lua.org/source/5.4/loadlib.c.html)に、ホストが相対パスと SHA-256 を再確認してから配置する。初期化は読み込み時、解放はセッション終了時。Lua のファイル存在確認には空の読み取り用ハンドルを返し、実行ファイルの内容は仮想ファイルの対象外。

LuaSocket はオフライン扱い。名前解決と接続には失敗を返す。拡張 DLL からの `_beginthreadex` はセッションあたり最大4件。ホスト呼び出しの合間に、同じ実行期限内で順番に処理する。条件変数とタイマー待機は一部対応。常時実行や厳密な並列処理、静的 TLS 付きの Lua ランタイム本体、C++ 例外、終了時の CRT コールバックは対象外。

## テスト

`mise run check` では PE 解析と仮想ファイルを合成データで検査する。`mise run build-native-dll-host` ではさらに合成 DLL の実行、文字コード変換、ハッシュ照合、プロセス間通信を確認する。

実DLLの任意テストは、上記の `UTATANE_WINDOWS_DLL_NATIVE_HOST` と、`UTATANE_EMULATED_YAYA5_DLL`、`UTATANE_EMULATED_YAYA6_DLL`、`UTATANE_EMULATED_SATORI_DLL`、`UTATANE_EMULATED_KAWARI_DLL` のうち検証したいDLLの絶対パスを設定して `swift test --package-path packages --filter WindowsEmulatedShioriTests` を実行する。指定したDLLを一時フォルダにコピーし、合成辞書とテスト専用の許可情報で起動・会話・終了・再起動を確認する。

KAGARI の任意テストでは、`UTATANE_WINDOWS_DLL_NATIVE_HOST` と `UTATANE_EMULATED_KAGARI_DLL` にホストと32ビット版栞の絶対パスを指定する。栞と同じフォルダの `lua54.dll` も一時コピーし、合成辞書で Lua モジュールの読み込み、応答、終了、保存データの再読み込みを確認する。

実辞書のテストを追加する場合は、`UTATANE_EMULATED_KAGARI_MASTER` に信頼できる `ghost/master` の絶対パスを指定する。テスト用の一時コピーで付属の栞、Lua、検出した拡張 DLL を許可する。起動・ダブルクリック・終了に応答し、`kagari_save.lua` を保存する辞書が対象。

PLUGIN/2.0 の任意テストでは `UTATANE_WINDOWS_DLL_NATIVE_HOST` と `UTATANE_EMULATED_PLUGIN_DIRECTORY` にホストと信頼するプラグインのディレクトリをそれぞれ指定し、`swift test --package-path packages --filter WindowsEmulatedPluginTests` を実行する。`version` でバージョン情報、`OnMenuExec` で Script または Event が返るプラグインを一時コピーして使う。保存先は `State/Plugins` 以下に相当するテスト用フォルダ。

## 参照仕様

PE と TLS は [Microsoft の仕様](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format)、文字コード変換は [MultiByteToWideChar](https://learn.microsoft.com/en-us/windows/win32/api/stringapiset/nf-stringapiset-multibytetowidechar)、DLL の呼び出し規約は [UKADOC](https://ukatech.shillest.net/ukadoc-spec/spec_dll.html) を参照した。

動的な関数検索は [LoadLibraryExW](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryexw) と [GetProcAddress](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-getprocaddress)、同期と CPU 機能は [SRW Locks](https://learn.microsoft.com/en-us/windows/win32/sync/slim-reader-writer--srw--locks) と [IsProcessorFeaturePresent](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-isprocessorfeaturepresent) を参照した。

ファイルと時刻の実装は Microsoft の [CreateFileW](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilew)、[FindFirstFileExW](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-findfirstfileexw)、[FileTimeToSystemTime](https://learn.microsoft.com/en-us/windows/win32/api/timezoneapi/nf-timezoneapi-filetimetosystemtime) を参照した。タイムゾーン指定はシステムの現地時刻または固定オフセットを扱う。浮動小数点の初期化は [Microsoft の呼び出し規約](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention) を参照した。
