# ローカル開発ガイド

Utataneの開発へ参加する人や、自分の環境でビルド・改変したい人向けの案内です。

## 必要な環境

- macOS 14以降
- Xcode 26以降
- [mise](https://mise.jdx.dev/)
- CMake（同梱のWindows DLLホスト用。初回はUnicornを取得し、以降はSHA-256を検証してキャッシュを使用。オフラインでは `UNICORN_SOURCE_ARCHIVE` に2.1.4のソースアーカイブを指定）
- [Zig](https://ziglang.org/)（Windows互換ホストのビルド用）
- Python 3、curl（kagari依存ソースの取得・ビルド用。初回はネットワーク接続が必要）

## セットアップ

```sh
git submodule update --init --recursive
mise install
mise run generate
mise run build
```

`Utatane.xcodeproj`は生成物です。直接直しても次の生成で消えます。ターゲットやビルド設定は`project.yml`を変更して、`mise run generate`してください。

kagariとLuaのビルド処理は[utatane-modules](https://github.com/opera7133/utatane-modules)で管理します。Utataneと同じ親フォルダへチェックアウトし、`git submodule update --init --recursive`と`uv sync --locked`を実行してください。別の配置は`UTATANE_MODULES_ROOT`で指定します。Xcodeからuvが見つからない場合は`UTATANE_UV_EXECUTABLE`に絶対パスを指定します。

移植済みのSHIORI・SAORIは[Utatane Modules](https://github.com/opera7133/utatane-modules)でビルド・配布します。アプリのビルドには含めません。

## 検証

```sh
mise run lint
mise run test
mise run build
mise run check
```

`mise run app-test`で、アプリを起動せずにSSTPの振り分け、認証情報の保存先、更新許可と配布設定を検査できます。

`mise run check`には、アプリ層のテストと、公開しているUKADOC対応表の構文名が本番コードから消えていないことを確認する検査も含まれます。新しく対応済みと記載する構文は`Scripts/check-ukadoc-compatibility.py`の一覧にも追加します。

### テストの方針

変更した機能について、通信形式、互換仕様、保存データと、修正した不具合を中心にテストします。パーサーや再生処理など複数のモジュールにまたがる場合は、それぞれが担う処理と、組み合わせたときの結果を確認してください。

同じ形式の入力は引数付きテストにまとめると、確認対象が分かりやすくなります。

非同期処理の完了待ちには、テスト用の`requireEventually`を使います。一定時間の`Task.sleep`だけで完了を決めつけると、負荷の高いCIで不安定になります。アニメーション時間やタイムアウトそのものを検査する場合だけ、経過時間をテスト条件に含めます。

失敗が不定期に起きる場合は、対象テストを絞って繰り返し、実行タスク、グローバルなAppKit状態、時計や一時ファイルの共有を確認します。修正後は対象テストだけで終わらせず、全テストも実行します。

SwiftPMやClangがキャッシュへ書けないと言い出したら、書ける場所を指定します。

```sh
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/utatane-swift-module-cache \
CLANG_MODULE_CACHE_PATH=/private/tmp/utatane-clang-module-cache \
mise run check
```

## 配布用アーカイブをローカルで作る

ユニバーサルバイナリ（arm64 / x86_64）のビルド、Windows互換ホストおよびMCPサーバーの組み込み、ZIPアーカイブの作成をまとめて実行します。

```sh
mise run package
```

生成物は `dist/Utatane-macOS.zip` に出力されます。

kagariとLuaのビルド・配布検証はUtatane Modules側で行います。

## コード構成

```text
apps/Utatane/              SwiftUIアプリ、状態管理、設定・カレンダー・音声UI、各モジュールの組み合わせ
packages/Package.swift     Swift Package「UtataneKit」のProduct・Target・依存定義
packages/core/             共有データ型、ゴーストイベント、プロパティ、ログ保存
packages/runtime/          ゴーストセッション、人格エンジン、会話カタログ、変数保存
packages/ghost-kit/        ゴースト設定とdescript.txtの読み込み
packages/content/          NAR、ZIP、SSPコンテンツの取り込み
packages/sakura-script/    SakuraScriptの解析と再生モデル
packages/shell/            Shell、surfaces.txt、SERIKOの解析
packages/balloon/          Balloon設定の解析
packages/platform-macos/   サーフェス・バルーン描画、SakuraScript再生、デバッグUI、実行タスク管理
packages/network/          更新、RSS、HEADLINE、SSTP、WebSocket、時刻取得・ネットワーク診断
packages/ai/               プロバイダー非依存のAI人格エンジン
packages/realtime/         Realtime APIのSDP接続要求、会話イベント・トランスクリプト処理
packages/shiori/           SHIORIメッセージ、外部ローダー、FIRST専用実装
packages/makoto/           MAKOTOトランスレータと人格応答への変換処理
packages/plugin/           プラグイン検出、要求・イベント配送、dylib接続
packages/native-saori/     SHIORIから外部SAORIへ接続するレジストリ
packages/shiori/native/    FIRST専用の人格実装
packages/shiori/external/  macOS外部SHIORIとWindows DLLホストへの接続
packages/mcp-server/       Utatane操作用のstdio MCPサーバー
```

`packages/`は[Package.swift](../../packages/Package.swift)を持つ単一のSwift Packageです。機能ごとのディレクトリをTargetとして登録し、依存方向と公開Productをこのファイルで管理します。パーサーや本体処理は各モジュールへ置き、SwiftUIアプリ固有の処理は`apps/Utatane`、再利用するmacOS表示・再生処理は`platform-macos`へ分けます。SHIORIの共通電文、FIRST専用実装、外部モジュール接続は`packages/shiori`内で管理します。

周辺のビルド・調査用コードは次の場所にあります。

```text
Scripts/                   生成、検証、互換ホスト、リリース用スクリプト
tools/windows-dll-host/    Wine用Windows DLLホストのソース
tools/windows-dll-emulator/  SwiftとCによる同梱Windows DLLホスト
tools/materia-shiori-host/ FIRST解析用ホストのソース
Localizations/             文字列カタログの生成元JSON
Internal-Docs/             調査記録、TODO、実装上の補足
```

## コンテンツの静的検査

ゴーストのディレクトリを指定すると、必須ファイル、Shellの既定surfaceとelement画像、SHIORIの判定、辞書内の未対応SakuraScriptを確認できます。アプリではコンテンツエクスプローラでゴーストを選び、「互換性を検査」から同じ診断を表示できます。

```bash
swift run --package-path packages utatane-validate "/path/to/ghost"
swift run --package-path packages utatane-validate --json "/path/to/ghost"
```

エラーがある場合は終了コード1、警告だけなら0を返します。辞書言語の正規表現やパスを誤検出しないよう、SakuraScript検査は一般的なscope／surface命令を含む行に限定します。静的検査なので、辞書の実行時分岐、外部SHIORI／SAORI、実際の描画までは保証しません。

開発用パレットには、SHIORI Requestの手動送信・ログからの再送、表示中ログのコピー・保存、時計イベントと予定通知を確認する仮想時刻があります。仮想時刻は指定した瞬間から実時間と同じ速さで進み、無効にするとシステム時刻へ戻ります。

開発用パレットの「内蔵SAORI」には、関数の単体テストと、実際のホストから呼ばれた内蔵SAORIのメタデータ記録があります。応答や制限は[内蔵SAORIと互換モジュールの仕様](../Creators/Internal-SAORI.md#日時計算と開発用の確認)を参照してください。「更新チェックのみ」と仮想時刻は既存の開発ツールから使えます。仮想時刻が変更するのは時計イベント・予定通知で、SHIORI自身の時計やinternal_timeのnowはOSの時刻のままです。

実ゴーストの辞書を通す検証は、ローカル導入済みのゴーストと、改修版のYAYA 5/6・里々・華和梨のuniversal dylibを指定して実行します。元ファイルを変更せず、一時コピーへ検証用イベントを追加します。配布素材はテスト用データとしてリポジトリへ追加しません。

```sh
UTATANE_REAL_SAORI_GHOST_ROOT="$PWD/Content/Local/Ghosts" \
UTATANE_INTERNAL_SAORI_TEST_ROOT=/path/to/rebuilt/libraries \
swift test --package-path packages --filter RealGhostInternalSaori
```

ライブラリの名前はlibyaya.dylib・libyaya-6.dylib・libsatori.dylib・libkawari.dylibです。テストはarm64とx86_64を実行するため、Apple SiliconではRosettaも必要です。実際の画面操作は、改修版の本体とModulesを組み合わせて別途確認してください。パレットで日時変換の応答を確認し、実ゴーストの会話・切替・再読み込みと、仮想時刻で時計イベントを進めた後の表示を確認します。仮想時刻は確認後に「実時間に戻す」で解除してください。

## 同梱コンテンツとローカル検証データ

再配布条件を確認済みの同梱コンテンツは`Content/Bundled`で管理します。riaの会話、シェル、専用バルーンを変更するときはこちらだけを編集してください。

```text
Content/Bundled/Ghosts/ria/
Content/Bundled/Balloons/ria/
```

Debugビルドは`Bundled`を優先し、次のgit管理外ディレクトリを重ねて読みます。こちらは手元だけで使うゴースト置き場です。

```text
Content/Local/Ghosts/
Content/Local/Balloons/
Content/Local/Headline/
Content/Local/Plugins/
Content/Local/Skins/        カレンダースキン
```

同梱対象でない実ゴーストや配布素材はコミットしないでください。利用条件を確認して、手元だけで使います。SHIORIとSAORIの実行方式は、[SHIORI・SAORIの対応範囲](../Support/Native-SHIORI.md)で説明しています。

ゴースト・SHIORI・SAORIの制作者がUtatane対応を確認する手順は、[制作者向けUtatane対応ガイド](../Creators/Content-Authoring.md)を参照してください。

firstのネイティブ解析テストは、実物をFixtureへコピーせず環境変数で指定します。未指定なら実物依存試験は明示的なスキップになり、成功した実物試験には数えません。指定したファイルがない場合は失敗します。DLLなしで可能な計算・入力検証は別の単体試験で実行します。

```sh
UTATANE_FIRST_DLL="$HOME/Library/Application Support/Utatane/Ghosts/first/ghost/master/first.dll" \
swift test --package-path packages --filter UtataneFirstNativeTests
```

任意素材の検証では、終了コードだけでなく、選択した試験が実際に実行され、素材不足によるスキップがないことも確認してください。Swift Testingの末尾の総件数にはスキップも含まれるため、実行・スキップを分けて記録します。実プラグインの検証スクリプトは、スキップが含まれた場合も失敗にします。ヘッドライン試験は`UTATANE_HEADLINE_FIXTURE`、nijigenerate試験は`UTATANE_NIJIGENERATE_PUPPET`または`UTATANE_NICXLIVE_SMOKE_PUPPET`を指定すると実行対象になります。Wine・ホスト・ライブラリなど必要な依存が欠けていれば失敗します。

## MCPサーバー

配布版では`Utatane.app/Contents/Helpers/utatane-mcp`をMCPクライアントのstdioサーバーとして登録できます。先にUtataneを起動してください。

```sh
swift build --package-path packages -c release --product utatane-mcp
```

利用できるツールは`get_active_ghost_list`・`get_expression_table`・`SakuraScript`に加え、`get_status`・`get_log`・`raise_event`・`reload`・`dump_surface`・`dump_balloon`です。`ghost_id`を省略すると現在のゴーストを対象にします。`raise_event`はイベント名とReference配列、`reload`はghost／shell／balloon／shiori／makotoを指定できます。画像の出力先は対象ゴースト配下に限り、相対パスは`ghost/master`を基準にします。状態取得やログ取得の引数はMCPクライアントが取得する各ツールのスキーマを参照してください。

## macOS 13への移行見積もり

2026年12月の静的調査では、アプリの project.yml、packages/Package.swift と配布モジュールの minimumOS は macOS 14 が基準です。条件を下げるには本体とモジュール双方の検証が必要です。

| 調査対象 | 代替案と作業の目安 |
| --- | --- |
| ObservationとSwiftUI | @Observable・@Bindable を使う画面の状態管理、ContentUnavailableView の代替表示、onChange の新しい形式を個別確認。アプリ側で3〜6人日 |
| 配布モジュール | Swift、C++、外部ランタイムの最低OS、依存ライブラリ、パッケージ検証の条件を確認。初回の試験ビルドで2〜4人日 |
| 実機 | macOS 13での起動、権限、設定、シェル操作、音声、追加モジュールの回帰確認は別途。IntelとApple Silicon双方が必要 |

2026年12月19日の apps/Utatane/Sources と packages/platform-macos/Sources の検索では、`@Observable` が2件、`@Bindable` が1件、`ContentUnavailableView` が12件、`.onChange(of:` が33件でした。最後の集計には旧形式も含まれます。検索結果は候補であり、ビルドエラー数とは異なります。見積もりは移行可否を判断するための概算です。現在の配布要件はmacOS 14以降です。
