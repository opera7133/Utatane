# Windows SHIORI・SAORI 互換ホスト

Wine なしで、明示的に許可した x86・x64 Windows DLL を別プロセスで実行する。Swift が PE の解析、Windows API の一部、仮想ファイル、アプリとの通信を担当する。C から [Unicorn 2.1.4](https://github.com/unicorn-engine/unicorn/tree/2.1.4) を呼び出し、DLL の CPU 命令をエミュレートする。DLL 名やゴースト名による登録は不要。DLL が要求する Windows API と、栞から SAORI を呼び出す経路によって対応範囲が変わる。

ヘルパーは利用者の権限で動作し、OSのサンドボックスによる隔離はありません。仮想ファイルなどの制限はエミュレーション内に限られるため、出所と内容を信頼できるDLLだけを許可してください。

許可リストのJSONは、ゴーストの配布物や同期フォルダの外にある、利用者本人だけが書き込める場所に保管してください。

## アプリで使う

配布アプリには両CPU向けのホストを同梱。ゴーストの起動時に「Windows版を許可して使う」を選ぶと、場所・SHA-256・用途を記録する。設定の「SHIORI」で次回以降の許可を取り消せる。

ホストの実行ファイルはUnicornと静的にリンクし、GPL v2の条件で配布する。ライセンス、依存元のアーカイブ、ホストのソースとビルドスクリプトはアプリの `Contents/Resources/WindowsDLLHost` に収録する。ビルド時のJIT権限はホストに限定する。

## 開発用にホストを差し替える

以下の設定はアプリ内の許可とは別に扱う。

Xcode と CMake を用意し、リポジトリのルートで次を実行する。ホストはアプリとは別に、手元の Mac の CPU 向けにビルドする。実行時はこのファイルと macOS のシステムライブラリで動く。

```sh
mise run build-native-dll-host
export UTATANE_WINDOWS_DLL_NATIVE_HOST="$PWD/.generated-hosts/utatane-windows-dll-host"
```

ビルドは Unicorn のソースを取得して SHA-256 を照合し、x86 系のエミュレーターだけを静的にリンクする。取得済みの同じアーカイブを使う場合は `UNICORN_SOURCE_ARCHIVE` に絶対パスを指定する。Unicorn のライセンスは [COPYING](https://github.com/unicorn-engine/unicorn/blob/2.1.4/COPYING) を参照。

0.2.25 の Python 版から移行するときは、起動設定の `UTATANE_WINDOWS_DLL_PYTHON` または `UTATANE_WINDOWS_SAORI_PYTHON` を新しいホストの絶対パス指定に置き換える。DLL の許可リストと SHIORI の保存データはそのまま利用できる。ホスト自体には信頼できる場所でビルドした実行ファイルを指定する。

信頼する DLL の実パス（シンボリックリンク解決後の絶対パス）と小文字の SHA-256 を、配布物と分けた JSON に登録する。値は `shasum -a 256 /path/to/module.dll` で確認できる。栞と SAORI 用に別々のファイルを使い、試す側だけ指定できる。

macOS の一時フォルダでは `/private/tmp` が `/tmp` として扱われることがある。許可リストのキーは次のコマンドでアプリと同じ表記を確認できる。

```sh
swift -e 'import Foundation; print(URL(filePath: CommandLine.arguments[1]).resolvingSymlinksInPath().path)' /path/to/module.dll
```

```json
{
  "/path/to/ghost/master/haine.dll": "649aa59980327c35e671a9dd19e28b04cda41b1e8525dccd7f0963c2f4d53c1a"
}
```

```sh
UTATANE_WINDOWS_DLL_NATIVE_HOST="$PWD/.generated-hosts/utatane-windows-dll-host" \
UTATANE_WINDOWS_SHIORI_APPROVALS=/path/to/shiori.json \
UTATANE_WINDOWS_SAORI_APPROVALS=/path/to/saori.json \
  /path/to/Utatane.app/Contents/MacOS/Utatane
```

- SHIORI は `ghost/master` 内の宣言先 DLL が対象。利用者によるネイティブ栞の指定、設定済みの Wine 優先指定、作者による macOS 版の指定が先に適用される。その後、許可した DLL が辞書による栞推定より優先される。
- SAORI は美坂など共通 SAORI レジストリを使う栞が対象。macOS 用の候補が優先される。開発用パレットの通常 SAORI 診断で `Windows DLL (emulated)`、未対応 API、ハッシュの不一致を確認できる。
- DLL の更新時は新しい内容を確認し、JSON を更新してからゴーストを再読み込みする。実行時にヘルパーがイメージの SHA-256 を照合する。

## 対応範囲

`loadu` または `load`、`request`、`unload` を扱う。静的 TLS、ヒープ、時刻、文字コード変換、乱数、単一スレッド向け同期処理、仮想ファイル操作は一部の API に対応。独自の依存 DLL、UPX 圧縮、CLR、通信、独自の Windows 画面、外部プロセスは対象外。

### Windows 栞からの SAORI 呼び出し

許可した栞のフォルダ以下にある同じビット数の SAORI を、別の仮想マシンに読み込む。栞のプロセス内にあるため、SAORI のエラーで栞も停止する場合がある。アプリが送るファイル名と SHA-256 の組を最大8件まで登録し、同時に開けるのは2件。起動確認では既知の SAORI、ssu.dll や saori フォルダ内の DLL などを候補にする。ゲストから指定されたパスは照合キーに使い、実ファイルは登録時の相対パスで開いて内容を再検証する。

[LoadLibraryW](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryw)、[GetProcAddress](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-getprocaddress)、[FreeLibrary](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-freelibrary) の一部を使う動的ロードが対象。名前で参照した `loadu`、`load`、`request`、`unload` を仲介する。ゲスト間のデータは[DLL共通仕様](https://ssp.shillest.net/ukadoc/manual/spec_dll.html)に沿って各メモリ空間へコピーし、SAORI には独立した仮想ルートを渡す。再帰ロード、静的リンク、独自関数やコールバックは対象外。

`LoadLibraryExA/W` はフラグ0のほか、仮想ルートからの絶対パスに限り `LOAD_WITH_ALTERED_SEARCH_PATH` を受け付ける。解決先は登録済みのDLLとホスト内のAPIに限る。`--diagnostics` を指定した同梱ホストでは、`saori/` 内の未登録DLLのロードが拒否されると、通常の応答フレームの前に一度だけ長さ欄の予約値 `0xFFFFFFFE` を送る。栞には読み込み失敗が返る。任意の場所のDLL探索や、栞自身が処理したエラーは通知の対象外になることがある。

`UTATANE_EMULATED_AOSORA_MASTER` と `UTATANE_EMULATED_SAORI_TEST_DLL` を両方指定すると、蒼空デモの一時コピーに文字数を取得するイベントを加え、SSUの許可・未許可・ファイル変更の3条件を検証する。

### Windows API と実行範囲

PE32・PE32+ のインポート表では、名前と関数番号の両方を読み取る。対応するライブラリのうち、関数番号で参照する API と Winsock（`ws2_32.dll`）の API は呼び出し時に未対応として停止する。これにより通信機能を持つ栞でも、通信を使わないイベントを試せる。

動的な関数検索は、ホスト内に実装があるライブラリと関数名の組み合わせに限定する。拡張子を省いたライブラリ名、単一スレッドでの SRW ロックの排他取得と解放に対応。32ビット栞では一部のランタイムが電文のヘッダーを読み取れないため、`IsProcessorFeaturePresent` で SSE2 を利用不可と返す。64ビット栞は従来どおり利用可能と返す。

蒼空（Aosora）のデモゴーストでは、`shiori,aosora.dll` で指定された DLL を許可リストに登録すると、`libaosora.dylib` がない環境でも同梱の栞を試せる。`shiori.macos` がある場合は上記の優先順位が適用される。

フォント一覧など、多数の Reference を受け取る通知に備え、[HeapAlloc](https://learn.microsoft.com/en-us/windows/win32/api/heapapi/nf-heapapi-heapalloc) の領域を16バイト単位で管理する。[VirtualAlloc](https://learn.microsoft.com/en-us/windows/win32/api/memoryapi/nf-memoryapi-virtualalloc) はページ単位で確保する。仮想ヒープ全体で64 MiB、同時に65,536個まで。

[VirtualQuery](https://learn.microsoft.com/en-us/windows/win32/api/memoryapi/nf-memoryapi-virtualquery) はゲストのメモリ配置を返す。予約と分割コミットに対応する範囲は仮想ヒープ内。ファイル API は [CreateFileA](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilea) など一部の ANSI 版でも CP932 を使う。ホストの起動待ちは8秒、要求・保存は各5秒が上限。要求の開始時と API 呼び出し中にプロセスの最大常駐メモリを確認し、512 MiB を超えた場合は停止する。これは定期的な検査であり、OS によるメモリ割当制限とは異なる。

### 仮想ファイルと信頼範囲

SHIORI では DLL と同じフォルダ以下にある通常ファイルを起動時に読み取り専用で取り込む。栞がこれらを辞書や実行可能なスクリプトとして扱う場合がある。SHA-256 の照合対象は DLL 本体に限られるため、配布物全体を確認し、許可リストや個人情報は別の場所に保管する。辞書の更新は栞の再起動で反映される。

- 入力はファイルごとに 8 MiB、合計 32 MiB、フォルダを含めて最大 4,096 項目。ドットで始まる名前、シンボリックリンク、複数のハードリンクを持つファイル、拡張子が dll・exe・dylib・so のファイル、8 MiB を超えるファイルは対象外。
- Windows 側では仮想ルート以下の相対パスと仮想絶対パスを扱う。大文字と小文字を同一視し、最大 32 階層。親への移動、別ドライブ、ネットワークパスは対象外。ファイル検索は A 系と W 系 API の単一フォルダ内で `*` と `?` に対応。
- 書き込み先はメモリ上の仮想領域。配布ファイルは読み取り専用。仮想ファイルは最大 64 個、各 1 MiB、合計 4 MiB、作成するディレクトリは 128 個まで。SAORI は配布ファイルの取り込み対象外で、仮想領域はセッション内だけで有効。
- SHIORI の正常終了時に作成したディレクトリと仮想ファイル（`.log` を除く）をゴーストの State 配下に原子的に保存する。アプリの許可では同じ実パスの更新後も再許可で以前の保存を引き継ぐ。開発用 JSON では実パスと SHA-256 ごとに分ける。既存形式から移行する場合は旧ファイルを保持する。保存時には読み込み時点の内容と照合し、前回分を .bak に保存する。保存用 JSON は Base64 変換後 1 MiB まで。従来の単一階層のデータも読み込める。

## 再現テスト

`mise run check` では PE 解析と仮想ファイルを合成データで検査する。`mise run build-native-dll-host` ではさらに合成 DLL の実行、文字コード変換、ハッシュ照合、プロセス間通信を確認する。

上記の `UTATANE_WINDOWS_DLL_NATIVE_HOST` を設定し、下表の環境変数を追加して `swift test --package-path packages --filter WindowsEmulated` を実行する。実物のバイナリと辞書は環境変数で渡し、テスト中は一時コピーを使う。

| 検証対象 | 追加する環境変数 | 確認項目 |
| --- | --- | --- |
| [蒼空（Aosora）](https://github.com/kanadelab/aosora-shiori) のデモゴースト | `UTATANE_EMULATED_AOSORA_MASTER` にデモの ghost/master | 既知の2種類の DLL のいずれかとスクリプトだけを一時コピーし、改名した DLL でフォント1,600件の通知、起動、メニュー、ランダムトーク、終了、再起動後の喋り間隔を確認 |
| えも？（emo-gs.nar） | `UTATANE_EMULATED_EMO_MASTER` に展開した ghost/master | 別名の DLL で Lua 辞書を読み込み、初回起動、起動、ダブルクリック、終了、再起動後の保存内容を確認 |
| [Haine v1.5.3](https://github.com/apxxxxxxe/Haine/releases/tag/v1.5.3) | `UTATANE_EMULATED_SHIORI_TEST_DLL` に配布版の haine.dll | 改名した独自栞の version、OnFirstBoot、OnBoot、ダブルクリック、終了、保存と再起動 |
| [偽・補完さくら 021214](https://web.archive.org/web/20021218083242id_/http://s-hikage.hp.infoseek.co.jp/data/N_HokanSakura021214.nar) | `UTATANE_KAWARI_TEST_MASTER` に展開した ghost/master、`UTATANE_KAWARI_TEST_MODULE` に libkawari.dylib、`UTATANE_NATIVE_SHIORI_HOST` にネイティブホスト | 辞書から華和梨を識別し、既存のネイティブ版で起動・ダブルクリック・終了。付属 shiori.dll は UPX 圧縮で直接実行の対象外 |
| [SSU の固定版](https://github.com/kanadelab/aosora-shiori/blob/8ca1d6c7a2f5532344766f87468d6b5df6f41504/ssp/data/compatmodules/ssu.dll) | `UTATANE_EMULATED_SAORI_TEST_DLL` に ssu.dll、`UTATANE_EMULATED_SAORI_TEST_MISAKA` に libmisaka.dylib | 改名した SAORI の日本語文字数・置換、再ロード、同名別パスと変更後のハッシュ拒否 |

Haine.nar の SHA-256 は `1d3dfc305411539b226196376466db1114db27609c0658d17d293bfab7e74b2f`、補完さくらの NAR は `503ef79a4132c171974055c4860cde43051138fcafc21af0aaea1a7152f7675b`。PE と TLS は [Microsoft の仕様](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format)、文字コード変換は [MultiByteToWideChar](https://learn.microsoft.com/en-us/windows/win32/api/stringapiset/nf-stringapiset-multibytetowidechar)、DLL の呼び出し規約は [UKADOC](https://ukatech.shillest.net/ukadoc-spec/spec_dll.html) を参照した。

動的な関数検索は [LoadLibraryExW](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryexw) と [GetProcAddress](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-getprocaddress)、同期と CPU 機能は [SRW Locks](https://learn.microsoft.com/en-us/windows/win32/sync/slim-reader-writer--srw--locks) と [IsProcessorFeaturePresent](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-isprocessorfeaturepresent) を参照した。

ファイルと時刻の実装は Microsoft の [CreateFileW](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilew)、[FindFirstFileExW](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-findfirstfileexw)、[FileTimeToSystemTime](https://learn.microsoft.com/en-us/windows/win32/api/timezoneapi/nf-timezoneapi-filetimetosystemtime) を参照した。タイムゾーン指定はシステムの現地時刻または固定オフセットを扱う。浮動小数点の初期化は [Microsoft の呼び出し規約](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention) を参照した。
