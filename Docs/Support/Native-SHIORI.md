# SHIORI・SAORIの利用

SHIORIはゴーストの会話や反応を処理するエンジン、SAORIは音声・ファイル・外部サービスなどの機能を追加するモジュールです。このページでは導入、選択、問題が起きたときの診断を説明します。

## 里珠 Proxy と D.N.Proxy の実行環境

里珠は ghost/master/rishu_remote.pl と実行可能なPerlが必要です。読み込み診断で場所を確認し、標準の /usr/bin/perl 以外を使う場合は UTATANE_RISHU_PERL_EXECUTABLE に絶対パスを指定してアプリを再起動してください。フォルダ名もShift_JISの範囲で選びます。ファイル確認後は実際に起動して、追加のPerlモジュールが必要かを確認します。

D.N.Proxyは[.NET 10 の macOS 版](https://dotnet.microsoft.com/download/dotnet/10.0)を使います。Apple SiliconではArm64、Intelではx64を選ぶと、標準のCPU構成で利用できます。端末の dotnet --list-runtimes と、読み込み診断に表示された実行ファイルの場所を照合してください。

## SHIORIの選択

### 共通導入版と同梱版

初回起動時にYAYAと里々の共通導入版をカタログから取得します。既に導入済みなら再取得せず、カタログへ接続できなくても起動できます。共通導入版の更新後、起動中のゴーストには再読み込みが必要です。カタログの「導入済み」は共通導入版の状態であり、ゴースト同梱版から切り替わったことを示しません。

ゴーストの`shiori.macos`に指定されたモジュールを優先します。対応する同梱ライブラリの破損や必要な関数の欠落を検出すると、同じSHIORIの共通導入版へ切り替えます。設定の「SHIORI対応状況」でオフにできます。辞書・保存データのエラーでは切り替えません。各SHIORIの配布版は、ゴースト内、共通導入先の順に探します。`ese-shiori.dll`など、対応済みのDLL名が`shiori`にある場合、同じフォルダにdylibを置くだけでUtataneが検出します。

0.2.20以降では真絵の`mae_corpus.txt`、D.N.Proxyの`dnproxy.ini`または`dnproxy.dll.config`も判別します。`shiori.dll`という汎用名でも対応する共通導入版を選べます。D.N.Proxyには別途.NET 10ランタイムが必要で、C#ソースの実行時コンパイルにはSDKが必要です。対応範囲はModulesの案内を確認してください。

D.N.Proxyの.NET不足は「SHIORI読み込み診断」で確認できます。実際に使うdotnetの場所とCPU、.NET 10 runtime、ソース方式でだけ必要なSDKを表示し、「再診断」で確認し直せます。コンパイル済みDLL方式ではSDKは不要です。依存確認が通ってもC#の動作成功を保証するものではありません。詳しい起動段階のエラー表示にはModules 0.1.0-r2以降を使ってください。`UTATANE_DOTNET`を変更した場合は、アプリの起動環境へ反映して再起動してください。

ゴースト内の`shiori.dylib`も探索します。蒼空などの手動導入は、共通導入先の`<名前>/lib/lib<名前>.dylib`または`<名前>/lib<名前>.dylib`を確認するため、`module.json`がなくても実行を止めません。カタログの版・更新判定にはmanifestが必要です。

真絵で「話すネタが思いつかない」という台詞が繰り返される場合は、mae 0.1.0-r3以降へ更新してください。未定義の翻訳・バルーン終了イベントを発話へ置き換える問題を修正しています。ゴースト内に旧版の`libmae.dylib`がある場合はそちらが優先されるので、同梱版も置き換えてから再読み込みしてください。

Windows DLLだけを持つゴーストは、辞書や設定を判別し、対応するモジュールを導入済みなら接続します。設定の「SHIORI対応状況」で判定を確認できます。動かない場合は「情報」→「SHIORI読み込み診断…」と[診断・報告の手順](Troubleshooting.md#診断と報告)を使ってください。

同梱する側の配置・指定方法は[SHIORI開発ガイド](../Creators/SHIORI-Development.md)、各配布物の導入手順は[Utatane Modules](https://github.com/opera7133/utatane-modules)にあります。

通常のmacOS用SHIORIは、ゴースト・プラグインごとに別プロセスで実行します。応答停止や異常終了を検出した場合、実行済みの処理を重複させないため、自動で要求を再送しません。

### YAYA 5と6の切り替え

YAYAは6系を既定で使います。`yaya.dll`・`aya.dll`・`aya5.dll`のバージョン情報に関係なく、YAYA 6を選びます。6系が未導入なら導入を案内し、5系へ自動では切り替えません。`shiori.macos`の明示指定は引き続き優先します。

YAYA 6を初めて読み込む前に、`ghost/master/`直下の`*_variable.cfg`を`Utatane-YAYA-backup/`へコピーします。既存のバックアップは上書きしません。ゴースト独自の保存ファイルは別途バックアップしてください。

5系は互換用として導入できます。診断画面の「共通導入版」で`yaya`を選ぶか、5系の`libyaya.dylib`をファイルから選択できます。制作者による指定には`descript.txt`の`shiori.macos,libyaya.dylib`も利用できます。6系でハッシュや入れ子の変数を保存した後に5系へ戻すと、保存内容が崩れることがあります。Utataneを終了して、切り替え前の`*_variable.cfg`をバックアップから戻してから5系を使ってください。復元するとバックアップ後の進行状況は失われます。

## ゴースト別のSHIORI選択

ゴーストのメニューから「SHIORI読み込み診断…」を開き、対象ゴーストを選びます。「共通導入版」または「ファイルを選ぶ…」でmacOS用ライブラリを選び、必要に応じてSHIORIの種類を指定して「選択を保存」を押します。YAYA 5は`yaya`、YAYA 6は`yaya-6`です。ファイル名を変更したライブラリでは種類も明示できます。

選択はアプリの設定へゴーストの設置先ごとに保存し、次回のSHIORI読み込みから適用します。「SHIORIを再読み込み」で起動中の主ゴースト・呼び出しゴーストへ適用できます。再読み込み時は変数を保存して現在のSHIORIを終了してから新しいSHIORIを起動します。失敗した場合は設定を修正して再読み込みで再試行できます。起動前のゴーストでは次回起動時に適用します。

優先順はアプリの明示指定、ゴーストの`shiori.macos`、既存の自動判定です。自動判定では同梱ライブラリと共通導入版を探索し、環境変数による開発用指定も既存の規則で扱います。アプリの明示指定が消失した場合や、CPUの不一致・起動失敗がある場合は、その指定のエラーを表示します。「自動選択に戻す」でアプリ側の指定を解除できます。ゴーストの`descript.txt`は元の内容を維持します。

YAYA 6の初回起動前には変数のバックアップを作成します。6系で保存した変数を5系へ戻す場合は、Utataneを終了し、切り替え前のバックアップを復元してから5系を起動してください。復元後の進行状況はバックアップ時点になります。


SHIORIごとの実行方式や制約、開発者向けのビルド手順は、[Utatane Modulesの資料](https://github.com/opera7133/utatane-modules/blob/main/docs/native-shiori.md)を参照してください。

## 共通SAORIブリッジ

通常のmacOS用SAORIはdylibです。Windows DLLをそのままmacOSへ読み込むことはありません。

Utataneが提供するSAORIと対応する命令は、[共通SAORIブリッジの一覧](https://github.com/opera7133/utatane-modules/blob/main/docs/native-shiori.md#共通saoriブリッジ)を参照してください。独自の外部SHIORIが読み込むSAORIは、そのSHIORI側で管理します。

### 共通導入できるSAORI

主な共通SAORIと利用できる機能は次のとおりです。不足している場合は、ゴーストの起動時に導入方法を案内します。

| モジュール | 対応内容 | 制限・補足 |
| --- | --- | --- |
| `clipcopy` | 全引数を改行で結合してコピー。文字列中の`\n`も改行へ変換 | macOSのクリップボードを使用 |
| `textcopy` / `textcopy2` | 第1引数をコピー。第2引数が数値で非ゼロなら元の文字列を返す | 第3引数があれば、その区切りをコピー先で改行へ置換 |
| `saori-ip` | `GetLocalIP`・`GetLocalHostname` | `saori_ip.dll`・原作配布名の`ip.dll`に対応。`GetInternetIP`は非対応（501） |
| `httpc` | HTTPの取得・保存・文字列抽出・非同期通知 | 次節に必要な版と制限を記載 |
| `PlayWavSound` | WAVE効果音の再生 | 一部のWindowsシステム音名をmacOSの音へ対応付け。実際の音声出力は手動確認が必要 |
| `totp_saori` | HMAC-SHA1のワンタイムコード | 引数・鍵の形式・桁数等の制限はModulesの資料を参照 |
| `XPath` | XML文書管理・XPathによる取得 | DTD・外部実体は非対応。文書・結果・計算量に上限あり |
| `timebkn` | 通常の日時処理 | `qreki`（旧暦・六曜）は未対応で501を返す |

`saori-ip`のローカルIPは有効な非ループバックIPv4の先頭で、複数NICではWindowsと選択が異なる場合があります。

原版との違い、システム音の対応付け、引数・返却値・制限の詳細は[ModulesのSAORI資料](https://github.com/opera7133/utatane-modules/blob/main/docs/saori.md)を参照してください。原作の全機能との一致を示すものではありません。

### 共有配置と診断に必要なModules

共有配置の名前解決と、SHIORI内部から呼ぶ通常SAORIの診断には、SHIORI側の対応版が必要です。

| SHIORI | 共有配置の名前解決 | 通常SAORIの診断 |
| --- | --- | --- |
| YAYA 5 / 6 | r4以降 | r3以降 |
| 里々 | Mc205-5-r2以降 | Mc205-5-r1以降 |
| 華和梨 | 9.2.0-r2以降 | 9.2.0-r1以降 |
| 忍・灯 | r4以降 | r3以降 |

共通導入版を更新した後は、起動中のゴーストを再読み込みしてください。診断の使い方と対象外の経路は、後述の「通常SAORIの呼び出し記録」を参照してください。

### httpc互換モジュール（0.2.18以降）

`httpc.dll`を使うゴースト・プラグイン向けに、Modulesの`httpc`を共通導入できます。

#### 同期処理

| 引数 | 処理 |
| --- | --- |
| 引数なし | 接続状態の確認 |
| URL | 本文を文字列として取得 |
| URL、保存先 | バイナリのまま保存。相対保存先はSAORIの配置フォルダ基準 |
| URL、開始文字列、終了文字列 | 一致箇所を先頭から最大254件抽出。最初をResult、残りをValue0以降へ返す |

#### 非同期処理

本体0.2.18とhttpc 0.1.0-r4以降では、先頭に`bg`、識別子を付けると非同期で実行します。受付時は空の結果を返し、完了時に呼び出したゴースト・プラグインへ`OnHttpcNotify`を送ります。

| 参照値 | 内容 |
| --- | --- |
| Reference0 | 識別子 |
| Reference1 | `-`（原作readmeの空欄ではなく、原作ソースの実際の通知に合わせる） |
| Reference2 | 同期呼び出しの最初の結果 |
| Reference3以降 | 複数箇所を抽出した場合の残りの結果 |

ゴーストの終了・再読み込み、SAORIのアンロード後には通知しません。通常のUtataneネイティブホスト経由で利用でき、Windows DLLホスト経由は対象外です。

#### HTMLの簡易変換

httpc 0.1.0-r5では、URLの前に`erase_tag`（タグ除去）・`translate_tag`（原作の簡易SakuraScript変換）を文字コード指定と並べられます。両方ある場合は変換が優先です。非同期の`bg`では識別子の後へ置きます。

変換対象は改行・水平線・リンク・画像の代替テキストと一部の文字参照で、完全なHTML解析ではありません。変換結果は原作同様に半角48桁換算・120行を上限に切り詰めます。保存モードはタグ処理せず、元のバイト列を保存します。

#### 制限と必要な版

- ダウンロードは32MB、文字列結果はUTF-8で2MBまで、同時受付はホストごとに64件までです。
- 華和梨は9.1.0-r5以降へ更新してください。古い版では、元のWindows DLLがないとhttpcなどを内蔵機能と誤認する場合があります。

引数・返却値の詳細は[ModulesのSAORI手順](https://github.com/opera7133/utatane-modules/blob/main/docs/saori.md)を参照してください。

## 内蔵SAORI

Utatane 0.2.17以降と次のModulesを組み合わせると、ゴーストへDLLを置かずに内蔵機能を呼べます。以前の本体やModulesにはこの接続がありません。

| SHIORI | 内蔵SAORIの接続に必要な版 |
| --- | --- |
| YAYA 5 | Tc574-11-r2以降 |
| YAYA 6 | Tc607-2-r2以降 |
| 里々 | Mc205-4-r2以降 |
| 華和梨 | 9.1.0-r4以降 |

共通導入版を更新した後は、起動中のゴーストを再読み込みしてください。

### 対応関数

以下はUtatane 0.2.18以降の対応です。0.2.17の`internal_data`はConvertのtext（UTF-8）・hex・base64・base64urlまでです。圧縮・追加形式・文字コード指定、ファイルハッシュ・Compareと`internal_file`は0.2.18で追加しました。


| モジュール| 対応関数 | 制限 |
| --- | --- | --- |
| `internal_system` | `ListModules`、`ListFunctions`、`Describe` | 対応しているモジュール・関数と、その呼び出し方だけを返す |
| `internal_time` | `Format`、`Add`、`Diff` | エポック秒、ISO日時、HTTP IMF-fixdate。local・UTC・±18時間以内のオフセット・macOSのIANAゾーンに対応。Windows名は未対応 |
| `internal_text` | `Normalize` | NFC、NFD、NFKC、NFKD |
| `internal_random` | `Bytes`、`Number`、`UUID` | Bytesは1〜1024バイト、NumberはInt64の閉区間、UUIDはv4/v7 |
| `internal_data` | `Convert`、`Compress`、`Decompress` | text、hex/HEX、base64/base64url、base32、url、bech32。圧縮・展開はgzip/zlib/deflate。brotli/zstdは未対応 |
| `internal_file` | `MediaInfo`。0.2.20以降では`ImageInfo`、`IsImageLoadable`、`IsMediaLoadable`も対応 | 音声・画像・動画の種類とメタデータ、画像寸法、素材の読込可否。取得できる項目はmacOSの対応形式による |
| `internal_crypto` | `Digest`、`HMAC`、`Compare` | Digestはmd5/sha1/sha256/sha384/sha512/crc32/adler32、HMACはsha256/sha384/sha512。ファイル入力はDigestとHMACのみ |
| 追加の `internal_crypto` | Encrypt、Decrypt、DeriveKey、TOTP、GenerateKeyPair、Sign、Verify | AES-128/256-GCM、ChaCha20-Poly1305、PBKDF2、HKDF（extract・expand含む）、Ed25519・ES256。ほかの方式は未対応 |
| `internal_jwt` | Sign、Verify | HS256/384/512、EdDSA（Ed25519）、ES256。Verifyは `--alg=` 必須。expとnbfを確認。発行者・宛先は呼出側で確認 |

[UKADOCの内蔵モジュール仕様](https://github.com/ukatech/ukadoc-spec/tree/main/spec/saori-ex)に沿った部分対応です。追加関数は各引数1 MiBまで。暗号化時は自動生成のnonceを推奨します。明示指定は相互運用向けで、毎回新しい値が必要です。

### 呼び出し方法

引数・返却値の基準は[UKADOCのSAORI over DirectSSTP](https://ssp.shillest.net/ukadoc/manual/spec_saori_ex.html)です。YAYAでは`FUNCTIONEX`または`LOADLIB`／`REQUESTLIB`、里々では`＠SAORI`による登録または`（internal_text、Normalize、NFKC、ｶﾞｲﾄﾞ）`のようなモジュール名の呼び出し、華和梨では`$(callsaori internal_text Normalize NFKC ｶﾞｲﾄﾞ)`を使えます。通常のSAORIでは、引き続きmacOS用モジュールが必要です。

### 関数の呼び方を照会する

`internal_system`の`Describe`へモジュール名と関数名を渡すと、Utataneで使える呼び出し方を返します。名前の大文字小文字は区別しません。未知のモジュールは`unknown module`、そのモジュールにない関数は`unknown function`です。

```text
Argument0: Describe
Argument1: internal_crypto
Argument2: Digest
```

`Result`は正規の関数名、`Value0`は位置引数の最大数、`Value1`は必須数、`Value2`は可変個なら`1`（固定なら`0`）、`Value3`は受け付けるオプション名のカンマ区切りです。`Value4`以降には`Argument1=md5|sha1|...`などの候補が入ります。位置引数の数は関数名の`Argument0`を含みません。形式名（`hex`等）や日時の書式名は候補に含めません。

この例では最大数・必須数とも`2`、固定個、オプションは`data-in,out,charset,async`となり、アルゴリズム候補に`crc32`と`adler32`も入ります。未対応の暗号機能は候補に出しません。`internal_file`はメディア照会機能を備えるサービスでのみ一覧・照会に現れます。

`MediaInfo`・`ImageInfo`はパスと1〜11個のキーを受け取ります。キーの列は最初の`--`で始まるオプションで終わるので、その後ろへキーを追加することはできません。日時`Format`の省略可能な書式を飛ばしてオプションを指定する場合は、空の位置引数を置きます。

契約は[UKADOCのDescribe正本](https://github.com/ukatech/ukadoc-spec/blob/0fc56cb0551a56e6da2f1ec3f27864b0f91076b0/spec/saori-ex/internal_system/internal_system.Describe.md)に基づきます。

### CRC32・Adler32の検査値

`internal_crypto`の`Digest`へ`crc32`または`adler32`を指定できます。結果は上位から4バイトで、既定の`hex`では8文字です。例えば`123456789`のCRC32は`cbf43926`、Adler32は`091e01de`です。空入力はそれぞれ`00000000`、`00000001`になります。

`--out=HEX`・`--out=base64`等の共通出力形式、`--charset=`による文字列のバイト変換、`--data-in=file`による大容量ファイルの逐次処理にも対応します。`--async=`も使えます。チェックサムは暗号用のハッシュではなく、HMACのアルゴリズムとしては使えません。

出力と対応範囲は[UKADOCのDigest正本](https://github.com/ukatech/ukadoc-spec/blob/0fc56cb0551a56e6da2f1ec3f27864b0f91076b0/spec/saori-ex/internal_crypto/internal_crypto.Digest.md)を参照してください。

### 非同期通知

`--async=識別子`をオプションに加えると即座に204を返し、結果を`OnInternalSaoriComplete`／`OnInternalSaoriFailure`へGETで通知します。識別子が`On`で始まる場合は、その名前／末尾に`Failure`を加えた名前を使います。Reference0は識別子、1は結果または失敗理由、2はモジュール名、3は関数名、成功時の4以降はValue0以降です。終了・SHIORI再読み込み後には配送しません。同時処理は2〜4件、保留はセッションあたり64件までです。

### 通信方式と上限

macOSでは、SHIORIの専用ホストと本体を結ぶ非公開の親子プロセス通信を使用します。WindowsのHWND／WM_COPYDATA、外部XPC、Socket／HTTP経由のSAORI実行には対応していません。UTF-8とShift_JIS（CP932）、最大256引数、8MiBの要求・応答を扱います。未対応の方式や不正な引数は400、処理失敗は500を返します。表示できないバイト列や改行はbase64等で渡してください。

### データ変換と圧縮

0.2.18以降では`--charset=`でデータの文字コードを指定できます（要求の`Charset`とは別）。
`--out=HEX`は大文字、`--out=hex`は小文字です。同じオプションを複数指定した場合は最後の値を使います。
Base64は通常形式・URL形式、パディングあり・なしを受け付けます。bech32出力はConvertの`--hrp=`が必要です。

`Compress`は方式とデータを位置引数に取り、既定ではBase64を返します。
`Decompress`は方式と圧縮データを取り、既定ではBase64から文字列へ戻します。
`--data-in=`と`--out=`で入出力形式を変えられます。gzipの連結メンバーを読み、
壊れた入力・途中切れ・余分な末尾をエラーにします。展開後も合計8MBが上限です。

### メディア情報

`internal_file`の`MediaInfo`はパス、その後に取得するキーを1〜11個渡します。
`Result`は`audio`/`video`/`image`、`Value0`以降は指定した順の値です。
キーは`title`、`artist`、`albumartist`、`album`、`genre`、`comment`、`year`、`track`、
`duration`（ミリ秒）、`width`、`height`。取れない値や未知のキーは空になります。
相対パスは呼び出したゴーストの`ghost/master`基準です。開発用パレットの単体テストでは絶対パスを使ってください。
改行はバイト値1、NULは除去して返します。未対応形式は種類と値が空です。
各キーの意味は[UKADOCのMediaInfo仕様](https://github.com/ukatech/ukadoc-spec/blob/main/spec/saori-ex/internal_file/internal_file.MediaInfo.md)を参照してください。画像の幅と高さを取得する場合は、画像専用の `ImageInfo` も利用できます。

0.2.20以降では、SSP 2.9.27で追加された次の3関数にも対応します。関数の有無は`internal_system`の`ListFunctions`で確認できます。

- `ImageInfo`: パスの後に`width`・`height`などのキーを1〜11個渡すと、画像の画素数を指定した順で返します。画像でなければ`Result`と各値は空です。未知のキーも空になります。EXIFの回転は適用しません。
- `IsImageLoadable`: パスだけを渡します。`none`（未対応）、`read`（読み取り）、`embed`（素材として利用）、`write`（素材として利用でき、PNGで書き出せる）のいずれかを返します。Utataneのシェルが扱うPNG・APNG・GIF・WebP・BMP・JPEGと、macOSが読み取れるその他の画像形式を区別します。アニメーション画像に`write`は返しません。
- `IsMediaLoadable`: パスだけを渡します。macOSの対応する音声・動画の拡張子から`read`または`none`を返します。中身の検査や実際の再生成功を保証する判定ではありません。

相対パスは`ghost/master`基準で、`/`と`\`の両方を受け付けます。ファイルがない場合やディレクトリは400です。画像の情報・可否判定は先頭4MiB以内をImageIOで読み、画素全体は展開しません。その範囲で判別できない画像は情報が空、可否が`none`になる場合があります。同期・`--async`の両方に対応します。

返す可否はUtatane自身の能力で、SSPのWindows用コーデック一覧とは異なります。引数と応答の基準は[UKADOC projectのinternal_file仕様](https://github.com/ukatech/ukadoc-spec/tree/main/spec/saori-ex/internal_file)を参照してください。

### 鍵の入力と反復回数

[UKADOCの鍵形式](https://github.com/ukatech/ukadoc-spec/blob/main/spec/saori-ex/internal_crypto/internal_crypto_pkey.md)に従い、SAORIヘッダへPEMを渡すときは改行を空白に置き換えて1行にします。DERのBase64形式も利用できます。

PBKDF2では空のパスワードをエラーにします。[DeriveKeyの仕様](https://github.com/ukatech/ukadoc-spec/blob/main/spec/saori-ex/internal_crypto/internal_crypto.DeriveKey.md)に合わせ、反復回数は1〜10,000,000回、既定は600,000回です。小さな値も互換性のため受け付けます。鍵の用途に合う十分な反復回数とソルトは呼び出し側で選んでください。

### ハッシュと比較

`internal_crypto`のDigest/HMACで`--data-in=file`を指定すると、データ引数をファイルパスとして読みます。
相対パスは呼び出したゴーストの`ghost/master`基準です。ゴーストなしの単体テストでは絶対パスを使ってください。
ファイルは64KBずつ読み、通常のデータ引数の8MB上限は適用しません。大きなファイルには`--async=識別子`を付けてください。
ファイルが存在しない場合は400 `file not found`、読み取りに失敗した場合は500 `file read failed`です。
読み取り中の切り詰め・サイズや更新時刻の変更も失敗として扱います。
非同期処理中にゴーストを終了・SHIORIを再読み込みすると、読み取りを中断して結果を配送しません。
`file`を使えるのはDigest/HMACのデータ入力だけで、鍵の入力やConvert、Compareには使えません。

`Compare`は2つのデータをOSの内容非依存の比較処理で照合し、一致なら`1`、不一致なら`0`を返します。
`--a-in=hex --b-in=hex`などで入力形式を指定できます。例えば16進の署名は、文字の大小に左右されず照合できます。

## 日時計算と開発用の確認

### 日時計算

`internal_time`の`Format`は日時と書式、`Add`は日時・整数の量・単位、`Diff`は日時1・日時2・単位を取ります。`--tz=`は位置引数の後に置きます。Formatの書式を省略してオプションを渡す場合、空の位置引数を置いてください。

```text
Format / 0 / %Y/%m/%d %H:%M (%a) / --tz=+09:00
→ 1970/01/01 09:00 (Thu)
Add / 2024-01-31T12:00Z / 1 / month / --tz=UTC
→ 1709208000
Diff / 2026-12-20T10:00 / 2026-12-24 / day / --tz=UTC
→ 3
```

書式はiso8601・rfc3339・http・epoch・epochmsとUKADOCの%書式です。HTTP入力はIMF-fixdate形式に限ります。秒・分・時間は経過時間、日・週・月・年は指定ゾーンの暦で計算し、月末を丸めます。整数はUTCの西暦1〜9999年、文字列は1601年以降です。存在しない日付や夏時間開始時の存在しない時刻は400です。夏時間終了時の重複時刻はmacOSのCalendarが選ぶ時刻を使います。明確に指定する場合はUTCオフセットを付けてください。名前付きゾーンの過去の規則はmacOSの情報を使うため、Windowsと一致するとは限りません。`now`はOSの現在時刻で、開発用パレットの仮想時刻には連動しません。

### 内蔵SAORIの単体テスト

開発用パレットの「内蔵SAORI」で、モジュールと1行1引数を入力して単体テストできます。空行は空引数です。応答全文と所要時間を画面へ表示しますが、要求や結果本文を自動ログには保存しません。この単体テストは本体を直接呼び、SHIORI接続の検証やゴーストへのイベント送信は行いません。`--async`はghost requiredになります。

### 内蔵SAORIの呼び出し記録

「内蔵SAORIの呼び出しを記録」をオンにすると、その後の呼び出しをInternalSAORIカテゴリへ記録します。同期応答・非同期受付・非同期処理結果について、セッション識別子、モジュール、関数、状態コード、所要時間、応答バイト数を確認できます。引数、結果本文、非同期識別子は記録しません。記録は初期状態でオフです。通常SAORIは別の診断設定を使います。

### 通常SAORIの呼び出し記録

「通常SAORIの呼び出しを記録」をオンにすると、SAORIカテゴリで呼び出し元のフォルダ、選択したモジュールのパス、読み込み／呼び出し／終了の状態、所要時間、応答バイト数を確認できます。通常はmacOS用dylibで、Wineが設定されている場合は本体が呼び出すWindows SAORI DLLも対象です。引数・結果本文は記録せず、初期状態はオフです。

既に起動しているセッションでも、その後の要求から切り替わります。独自SHIORIや、Wine内のWindows SHIORIが直接読み込むDLLの内部呼び出しは対象外です。状態`1`／`0`は読み込み・終了の成功／失敗、呼び出しはSAORI応答コードです。本体管理の外部接続の終了など、実際の状態コードを取得できない場合は`unknown`となります。

### 問題がある場合

呼び出し元のゴースト、選択したモジュール、状態コードを確認し、[トラブル対処](Troubleshooting.md)の手順で報告してください。非同期呼び出しでは、受付時と結果通知時の両方の記録が切り分けに役立ちます。

## メーター・システム情報の表示

カラー合成や画像の切り抜きを使うメーター表示に対応しています。CPU・メモリ使用率と空き物理メモリの概算も取得できます。

暦などのデータを外部サイトから取得する場合、表示にはゴースト側の対応も必要です。華和梨の`textload_charset`で文字コードを指定して読み込む辞書には、華和梨9.2.0以降を使用してください。9.1.0ではこの関数を利用できません。

## Windows版SHIORI・SAORIの試験実行

開発者向けに、一部のWindows DLLをWineなしで別プロセスから呼び出す方法があります。既定では無効です。[試験ホストのセットアップ手順](https://github.com/opera7133/Utatane/blob/main/tools/windows-saori-host/README.md)に従ってPython環境を用意し、信頼できるDLLの実パスとSHA-256を役割ごとに登録してください。移動・更新後は再登録が必要です。

ヘルパーは利用者の権限で動作し、OSのサンドボックスによる隔離はありません。仮想ファイルなどの制限はエミュレーション内に限られるため、出所と内容を信頼できるDLLだけを許可してください。

許可リストのJSONは、ゴーストの配布物や同期フォルダの外にある、利用者本人だけが書き込める場所に保管してください。

対応するWindows APIとファイル操作には制約があります。独自の依存DLL、Windowsの画面、外部通信、実フォルダからの辞書読み込みが必要な場合は、macOS用の互換モジュールやWine経由の利用を検討してください。

## 古いゴーストの判別

NAR検査では、旧形式のフォルダやファイルの組み合わせ、Windows DLLの公開関数名を調べます。通常の構成で読めたゴーストはエクスプローラとSHIORI読み込み診断でも確認できます。旧形式だけで一覧に出ない場合は、元のNARを検査してください。旧形式の特徴があり通常の構成で読めないNARに限り、`install.txt` の欠落も補足情報として表示します。

[旧SHIORI仕様書](https://usada.sakura.vg/contents/shiori.html)のページソースでは、2026年12月19日に取得した版の50〜270行目がHTMLコメントです。shiori10 アンカー直後の「エクスポートすべき関数」（69〜77行目）に getversion、getaistringrandom、getaistringfromtargetword、getdms、getword、getmatchword、getaistate、load、unload が並び、195行目からは1.1の getresponse の説明があります。request のないDLLを調べるときの手がかりです。response、impression、setupnametable はこの一覧では確認できず、旧構成や複数の公開関数を伴う場合の補助情報として扱います。関数名だけでは確定できません。getresponse の長さ引数はCとDelphiの記述に差があり、戻り値の解放責任や呼出順も実物での確認が必要です。現在は静的診断までです。.ddt や .ddp の復号、旧辞書の自動変換は対象外です。
