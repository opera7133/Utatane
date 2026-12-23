# UKADOC SSTP/1.x互換状況

> **下書き案（2026-12-23、コード照合反映済み）**: 各表に「根拠（確認方法・範囲）」列を追加。判定はコード（origin/main db7a78b）と照合し、不足記載のない🟡の一部を✅化、不足のあるものは備考に明記して🟡維持。実機未確認の明記は✅の定義どおりで、根拠列に確認範囲を書いた。

外部のアプリからゴーストへ話しかけるSSTPについて、使える通信方式と命令をまとめています。基準はUKADOCの`SSTP/1.x`です。

UtataneはSocket SSTPとSSTP over HTTPを扱います。Windowsの`WM_COPYDATA`を使うDirect SSTPは、macOSでは対象外です。

調査日: 2026-10-07（状態取得・割り込み制御・表示プロパティを追記）
調査結果: ✅ 21 / 🟡 3 / ❌ 0 / ➖ 3（集計対象は下表の項目。末尾の根拠一覧は含まない）

## 通信と共通仕様

| 項目 | 状況 | Utataneの対応 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| Socket SSTP | ✅ | localhostのTCP 9801で待受。リクエストごとに切断 | 根拠未確認（CHANGELOGに言及あり） |
| SSTP over HTTP | ✅ | `POST /api/sstp/v1`、`text/plain`、Content-Length、HTTP 200内のSSTP応答 | 根拠未確認（CHANGELOGに言及あり） |
| 文字コード | ✅ | Charset必須。UTF-8とShift_JISを受理し、UTF-8で応答 | 根拠未確認 |
| version | ✅ | SSTP/1.0以上3.0未満を受理。不正範囲は400 | 根拠未確認 |
| サイズ制限 | ✅ | 1MiBを超えるリクエストは413 | 根拠未確認 |
| セキュリティ | ✅ | リスナー自体を127.0.0.1へ限定。HTTPはlocalhost Originのみ受理 | 根拠未確認 |
| Direct SSTP | ➖ | WindowsのHWND／WM_COPYDATA依存のためmacOS対象外 | — |

## メソッド

| メソッド | 状況 | Utataneの対応 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| SEND／NOTIFY | ✅ | Script、Event、Reference0〜255、Event応答なし時のScript fallback | 根拠未確認 |
| COMMUNICATE | ✅ | Sender／SentenceをOnCommunicateのReference0／1へ、SSTP ReferenceをReference2以降へ転送 | 根拠未確認（CHANGELOGに言及あり） |
| GIVE | ✅ | DocumentをOnCommunicate、SongをOnMusicPlayへ変換 | 根拠未確認 |
| EXECUTE | ✅ | 下記portable commandを実行。未知commandは501 | 根拠未確認（CHANGELOGに言及あり） |

SEND／NOTIFYは`Ghost`または`ReceiverGhostName`で起動中ゴーストを選択できます。`IfGhost`と直後の`Script`の組を出現順に評価し、該当しなければdefault Scriptを使います。`Option: nobreak`は現在の再生完了後へキューイングします。`nodescript`はUtataneに専用SSTPマーカーがないため結果に差はありません。`notranslate`は、SSTPで受け取ったScriptを現在のMAKOTO経路へ渡していないため、指定の有無で差はありません。

新しいSSTPが再生中のSSTPを中断する時は、`OnSSTPBreak`へその時点のスクリプト・話者・タグ込みの文字位置を渡します。`nobreak`の予約内容を中断対象と取り違えないようにし、新しい会話へ置き換えたり再生をキャンセルしたりした時は、残った予約も取り消します。

`\t`による割り込み禁止中は通常のSEND／NOTIFY／COMMUNICATE／GIVEを409で拒否します。SEND／NOTIFYの`nobreak`は予約でき、SHIORI `uniqueid`と一致する`ID`を付けたOwned SSTPは割り込みできます。

`Option: strict`はSEND／NOTIFY／GIVEとnobreakによる予約再生で解釈警告をログへ記録します。未知の命令、一部の不正な引数、存在しないサーフェス・アニメーションを元スクリプトの位置付きで診断します。すべての命令の引数検証とSSPの警告条件の完全な再現は未対応です。

