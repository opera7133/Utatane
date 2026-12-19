# Windows SHIORI・SAORI 試験ホスト

Wine なしで、明示的に許可した x86・x64 Windows DLL を別プロセスで実行する。CPU 命令には Unicorn、PE の解析には pefile を使う。DLL 名やゴースト名による登録は不要。DLL が要求する Windows API と、栞から SAORI を呼び出す経路によって対応範囲が変わる。

ヘルパーは利用者の権限で動作し、OSのサンドボックスによる隔離はありません。仮想ファイルなどの制限はエミュレーション内に限られるため、出所と内容を信頼できるDLLだけを許可してください。

許可リストのJSONは、ゴーストの配布物や同期フォルダの外にある、利用者本人だけが書き込める場所に保管してください。

## ローカルセットアップ

アプリにはヘルパーの Python ソースが入る。Python 3.10 以降で仮想環境を作り、固定した依存を入れる。UnicornにはApple Silicon用とIntel用の2つのwheelのSHA-256を指定し、pefileには共通のwheelのSHA-256を指定している。

```sh
python3 -m venv "$HOME/.venvs/utatane-windows-dll"
"$HOME/.venvs/utatane-windows-dll"/bin/python -m pip install \
  --require-hashes --only-binary=:all: -r tools/windows-saori-host/requirements.txt
```

信頼する DLL の実パス（シンボリックリンク解決後の絶対パス）と小文字の SHA-256 を、配布物と分けた JSON に登録する。値は `shasum -a 256 /path/to/module.dll` で確認できる。栞と SAORI 用に別々のファイルを使い、試す側だけ指定できる。

```json
{
  "/path/to/ghost/master/haine.dll": "649aa59980327c35e671a9dd19e28b04cda41b1e8525dccd7f0963c2f4d53c1a"
}
```

```sh
UTATANE_WINDOWS_DLL_PYTHON="$HOME/.venvs/utatane-windows-dll"/bin/python \
UTATANE_WINDOWS_SHIORI_APPROVALS=/path/to/shiori.json \
UTATANE_WINDOWS_SAORI_APPROVALS=/path/to/saori.json \
  /path/to/Utatane.app/Contents/MacOS/Utatane
```

- SHIORI は `ghost/master` 内の宣言先 DLL が対象。利用者によるネイティブ栞の指定、設定済みの Wine 優先指定、作者による macOS 版の指定が先に適用される。その後、許可した DLL が辞書による栞推定より優先される。
- SAORI は美坂など共通 SAORI レジストリを使う栞が対象。macOS 用の候補が優先される。開発用パレットの通常 SAORI 診断で `Windows DLL (emulated)`、未対応 API、ハッシュの不一致を確認できる。旧設定 `UTATANE_WINDOWS_SAORI_PYTHON` も利用できる。
- DLL の更新時は新しい内容を確認し、JSON を更新してからゴーストを再読み込みする。実行時にヘルパーがイメージの SHA-256 を照合する。

## 対応範囲

`loadu` または `load`、`request`、`unload` を扱う。静的 TLS、ヒープ、時刻、文字コード変換、乱数、単一スレッド向け同期処理、仮想ファイル操作は一部の API に対応。独自の依存 DLL、UPX 圧縮、CLR、通信、独自の Windows 画面、外部プロセス、実ディレクトリからの辞書読み込みは対象外。Windows 栞が内部で直接ロードする SAORI と、従来の別プロセス型の栞内部の SAORI には別の接続が必要。実験段階のため信頼できる DLL で試す。

ファイル操作はメモリ内の単一階層に限定する。アプリは SHIORI の正常終了時に `.log` を除く仮想ファイルをまとめてゴーストの State 配下に原子的に保存する。保存先のキーは DLL の実パスと SHA-256 から計算する。移動・更新後は別の保存先になる。上限は仮想ファイル 64 個、各 1 MiB、合計 4 MiB、保存用 JSON は Base64 変換後 1 MiB。SAORI のファイルはセッション内のみ。

## 再現テスト

`swift test --package-path packages --filter WindowsEmulated` を実行する。実物のバイナリと辞書は環境変数で渡し、テスト中は一時コピーを使う。

| 検証対象 | 追加する環境変数 | 確認項目 |
| --- | --- | --- |
| [Haine v1.5.3](https://github.com/apxxxxxxe/Haine/releases/tag/v1.5.3) | `UTATANE_EMULATED_SHIORI_TEST_DLL` に配布版の haine.dll、`UTATANE_WINDOWS_DLL_PYTHON` に仮想環境の Python | 改名した独自栞の version、OnFirstBoot、OnBoot、ダブルクリック、終了、保存と再起動 |
| [偽・補完さくら 021214](https://web.archive.org/web/20021218083242id_/http://s-hikage.hp.infoseek.co.jp/data/N_HokanSakura021214.nar) | `UTATANE_KAWARI_TEST_MASTER` に展開した ghost/master、`UTATANE_KAWARI_TEST_MODULE` に libkawari.dylib、`UTATANE_NATIVE_SHIORI_HOST` にネイティブホスト | 辞書から華和梨を識別し、既存のネイティブ版で起動・ダブルクリック・終了。付属 shiori.dll は UPX 圧縮で直接実行の対象外 |
| [SSU の固定版](https://github.com/kanadelab/aosora-shiori/blob/8ca1d6c7a2f5532344766f87468d6b5df6f41504/ssp/data/compatmodules/ssu.dll) | `UTATANE_EMULATED_SAORI_TEST_DLL` に ssu.dll、`UTATANE_EMULATED_SAORI_TEST_MISAKA` に libmisaka.dylib、`UTATANE_WINDOWS_DLL_PYTHON` に仮想環境の Python | 改名した SAORI の日本語文字数・置換、再ロード、同名別パスと変更後のハッシュ拒否 |

Haine.nar の SHA-256 は `1d3dfc305411539b226196376466db1114db27609c0658d17d293bfab7e74b2f`、補完さくらの NAR は `503ef79a4132c171974055c4860cde43051138fcafc21af0aaea1a7152f7675b`。PE と TLS は [Microsoft の仕様](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format)、DLL の呼び出し規約は [UKADOC](https://ukatech.shillest.net/ukadoc-spec/spec_dll.html) を参照した。