## EXECUTE command

| command | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| GetStatus | ✅ | 選択対象のSHIORI Status形式の現在状態。再生、モード、入力欄、選択肢、表示中バルーンを反映。非同期バックグラウンド通信のonline表示は一部未接続 | 根拠未確認（CHANGELOGに言及あり） |
| GetName／GetNames | ✅ | 起動中キャラクター名、インストール済みゴースト名 | 根拠未確認 |
| GetGhostName／GetShellName／GetBalloonName | ✅ | 選択対象の現在値 | 根拠未確認 |
| GetVersion／GetShortVersion | ✅ | Utataneのbundle version | 根拠未確認 |
| GetGhostNameList／GetShellNameList／GetBalloonNameList／GetHeadlineNameList | ✅ | 認識済みコンテンツ一覧 | 根拠未確認 |
| GetPluginNameList | ✅ | 認識済みプラグイン名を改行区切りで返します | 根拠未確認（CHANGELOGに言及あり） |
| Quiet／Restore | ✅ | 16秒またはRestoreまで通常SSTP再生を409で抑止 | 根拠未確認 |
| SetCookie／GetCookie | ✅ | Sender単位の実行中メモリ保存 | 根拠未確認 |
| SetProperty／GetProperty | ✅ | Property Systemと対象プレイヤーへ接続。surface.num／animation.num／seriko.defaultsurface／sticky-windowは表示へ反映。その他の読み取り専用値への書込は420 | 根拠未確認 |
| CompressArchive／ExtractArchive | 🟡 | ghost/master配下に限定した安全なZIP操作。SSP管理下全フォルダや暗号化ZIP完全互換は未対応 | — |
| DumpSurface | 🟡 | scope・surface指定・crop・prefix・eventの位置／名前付き引数からPNGを出力。対象ゴーストを選択できる。animation指定で基本パターンを連番出力。別アニメーションの開始・停止、動画・拡縮パターンは未対応 | — |
| DumpBalloon | ✅ | 対象ゴースト・scopeの保持中バルーンをPNGへ出力。位置／名前付き引数、prefix、event、hideを受理。実バルーンとの画素照合は未確認 | 実装確認済み・実バルーンとの画素照合は未確認 |
| GetFMO | 🟡 | 起動中のメイン・呼び出しゴーストの32文字ID、name、keroname、fullname、path、ghostpathと現在のsakura.surface／kero.surfaceをSOH・CRLF区切りで返す。IDはOwned SSTPでも受理。macOSの共有メモリと一部のmodulestateに対応。実アプリの画面での確認は今後実施 | — |
| ReceiverGhostHWnd | ➖ | WindowsのHWND依存のためmacOS対象外 | — |
| MoveAsync | ✅ | ループバックのSSTPから対象ゴーストのscope 0を非同期移動。SakuraScript版と同じ引数と完了イベントを利用可能 | 根拠未確認 |
| SetTrayIcon／SetTrayBalloon | ➖ | macOSに同等のSSP tray／HWND機構がないため対象外 | — |

`Command[param1,param2]`と`Reference0`以降の両方の引数形式を受理します。レスポンス追加データはUKADOCどおりヘッダー後の空行に続けて返します。

`GetFMO`のIDはゴーストの配置パスから生成するため、移動すると変わります。`path`はUtataneのコンテンツルート、`ghostpath`はゴーストのルートです。起動中のゴーストがない場合は空の追加データを返します。受信口は引き続きloopback限定です。

### macOSのFMOとREADFMO

[UKADOCのFMO](https://github.com/ukatech/ukadoc-spec/blob/main/spec/fmo-mutex/fmo.md)に合わせ、先頭4バイトに確保サイズ65536をリトルエンディアンで格納します。続くUTF-8本文はGetFMOの各行にCRLFを付け、末尾はNULです。パス順にゴースト単位で格納し、残り容量（本文最大65531バイト）に収まらないレコードは通知なしで飛ばします。セマフォを約100ms取得できないときは共有メモリとセマフォを作り直して同じ更新を1回再送します。再失敗時は公開用プロセスを終了し、本体が次回以降の更新で再起動を試みます。読み手は更新ごとに両方を開き直してください。外部栞など読み込みを確認できる場合は`modulestate`に`shiori:running`を付けます。WindowsのHWND、MAKOTO・通信異常などの状態は対象外です。

macOS上で同じユーザーから読むには、次の手順を使います。名前末尾のUIDは`id -u`で得た10進数です。

1. POSIX共有メモリ`/utatane_fmo_UID`を読み取り専用で開き、名前付きセマフォ`/utatane_sem_UID`を開きます。
2. `sem_trywait`で取得できたら内容をコピーし、すぐに`sem_post`で解放します。名前が見つからない場合は次回の更新時に開き直します。
3. マッピングとハンドルを閉じます。アプリ側の補助プロセスは終了時・親切断時に両方の名前を解放します。状態には最大約1秒の更新間隔があります。

対応版のUtatane ModulesでビルドしたYAYA 5・6では、メインスレッドから`READFMO()`でホストの一覧を読み取れます。`Sakura`と`SakuraUnicode`はどちらも同じUnicode文字列を返します。この通信はSHIORIのプロセス間通信を使い、SSTPの待ち受けポートとは独立しています。外部プロセスによる合成データの読み取りと親終了時の解放、合成辞書による取得を確認済みです。

## 同名のゴーストを選ぶ

Utataneでは `EXECUTE GetFMO` の各行の先頭にある32桁のIDを `ReceiverGhostUUID` に指定できます。名前指定より優先し、不一致の場合は別のゴーストへの配送を防ぎます。起動引数では `--ghost-uuid ID` を使えます。ハイフン付きUUIDも受け付けます。標準化した設置パスのSHA-256先頭16バイトを使うため、移動で変わります。他のベースウェアとのIDの共通性は未確認です。

## ローカルツールからの通知例

`Scripts/claude-code-sstp.py` は標準入力のJSONから `hook_event_name` だけを選び、localhostのゴーストへ渡す例です。イベント名とReferenceの割り当てはUtataneでの利用例です。ゴースト側では `OnClaudeCode` の Reference0 を読みます。入力上限は64 KiBで、本文やコマンド引数は送信対象外です。

```sh
echo '{"hook_event_name":"Stop"}' | python3 Scripts/claude-code-sstp.py
```

ツールのコマンド型フックに `python3 /絶対パス/Scripts/claude-code-sstp.py` を登録すると、同じ通知が届きます。起動中のゴーストとローカルSSTPの受信許可が必要です。

## 根拠未確認の✅一覧（下書き案）

✅ 21件中、備考に確認方法の記載があるもの 0件、実機未確認の明記があるもの 1件（DumpBalloon、2026-12-23に🟡から✅化）、根拠の記載がないもの 20件（うちCHANGELOGに項目名の言及があるもの 6件）。

### A. 実機未確認の明記がある✅（コード照合済み・✅維持）

- DumpBalloon

実機未確認の明記は✅の定義（実装済み・未確認範囲は備考に記載）どおりで、🟡へ下げる根拠にはならない。

### B. 根拠の記載はないがCHANGELOGに言及がある✅

- Socket SSTP
- SSTP over HTTP
- COMMUNICATE
- EXECUTE
- GetStatus
- GetPluginNameList

CHANGELOGの言及は出荷・修正の記録であって確認方法の根拠ではない。テスト名か実機確認の範囲を備考へ足せば✅のまま残せる。

### C. 根拠の記載もCHANGELOGの言及もない✅

- 文字コード
- version
- サイズ制限
- セキュリティ
- SEND／NOTIFY
- GIVE
- GetName／GetNames
- GetGhostName／GetShellName／GetBalloonName
- GetVersion／GetShortVersion
- GetGhostNameList／GetShellNameList／GetBalloonNameList／GetHeadlineNameList
- Quiet／Restore
- SetCookie／GetCookie
- SetProperty／GetProperty
- MoveAsync

一律に🟡へ下げるのではなく、まずテスト／実機確認の記録を備考へ足せるかを確認し、足せないものだけを下げる判断材料にするための一覧。

