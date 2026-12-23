# UKADOC SakuraScript互換状況

> **下書き案（2026-12-23、コード照合反映済み）**: 各表に「根拠（確認方法・範囲）」列を追加。判定はコード（origin/main db7a78b）と照合し、不足記載のない🟡の一部を✅化、不足のあるものは備考に明記して🟡維持。実機未確認の明記は✅の定義どおりで、根拠列に確認範囲を書いた。

SakuraScriptの命令について、Utataneで使える範囲とSSPとの差をまとめた対応表です。[UKADOC](https://ssp.shillest.net/ukadoc/manual/)の項目を基準にしています。

使いたい命令の行で、対応する引数やmacOS固有の制約を確認してください。表は実装に合わせて更新しています。

## 判定

| 記号 | 意味 | 根拠（確認方法・範囲） |
| --- | --- | --- |
| ✅ | 主要な構文を解析し、実行結果まで確認できます | 根拠未確認 |
| 🟡 | 一部の構文・引数・描画だけ対応 | — |
| ❌ | 未実装。現在は `unknown` として無視されるか、文字列として扱われます | — |
| ➖ | macOS では意味が薄い、危険、または別機能として設計判断が必要 | — |

✅は主要な構文と処理に対応していることを示します。ゴースト固有の使い方や、複数の命令を組み合わせた表示については、対象コンテンツでの確認も必要です。

## SakuraScript

基準: [さくらスクリプトリスト](https://ssp.shillest.net/ukadoc/manual/list_sakura_script.html)

調査日: 2026-09-21
UKADOC掲載構文数: 361
UKADOC分類行数: 150
調査結果: ✅ 115 / 🟡 26 / ❌ 0 / ➖ 9（集計対象はSakuraScript構文表のみ。「SakuraScript以外のUKADOC領域」節と判定表の凡例行は含まない）

### 基本仕様

| UKADOC項目 | 状況 | Utataneの挙動・不足 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\\` | ✅ | `\` を文字として表示 | 根拠未確認 |
| `\%` | ✅ | `%` を環境変数の開始記号として解釈せず、そのまま表示。Parserテストで確認 | 自動テスト／自動テスト（Parser） |
| スクリプトの寿命 | ✅ | 再生、通常割込み、選択肢応答からの一時割込みと再開、クリック待ち、キャンセル、終了後の自動消去、time critical／nouserbreakによる割込み抑止を実装してPlayerテストで確認 | 自動テスト／自動テスト（Player） |

### スコープ

| コマンド | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\0`, `\h` | ✅ | scope 0 | 根拠未確認 |
| `\1`, `\u` | ✅ | scope 1 | 根拠未確認 |
| `\pID`, `\p[ID]` | ✅ | 整数scopeに対応。UKADOCどおり括弧なしは1桁、複数桁は括弧形式。Parserテストで確認 | 自動テスト／自動テスト（Parser） |

### サーフェス・アニメーション・ウィンドウ

`\![set,alignmenttodesktop,osuwari,...]`は、前面ウィンドウ・画面固定・取得できるウィンドウタイトルを対象にします。四隅、位置補正、確認間隔、見切れ時の基準を設定できます。ウィンドウモード中は追尾を止め、デスクトップへ戻ると再開します。descript.txtからの起動、Windows HWND、前後関係とドラッグ許可の指定は今後の対応範囲です。

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\sID`, `\s[ID]` | ✅ | 数値IDに対応。UKADOCどおり括弧なしは1桁、複数桁は括弧形式。Parserテストで確認 | 自動テスト／自動テスト（Parser） |
| `\s[識別子]` | ✅ | sakura／kero／charのsurface aliasと、`surfaces.txt`の各surfaceに書く`name`を解決。候補が複数あるalias／nameはその中から選択 | 根拠未確認 |
| `\i[ID]`, `\i[ID,wait]` | ✅ | 数値IDと`animation*.name`のSERIKOアニメーション開始、実完了待ちに対応 | 根拠未確認 |
| `\![anim,clear/pause/resume/offset/add/stop,...]` | ✅ | ID・名前指定の`clear`・`stop`・`pause`・`resume`・`offset`を実装。pause中はフレーム残り時間も停止。`add`のoverlay／overlayfast／base／move、複数フレームとrunonce／always、サーフェス上のtext描画にも対応 | 根拠未確認（CHANGELOGに言及あり） |
| `\__w[animation,ID]` | ✅ | 現scopeで同じID・名前のアニメーションTaskが完了・停止するまで待機 | 根拠未確認（CHANGELOGに言及あり） |
| `\![bind,...]`, `\![bind-noevent,...]` | ✅ | カテゴリ・パーツ指定、明示ON/OFFとトグル、scope、`mustselect`・`multiple`・`addid`の描画、実行時再描画に対応。`bind`は`OnDressupChanged`と`OnNotifyDressupInfo`を通知。右クリックの着せ替えメニューと、ゴースト・シェル別の選択状態保存にも対応 | 根拠未確認（CHANGELOGに言及あり） |
| `\![lock/unlock,repaint]` | ✅ | アニメーション進行を止めず描画だけ保留し、unlock時に最新フレームを反映。通常lockはスクリプト終端で自動解除、manualは維持 | 根拠未確認 |
| `\![set,alignmentondesktop/alignmenttodesktop,...]` | ✅ | scope別の`top`・`bottom`・`left`・`right`・`free`・`default`に対応。端への吸着と吸着軸のドラッグ固定をゴースト終了まで保持 | 根拠未確認 |
| `\![set,scaling,...]` | ✅ | ユーザー設定倍率を基準にscope別の単一・縦横倍率、負数による軸反転、`--time`・旧位置引数によるアニメーション、`--wait`に対応 | 根拠未確認 |
| `\![set,alpha,...]` | ✅ | scope別の0〜100指定、上限クランプ、負値で値を維持した再描画、`--time`・旧位置引数によるアニメーション、`--wait`に対応 | 根拠未確認 |
| effect / effect2 / filter | ➖ | SSPのWindows用サーフェスエフェクトプラグインを呼ぶ命令。互換プラグイン実行基盤がmacOSにないため対象外 | — |
| `\4`, `\5` | ✅ | `\4`（他キャラから離れる方向への一定移動）と `\5`（他キャラとの隣接位置への接近移動）に対応 | 根拠未確認 |
| `\![move]`, `\![moveasync]` | 🟡 | 同期・非同期移動、スコープ番号・me・screen・primaryscreen・globalの基準、base-offset／move-offsetのleft・right・top・bottom・center・base、旧形式の引数、Y下向きの座標とfixに対応。非同期移動の`cancel`、sticky-window追従、`--option=ignore-sticky-window`に対応。SSP 2.9.45形式の`--event=`／`--async=`、`--ease=linear/in/out/inout`、`--option=force-overlap-events`を利用可能。他ゴーストの名前による基準指定は未対応 | — |
| `\![set/reset,position...]` | ✅ | `set,position,x,y,scope`で指定scopeをスクリーン座標へ移動してドラッグ固定し、`reset,position`で全scopeの固定を解除 | 根拠未確認 |
| `\![set/reset,zorder...]` | 🟡 | surfaceスコープの前後関係を左から手前の順として保持。複数グループ、サーフェス更新・再表示・シェル再読み込み後の維持とresetによる解除に対応。balloonを含む個別ウィンドウ指定は未対応 | — |
| `\![set/reset,sticky-window...]` | ✅ | `\![set,sticky-window,スコープ...]` による複数キャラクターウィンドウの連動ドラッグ移動と、`\![reset,sticky-window]` による解除に対応 | 根拠未確認 |
| `\![execute,resetwindowpos]` | ✅ | 保存済みの全scopeのサーフェス・バルーン位置を消去し、表示中ウィンドウを初期配置へ戻します | 根拠未確認（CHANGELOGに言及あり） |
| `\![vanishbymyself]` | ✅ | 現在のゴーストを安全に終了してmacOSのゴミ箱へ移動。切り替え先ゴースト名と`--option=query`による確認画面にも対応 | 根拠未確認（CHANGELOGに言及あり） |

### バルーンとテキスト

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\bID`, `\b[ID]` | ✅ | scope別のバルーンsurface変更に対応。括弧なしは1桁、複数桁は括弧形式。`\b[-1]` によるバルーン非表示に対応 | 根拠未確認 |
| `\_b[ファイル,...]` 全形式 | 🟡 | inline／座標指定、相対パスとbase64、opaque／use_self_alpha、clipping、ピクセル・百分率・縦横比維持のscaling、反転、fixed、background／foreground、画像representation番号のsourceに対応。画像URL、プラグイン内探索、DLL／EXEリソース、PSDレイヤー名指定は未対応 | — |
| `\n` | ✅ | 改行 | 根拠未確認 |
| `\n[half]`, `\n[百分率]` | ✅ | `half`と数値・`%`付き百分率を改行文字の行高へ反映 | 根拠未確認 |
| `\_n` | ✅ | 次の`\_n`まで現scopeの自動折返しを停止し、スクリプト終了時に復帰 | 根拠未確認 |
| `\c` | ✅ | 現scopeの本文とリンクを消去 | 根拠未確認 |
| `\c[char/line,...]` | ✅ | カーソル直前または0始まり開始位置から文字数・行数を消去。後続のリンク・文字装飾範囲も補正 | 根拠未確認（CHANGELOGに言及あり） |
| `\_l[x,y]`／`\_l[x]` | ✅ | ピクセル・em・lh・%と`@`相対指定を解釈し、文字描画範囲左上を基準に配置。Xだけの旧来形、右タブとして使う同一行の左右分割、AppKit縦書きレイアウトにも同じ座標モデルを反映 | 根拠未確認 |
| `\C` | ✅ | スクリプト先頭では直前の表示内容・リンク・装飾を維持してscope 0から追記。途中では全scopeを消去。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| `\![set,autoscroll,...]` | ✅ | `disable` / `enable` をスコープ単位で反映 | 根拠未確認 |
| `\![set,balloonoffset/balloonalign/balloonmarker/balloonnum,...]` | 🟡 | scope別のoffset、配置、下部marker、受信数表示を実装。`@`付きoffsetは既定値に加算し、`@`なしは軸ごとに置換する。右側表示では正のXをシェルに近づく向きに適用する。会話の終了後も配置を保持し、ユーザーのドラッグ量を別に保存して加算する。offsetはpixel単位のみ受理し、em・%等の単位指定は未対応 | — |
| `\![set,balloontimeout,...]` | ✅ | 表示完了後のバルーン消去時間を指定。0以下で無効、選択肢タイムアウトとの競合は早い方を採用 | 根拠未確認 |
| `\![set,balloonwait,...]` | ✅ | 倍率・百分率・`ms` 絶対値に対応し、スクリプト終了時に復帰 | 根拠未確認 |
| `\![set,serikotalk,true/false]` | ✅ | 文字表示中に現在surfaceのSERIKO `talk` intervalを駆動。明示アニメーションとは競合させず、スクリプトごとにtrueへリセット | 根拠未確認 |
| `\![*]` | ✅ | scope別の `marker*.png` をインライン表示 | 根拠未確認 |
| online / nouserbreak mode | ✅ | `enter`／`leave`を解析。onlineは現scopeのバルーンを強制表示してバルーンの`online*.png`・座標・アニメーション間隔を使用し、SSTP再生時は送信元markerを表示。nouserbreakは区間中の別スクリプトによる割込みを拒否 | 根拠未確認（CHANGELOGに言及あり） |
| balloon repaint / move lock | ✅ | `balloonrepaint`は描画を保留してunlock時に最新内容を反映。通常lockは終端解除、manualは維持。`balloonmove`は明示解除までドラッグを抑止 | 根拠未確認（CHANGELOGに言及あり） |
| `\_!`, `\_?` | ✅ | 区間内のタグ・環境変数を解釈せずそのまま表示。閉じタグがない場合は末尾までを対象にしParserテストで確認 | 自動テスト／自動テスト（Parser） |
| `\__v` | ✅ | `disable`で音声合成と発話履歴への記録を一時停止し、`alternate,テキスト`で読み上げと履歴へ残す代替文を指定。引数なしで通常動作へ戻ります | 合成データで確認 |
| `\![execute,resetballoonpos]` | ✅ | 保存済みの全scopeのバルーン位置を消去し、表示中バルーンをサーフェス近傍へ戻します | 根拠未確認（CHANGELOGに言及あり） |

### 文字装飾

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\f[align/valign,...]` | ✅ | `align`のleft・center・rightは同じ行の既存文字にも反映し、明示改行でleftへ復帰。`valign`のtop・center・bottomは改行をまたいでscope別に維持 | 根拠未確認（CHANGELOGに言及あり） |
| `\f[name,フォント名]` | ✅ | 複数候補を優先順に選択し、ゴーストmaster／バルーン内のフォントファイルをプロセス登録。`default`への復帰にも対応 | 根拠未確認（CHANGELOGに言及あり） |
| `\f[height,数値]` | ✅ | 絶対値、相対値、百分率、`default`、CSS風の7段階サイズ名と`smaller`・`larger`に対応 | 根拠未確認 |
| `\f[color,色指定]` | ✅ | RGB、百分率RGB、`#RGB`、`#RRGGBB`、CSS Color Level 3の全拡張色名、`default`、`disable`、`default.plain`と選択肢・アンカー各状態の既定色参照に対応。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| shadow color/style、outline | ✅ | `shadowcolor`の色指定・`none`・`default`、`shadowstyle`の`offset`・`outline`、`outline`の真偽・`default`を文字範囲別に描画 | 根拠未確認 |
| anchor font color | ✅ | `\f[anchor.font.color,...]`のRGB・百分率・16進・主要色名・defaultを以後のアンカー範囲へ反映 | 根拠未確認（CHANGELOGに言及あり） |
| bold / italic / strike / underline | ✅ | 有効・無効・defaultと、文字範囲別の描画に対応 | 根拠未確認 |
| sub / sup | ✅ | true・false・1・0・default・disableに対応し、文字範囲別の描画をPlayerテストで確認 | 自動テスト／自動テスト（Player） |
| `\f[default]`, `\f[disable]` | ✅ | 現scopeで以後に表示する文字属性を初期化 | 根拠未確認 |

### ウェイト

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\w1`〜`\w9` | ✅ | 50ms単位 | 根拠未確認 |
| `\_w[時間]` | ✅ | ミリ秒待ち | 根拠未確認 |
| `\__w[時間]` | ✅ | 再生開始／クリック待ち／clearからの累計ミリ秒まで待機し、Parser・Player経路で確認 | 根拠未確認 |
| `\x`, `\x[noclear]` | ✅ | クリック待ちと消去有無。通常の`\x`はクリック時にバルーンを消し、`noclear`は表示を保持 | 根拠未確認（CHANGELOGに言及あり） |
| `\t` | ✅ | 実行後からスクリプト終了・キャンセルまで、通常・呼び出しゴーストのサーフェスマウスイベントをSHIORIへ通知しません。Player状態と配送経路をテスト | 根拠未確認 |
| `\_q`, quicksection | ✅ | トグル形式と明示的なtrue/false・1/0に対応。文字ウェイトだけを省略し、明示ウェイトは実行 | 根拠未確認 |
| `\_s`, `\_s[ID...]` | ✅ | 無引数はscope 0・1、ID指定は列挙scopeへ、区間内の文字と改行を同時表示。scope別の文字装飾も保持しPlayerテストで確認 | 自動テスト／自動テスト（Player） |
| syncobject の wait / set / reset | ✅ | Utatane内の通常・呼び出しゴースト間で共有する名前付きシグナルとしてset・reset・waitとtimeoutを実装 | 根拠未確認 |
| Windows Mutex／Semaphoreとのsyncobject連携 | ➖ | WindowsのOSオブジェクトを名前で取得し、種別に応じて`--reset`を処理する互換機能。macOSプロセスから同じオブジェクトへ接続できないため対象外 | — |

### 選択肢・アンカー

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\q[タイトル,ID]` | ✅ | クリック可能 | 根拠未確認 |
| `\q[タイトル,OnID,r0...]` | ✅ | 追加引数を渡します | 根拠未確認 |
| `\q[タイトル,ID1,ID2...]` | ✅ | CROW形式どおりID1をReference0、ID2以降をReference1以降としてOnChoiceSelectへ渡す。SSP形式では同じ値をOnChoiceSelectExのReference1以降にも渡す | 根拠未確認 |
| `script:` 選択肢 | ✅ | 通常・範囲選択肢でクリック時に指定SakuraScriptを直接再生し、SHIORI選択イベントを発生させないことをPlayerテストで確認 | 自動テスト／自動テスト（Player） |
| `\q[ID][タイトル]`, `\q*[ID][タイトル]` | ✅ | 旧仕様の選択肢（`\q*[...]` はマーカー付き）を受理し、自動改行付きで標準選択肢へ正規化 | 根拠未確認 |
| `\__q[ID,...]...\__q` | ✅ | 範囲選択肢と引数に対応。終了時には暗黙の改行を挿入せず、空白で区切った複数リンクを同一行へ配置可能 | 根拠未確認 |
| `\z` | ✅ | 旧仕様の選択肢付きスクリプト終端として `\e` と同じ再生終了処理へ接続。Parser・Playerの終了経路で確認 | 根拠未確認 |
| `\*`, `\![set,choicetimeout,時間]` | ✅ | 表示完了後から計時。省略時は設定値、0・-1・`\*`は無期限。期限時にバルーンを閉じ、通常・呼び出しゴーストへ`OnChoiceTimeout`を通知 | 根拠未確認 |
| `\_a[ID]...\_a` | ✅ | アンカー範囲と引数に対応 | 根拠未確認 |
| cursor / anchor style・各色 | ✅ | バルーン`descript.txt`の通常・hover設定に加え、SakuraScriptのstyle、font／pen／brush色をリンクごとに反映。`default`でバルーン設定へ戻す | 根拠未確認（CHANGELOGに言及あり） |
| cursor / anchor method | ➖ | Win32 `SetROP2`の描画演算を直接指定する機能。AppKitへ同じ演算を移植できないため、Utataneでは通常のアルファ合成で描画 | — |
| anchor visited style・各色 | ✅ | 選択済みアンカーIDをゴースト実行中に保持し、バルーン設定とSakuraScriptの`\f[anchorvisited...]`によるstyle・font／pen／brush色を反映 | 根拠未確認（CHANGELOGに言及あり） |
| anchor visited method | ➖ | cursor／anchor methodと同じWin32 `SetROP2`指定のため、macOSでは通常のアルファ合成で描画 | — |

### イベント・本体操作

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\e` | ✅ | 再生終了 | 根拠未確認 |
| `\-` | ✅ | ゴーストの終了処理を実行（呼び出しゴーストはdismiss、メインゴーストはアプリ終了）。Player・App経路で確認 | 根拠未確認 |
| `\a` | ✅ | `OnAITalk` イベントを発生 | 根拠未確認 |
| update / updatebymyself / updateother | 🟡 | ghost／shell／balloonの単体・複数対象、`updatebymyself`、`update,platform`、`updateother`のghost／shell／balloon／plugin／headline指定とcheckonly／recoveryを既存の更新基盤へ接続。SSPの残りのオプションと集約結果・言語指定は未対応 | — |
| `\7`, `\![executesntp]`, SNTP取得 | ✅ | HTTP Dateから時刻を取得し、OnSNTPBegin／OnSNTPCompare／失敗イベントを通知 | 根拠未確認（CHANGELOGに言及あり） |
| `\6`によるシステム時計の補正 | ➖ | macOSのシステム時計変更には管理者権限が必要で、安全な無権限APIがないため補正要求の受理まで対応 | — |
| `\![biff(,アカウント名)]` | ✅ | 本体設定のPOP3アカウントでメールを確認し、開始・成功・新着・失敗イベントを通知。パスワードはmacOS Keychainへ保存 | 根拠未確認（CHANGELOGに言及あり） |
| `\![execute,headline,...]` | ✅ | 名前またはディレクトリ名で既存RSS／HEADLINEセンサーを実行 | 根拠未確認（CHANGELOGに言及あり） |
| `\![execute,calendarplugin,...]` | ➖ | 旧来のスケジュールセンサはWindows DLL固有API（geturl／getschedule等）を使うためmacOSでは対象外。iCalendar取得と予定表への登録は別命令で対応 | — |
| `\+`, `\_+`, change/call ghost | ✅ | ランダム／順次切替、名前・ディレクトリ名・`random`・`sequential`・`lastinstalled`指定を接続。自分自身へのイベント付き切り替えでSHIORIを読み直す。通常は切替イベントを抑止し、`--option=raise-event`指定時だけ通知 | 根拠未確認 |
| change shell / balloon | ✅ | 名前またはディレクトリ名で通常／呼び出しゴーストの切替処理へ接続。バルーン切替後も再生を継続 | 根拠未確認 |
| `\![change,calendarskin,...]` | ✅ | 名前・ID・ディレクトリ名・randomでUtataneカレンダーのスキンを切り替え | 根拠未確認 |
| `\v`, `\![set,windowstate,stayontop/!stayontop]` | ✅ | 最前面表示（`.floating` / `.normal`）のトグルと明示指定に対応。サーフェス・バルーン両方に反映しテストで確認 | 自動テスト |
| `\![set,trayballoon,...]` | ✅ | macOSのメニューバーへポップオーバーを表示し、クリック・時間切れイベントを通知 | 根拠未確認 |
| `\![set,tasktrayicon,...]` | ✅ | ゴースト配下の画像とツールチップをMenuBarアイコンへ反映。`--duration`指定時は00〜99の連番画像を読み、`--runcount`回数または無限でアニメーション | 根拠未確認 |
| windowstate (その他) / wallpaper | ✅ | `windowstate,minimize`と、壁紙のsave／restore／setに対応。相対画像、単色、center／stretch／fill／fit／tile系の配置をmacOSデスクトップへ反映 | 根拠未確認 |
| otherghosttalk / othersurfacechange | ✅ | `\![set,otherghosttalk,true | false | before | after]`と`\![set,othersurfacechange,true | false]`で、呼び出し中ゴースト間の通知を制御 | 根拠未確認 |
| `\![raise,...]` | ✅ | SHIORIイベントを発生させ、元スクリプトの残りを破棄して応答スクリプトへ切り替えます | 根拠未確認（CHANGELOGに言及あり） |
| `\![embed,...]` / `\![embedrestart,...]` | ✅ | SHIORI応答を再生列へ埋め込む。`embedrestart`は応答へ切り替え、スコープ・文字装飾・`\__w`の基準時刻を引き継ぐ。応答が空なら元の続きへ進む | 根拠未確認（CHANGELOGに言及あり） |
| timerraise / raiseother / timerraiseother | ✅ | `timerraise`、`raiseother`、`timerraiseother`に対応。他ゴーストは名前指定と全ゴースト指定が可能。遅延・反復・キャンセルとraise応答再生をテストで確認 | 自動テスト |
| notify / timernotify / timernotifyother | ✅ | 自ゴーストへの`notify`・`timernotify`はSHIORIのNOTIFYとして配送。`notifyother`・`timernotifyother`にも対応し、SHIORI応答は表示しません。遅延・反復・キャンセルと配送経路をテストで確認 | 自動テスト |
| timerraiseplugin / timernotifyplugin | ✅ | プラグインごと・イベント名ごとの遅延、反復、0ミリ秒指定によるキャンセル、raise応答再生に対応 | 根拠未確認 |

### サウンド

`currentghost.sound.index(0).meta.title`などで、読み込み済みの音声の埋め込みタグを参照できます。`meta.artwork`はジャケット画像の一時ファイルのパスを返します。画像はその音声が読み込まれている間に利用できます。MP3のID3、FLAC、OggのVorbis・Opusコメント、WAVのINFO・ID3から読み、項目がなければAVFoundationの値を使います。曲名などのテキスト項目は`internal_file.MediaInfo`でも取得できます。

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\8[file]`, `\_v[file]`, `\_V`, `\![sound,...]` | 🟡 | `\8` / `\_v`（非同期音声再生）、`\_V`（音声再生完了待ち）、`\![sound,...]`（play/load/loop/wait/pause/resume/stop/option）に対応。複数ファイルを同時に再生できる。pause/resume/stopはファイル名で対象を指定でき、省略時はすべての音声に適用する。waitは再生中のループ指定のない音声を待つ。volume、balance、rate、seektime、eq（5/10/15/31帯域）・eq-preamp、spectrum（間隔・帯域数・ピーク保持・再生中の通知間引き）に対応。音量・EQ適用後、balance適用前の波形からOnSoundSpectrumと再生位置を通知。AVFoundation対応音声の相対パス・絶対パスとWindows式区切りに対応。CD・動画ウィンドウは未対応 | — |

### 外部UI・入力

SSP 2.9.45の `\\![gamepad,keyassign,キー名,割り当て先]`、`\\![gamepad,keyunassign,キー名]`、`\\![gamepad,keyclear]` に対応します。ゴーストの窓がフォーカスを持つ間のキー入力を、割り当てを登録したゴーストへパッド番号4と入力元 `keyboard` で通知します。SHIORI応答の `ValueNotify` では、この3命令を実行できます。割り当てはSHIORIを読み直すたびに登録します。

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\j[ID]`, `\![open,browser,...]` | ✅ | メイン／呼び出しゴーストともHTTP・HTTPSを既定ブラウザで開き、`mailto:`を標準メールアプリへ、`file:`の絶対パスまたは`ghost/master`相対パスを関連付けアプリへ渡します。危険なURL schemeとゴースト外へ抜ける相対パスは拒否 | 根拠未確認 |
| mailer / addressbar / editor / explorer | ➖ | macOSでの代替と安全境界が必要 | — |
| teachbox / communicatebox | ✅ | `\![open,communicatebox,初期値]` / `\![open,teachbox,初期値]` に対応し、入力値を `OnCommunicate` / `OnTeach` イベントとして SHIORI へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| `\![open,inputbox,...]` | ✅ | 旧形式と`--timeout`・`--text`・`--limit`・`--reference`・`--balloon`・`--placeholder`を解析。時間切れと手動closeを区別し、`OnUserInputCancel`が空応答なら`timeout`値の入力イベントへフォールバック。通常のInputBoxでは`noclose`による複数回入力と、`noclear`による入力値保持にも対応 | 根拠未確認（CHANGELOGに言及あり） |
| password/date/slider/time/ip input | ✅ | パスワード欄、DatePicker、Slider、時刻選択、IPv4入力を使い、各形式のReference値を返します。旧形式と`--text`形式をParserテストで確認 | 自動テスト／自動テスト（Parser） |
| `\![close,inputbox,...]` | ✅ | `\![close,inputbox,ID]` の構文解析とハンドラ接続に対応 | 根拠未確認（CHANGELOGに言及あり） |
| `\![open,textareabox,...]` | 🟡 | 複数行入力、Enter改行／Ctrl+Enter確定、初期値・placeholder・limit・reference・timeout・noclose／noclearに対応。改行はバイト値1へ変換し、キャンセル時も編集中の内容を通知。通常入力とは独立して開閉し、入力補完と時間切れ時の決定イベントへの再送はしない。balloonc5または指定画像、無い場合は現在の話者のバルーン本文書式とvalidrectを使用。SSPとの画像配置の完全一致と実ゴーストでの日本語変換操作は未確認 | — |
| `\![close,textareabox,ID]` | ✅ | 指定IDまたは`__SYSTEM_ALL_INPUT__`で複数行入力だけを閉じる。`close,inputbox`とは別経路。メイン・呼び出しゴーストへ接続 | 根拠未確認（CHANGELOGに言及あり） |
| configuration / 各explorer / calendar | ✅ | configurationの画面IDをUtataneの設定ペインへ対応付け、ghost／shell／balloon／headline／plugin explorerを共通コンテンツ画面、calendarを予定表として開く | 根拠未確認 |
| graph / aigraph | 🟡 | `open,aigraph`で`getaistateex`の複数グラフと従来の`getaistate`をレーダーチャート表示し、`reload,aigraph`で表示中だけ再取得します。ゴースト／バルーン利用率グラフは未実装 | — |
| help / messenger / readme / terms / file | ✅ | `terms`はterms.txtをダイアログ表示して同意・拒否イベントを通知。`messenger`、`readme`、`help`、`file`、`folder`も対応 | 根拠未確認（CHANGELOGに言及あり） |
| open/save/folder/color dialog、close dialog | ✅ | AppKit標準のopen／save／folder／colorパネルをID別に管理し、title、dir、filter、ext、name、colorを反映。結果を`OnSystemDialog`／Cancelまたは指定イベントへ通知し、個別・一括closeにも対応 | 根拠未確認（CHANGELOGに言及あり） |
| surfacetest / developer / shiorirequest / errorlog | ✅ | 開発用パレットのサーフェステスト、イベントID・Reference指定のSHIORI Request、エラー絞り込み済みログへ接続 | 根拠未確認（CHANGELOGに言及あり） |
| `\![open,backlogviewer]` | ✅ | 通常・呼び出しゴーストとも対象ゴーストの発話履歴を開きます。ウィンドウモードでは設定に応じて下部へ統合表示 | 根拠未確認（CHANGELOGに言及あり） |
| dressup explorer | ✅ | 現在のシェルの着せ替え一覧をmacOS向けポップアップとして開き、選択内容を実際の着せ替え状態へ反映 | 根拠未確認 |
| picture viewer | ✅ | 画像選択またはゴースト内の指定画像をmacOS標準ビューアで開く | 根拠未確認 |
| archive viewer | ✅ | アーカイブ選択またはゴースト内の指定書庫をmacOS標準の関連付けアプリで開く | 根拠未確認 |

### Property System

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\![set,property,...]` | 🟡 | scope別surface.num・animation.num・seriko.defaultsurfaceとseriko.sticky-windowを表示へ反映。sticky-windowはグループを置換し、不正・重複グループを無視。シェル変更メニュー・標準カーソル・音声と数値指定の重なり順も一部反映。下表参照 | — |
| `\![get,property,...]` | 🟡 | 複数プロパティを指定イベントのReferenceへ通知。プラグイン由来のスクリプトは発信元プラグインへ完了を返す。`currentghost.balloon.scope(N).validwidth`／`validheight`も取得できる。日時、OS／locale／timezone／uptime、CPU／メモリ使用率（`system.cpu.load`／`system.memory.load`）、空き物理メモリ（`system.memory.phya`、アクティブ・固定・圧縮メモリを差し引いた概算、MB）、ディスク、カーソル、モニター、テーマ、baseware、currentghost.status、scope座標・surface・実行中animation・既定surface・balloon、activeghostlist、ghost／shell／balloon／headline／plugin一覧に対応。`currentghost.sound.count`で保持中の音声の数を、index(N)／要素名指定でname・path・id・position・duration・playing・pause・loop・preload・error・metaを取得できる。playing・pause・position の書き込みは下記の確認手順を参照。UKADOC全プロパティとの照合は継続中 | — |
| `%property[...]` | 🟡 | `get,property`と共通の値を再生中に展開。未登録値の拡充と、変動するAppKit値の取得時更新は継続中 | — |

### HTTP、WebSocket、アーカイブなど

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `\![execute,http-get,URL,...]` | 🟡 | async／sync、param、主要header、timeout、no-cache、file／nofile、progress-notify、streaming、TLS情報通知に対応。fileはghost/master/varへ逐次保存し、進捗通知時点で読める。失敗・取消時は既存ファイルを復元。同一保存先への並行書き込みは失敗する。streamingの1行は最大1MB。nofileは文字コード指定・128KB制限・改行変換を行います。同一URLの並行実行、multipart、入力ファイル、送信文字コード指定に対応。証明書検証無効化は未対応 | — |
| http-post/head/put/delete/patch/options | 🟡 | 全メソッドを共通HTTP実行基盤へ接続。URL encoded body、multipart、入力ファイル、送信文字コードと主要共通オプションに対応。証明書検証無効化は未対応 | — |
| `\![execute,rss-get/rss-post,URL,...]` | 🟡 | RSS/Atomの取得・基本パース、完了／失敗、TLS情報通知に対応。全オプションは未照合 | — |
| `\![execute,ical-get/ical-post,URL,...]` | 🟡 | iCalendar取得・解析、完了／失敗／進捗／TLS情報通知に対応。from／to／expand／limitと日・週・月・年のRRULE（INTERVAL・COUNT・UNTIL・BYDAY・BYMONTHDAY・BYMONTH・BYSETPOS・WKST）、EXDATE・RDATE・TZID・DURATION・複数日予定を展開する。RECURRENCE-IDによる個別変更・取消と書き出しに対応。RANGE=THISANDFUTURE、時・分・秒単位の繰り返し、独自VTIMEZONE定義は未対応 | — |
| `\![execute,schedule-add/delete/get,...]` | 🟡 | Utataneの共有予定表へ登録・削除・取得し、完了／失敗を通知。主要フィールド、期間指定とical-getと同じ範囲の繰り返し展開に対応。完全なRFC 5545互換ではない | — |
| `\![execute,filewatch,...]` / `\![cancel,filewatch,...]` | ✅ | ファイル・ディレクトリを監視し、作成・更新・削除をdebounce後に通知。ゴースト終了時に監視を解除 | 根拠未確認（CHANGELOGに言及あり） |
| websocket execute/send/close/cancel | 🟡 | ws/wss接続、Open、header・subprotocol、テキスト／バイナリ送受信、close／cancel、最大5回の自動再接続とTLS情報通知に対応。証明書subject／issuerは空欄 | — |
| `\![cancel,http/http-get/ical,...]` | ✅ | 特定URLまたは全実行中のHTTP・iCalendarリクエストをキャンセル | 根拠未確認（CHANGELOGに言及あり） |
| `\![execute,extractarchive/compressarchive,...]` | 🟡 | ghost/master配下に限定してZIP展開・圧縮を実行し、結果またはエラーコードをイベント通知。パストラバーサル・シンボリックリンクを拒否。SSP管理下の他フォルダと暗号化方式の完全互換は未対応 | — |
| dumpballoon | 🟡 | 現在の描画内容をPNGへ出力。非表示の保持内容、等倍サイズ、位置／名前付き引数、prefix、完了イベント、--hideのballoonmarker／balloonnumに対応。hide指定時は再描画禁止中の保留内容も別ビューで描き直し、表示中のビューは変更しない。イベント指定時も出力完了を待つ。バックグラウンド出力は未対応で、実バルーンとの画素照合は未確認 | — |
| dumpsurface | 🟡 | ディレクトリ／scope／surface／prefix／event（async）／fromzeroの名前付き引数と位置引数の混在にも対応。animation指定で基本的なbase・overlay・move・clear等を連番PNGへ出力。別アニメーションの開始・停止や動画・拡縮パターン、イベント指定時のバックグラウンド出力は未対応。ゴースト配下へのPNG出力、scope、surface ID／範囲／除外指定、`__system_surface_all__`／`__system_surface_defined__`、prefix、イベント完了時の成功件数に対応。element・初期bind合成の負座標領域を保持し、ゼロ位置切り出し指定時だけ0,0で切り抜く。入れ子の合成とPNG画素に対応。合成範囲を拡張する時の上限は各辺16,384px・計16,777,216画素。実シェルでの各合成方式の照合待ち | — |
| `\![execute,install,path/url,...]` | 🟡 | ローカルNARとURL指定のNAR・feed・homeurl・ical・ssfに対応。feed／icalは購読先を保存し、icalは起動時と1時間ごとに再取得。SSFはversion 1.0のghost・script・script_nowait・waitを実行（UTF-8／Shift_JIS）。自動判別は内容と拡張子による。全MIME・ドラッグ対象との照合は未対応 | — |
| ping / nslookup | 🟡 | macOSのping・DNSキャッシュ照会へ接続。host/eventとpingのcount/size/timeout/ttl/df/data、応答単位progress、完了・失敗イベントに対応。macOS `ping`の制約によりdataは先頭16バイトのパターンを指定サイズまで繰り返します | — |
| createnar / createupdatedata | 🟡 | `createupdatedata`は引数省略時にルートとghost/masterへupdates2.dau／updates.txtを生成。出力ファイル指定はghost/master基準で、.dauはDAU、それ以外はテキスト形式。自身の出力は一覧から除外し、明示指定時は標準ファイルを変更しない。`createnar`は引数なしで保存先を選び、実行元ゴーストをNAR化する。スクリプトが任意の絶対パスへ直接書き出す動作は安全のため制限 | — |
| emptyrecyclebin | ✅ | ユーザーの`~/.Trash`を空にし、実行元と他ゴーストへ前後の件数・容量・成否を通知 | 根拠未確認 |
| create shortcut | ➖ | Windowsショートカット固有のためmacOSでは対象外 | — |
| passive / induction / select / collision mode | 🟡 | passive／induction、collision表示に加え、selectrectの全画面矩形選択と開始・終了・マウス・キャンセル通知に対応。メニュー・DnD・更新・最小化・終了等の全制限は未実装 | — |
| reload surface/descript/shiori/makoto/shell/balloon/ghost/aigraph | 🟡 | 旧`reloadsurface`、surface、shell、balloon、ghost、shiori、makoto、表示中のaigraphを実装。shellは実行中のスクリプトと予約イベントを維持して読み直す（Playerテストで確認）。`reload,descript`は全体指定とghost／shell／balloon／headline／plugin／calendar.skinの対象指定に対応する。`reload,shiori`はMAKOTOの設定を保ってSHIORIだけを再生成し、`reload,makoto`は変換規則だけを読み直す（SHIORIのメモリ状態は維持）。language／calendar.pluginは未対応 | — |
| `\![unload/load,shiori]` | ✅ | 実行中の人格エンジンを解放し、load時にゴースト設定から再生成。unload中はイベントに応答しない | 根拠未確認（CHANGELOGに言及あり） |
| `\![unload/load,makoto]` | 🟡 | 対応する内蔵MAKOTO変換だけを解除／読み込みする。SHIORIのメモリ変数・SAORI状態を維持し、SHIORIの停止中も設定できる。読み込み失敗時は現在の変換を維持する。任意のWindows用MAKOTO DLLは実行しない | — |
| `\![set,shioridebugmode,true/false]` | ✅ | 開発用パレットのSHIORIリクエスト画面を表示／非表示にする。Utataneは通常時もSHIORI通信をログへ記録する | 根拠未確認 |
| `\_u`, `\_m` | ✅ | 16進・10進のUCS-2／ASCIIコードを文字へ変換。範囲外とサロゲートは拒否しParserテストで確認 | 自動テスト／自動テスト（Parser） |
| `\&[ID]` | ✅ | amp・apos・gt・lt・nbsp・quotに加え、yen・cent・pound・euro・copy・reg・trade・deg・plusmn・sup1-3・frac・times・divide・half_solidus・bull・hellip・矢印等の主要HTML/XML実体参照に対応 | 根拠未確認 |
| `\m` | ➖ | SSTPのWindowsウィンドウメッセージ送信に依存するためmacOSでは対象外候補 | — |
| `\![execute,weather-get,...]` | ✅ | Utatane独自拡張として`--async=イベントID`を受け、天気取得結果を指定イベントへ通知 | 根拠未確認（CHANGELOGに言及あり） |

### 環境変数

| コマンド群 | 状況 | 備考 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| `%month/day/hour/minute/second` | ✅ | 描画時のローカル日時へ置換 | 根拠未確認 |
| `%username`, `%selfname`, `%selfname2`, `%keroname` | ✅ | macOSユーザー名と、ゴーストまたは現在のシェルの`descript.txt`にあるキャラクター名へ置換。`%selfname2`は`sakura.name2`を使用 | 根拠未確認 |
| `%screenwidth`, `%screenheight` | ✅ | 現在のメインスクリーンのポイント単位サイズへ置換 | 根拠未確認 |
| `%exh`, `%et`, `%wronghour` | ✅ | `%exh`をOS連続起動秒、`%et`を間違った連続起動時間文字列、`%wronghour`を正しくない現在時へ置換 | 根拠未確認 |
| `%ms/%mz/%ml/%mc/%mh/%mt/%me/%mp/%m?` | ✅ | UKADOCの各ランダム単語カテゴリをUtatane内蔵語彙から選んで置換。語彙集合はベースウェア固有 | 根拠未確認 |
| `%dms`, `%lastghostname`, `%lastobjectname` | ✅ | `%dms`はUtatane内蔵の「～に～する～」相当語彙で置換。`%lastghostname` / `%lastobjectname` はNARインストール完了時に直近のインストール対象名で環境変数を更新 | 根拠未確認 |
| `%*` | ✅ | `\![*]` と同じバルーンマーカーを表示 | 根拠未確認 |

## SakuraScript以外のUKADOC領域

SakuraScript以外の仕様について、対応を進める領域をまとめています。個々のキーやイベントの一覧ではありません。詳しい確認結果は、各領域の対応表へ分けて記載します。

| UKADOC領域 | 状況 | 現在の範囲・主な不足 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| SHIORI Event（外部） | 🟡 | 現行UKADOCの311イベントを分類済み。実装範囲は[SHIORI Event対応表](UKADOC-SHIORI-Event-Compatibility.md)を参照 | — |
| SHIORI Resource | 🟡 | 主要なシステム・ゴースト・シェル・バルーン・メニュー・サイト情報を実装。完全な照会表は未作成 | — |
| SHIORI/3.0 | 🟡 | GET/NOTIFY、Reference、Charset、Valueなど基本モデルあり。全ヘッダー・ステータス未照合 | — |
| SSTP/1.x | ✅ | localhost Socket／HTTPのportable coreを実装。SEND、NOTIFY、COMMUNICATE、EXECUTE、GIVE、ゴースト指定、IfGhost、nobreak、情報取得・Cookie・Property・Archive系commandに対応。詳細は[UKADOC-SSTP-Compatibility.md](UKADOC-SSTP-Compatibility.md) | 根拠未確認（CHANGELOGに言及あり） |
| SAORI/1.0 | 🟡 | 改修版SHIORI経由の内蔵SAORI（機能一覧・Describeによる引数/候補の照会・正規化・乱数・日時計算・データ変換・gzip/zlib/deflate・MediaInfo・CRC32/Adler32を含む文字列/ファイルのDigest・HMAC・Compare）と非同期イベントを実装。Windows名のタイムゾーン、暗号化等は未対応。SSU等の既存ネイティブ互換も維持。Windows Direct SSTP互換ではない | — |
| HEADLINE/2.0 | 🟡 | native `config.txt` とWine DLL fallback。全応答差異は未照合 | — |
| DLL規格 | 🟡 | SHIORI・SAORIはmacOS版に加え、利用者が許可した一部のWindows DLLを別プロセスで実行可能。Wine経由は別途設定 | — |
| FMO / MUTEX | 🟡 | SSTP `GetFMO`と[macOSのFMO](UKADOC-SSTP-Compatibility.md#macosのfmoとreadfmo)で起動中ゴーストの名前・パス・サーフェスを公開。Windows共有メモリ・MUTEX・HWND互換は対象外 | — |
| Web関連 | 🟡 | homeurl更新、RSS/Atom、SSTP over HTTP中心。全仕様未照合 | — |
| Property System | 🟡 | 大文字小文字を無視する値解決、組み込みsystem/baseware値、動的な値登録、書込可否管理をコアに実装。SakuraScript・ゴースト一覧・UI状態との接続は未完 | — |

## 優先順位案

1. anim add/text、updateなど、実在ゴーストで使われる🟡を優先して埋める。
2. HTTP・RSS・iCalendar・Property Systemの未対応オプションを実データで確認する。
3. MenuBarアイコンのアニメーションなど、macOSで代替できるSSP固有UIを仕上げる。
4. Windows DLLを前提とする機能は、外部ホストまたはmacOSネイティブAPIの仕様を決めてから実装します。

## 更新ルール

- 実装PRでは該当行を同時に更新します。
- 「✅」へ変更する時はテストまたは実機確認の根拠を書きます。
- UKADOCの項目追加を定期的に確認し、確認日を冒頭で更新します。
- SSPとの差異を意図的に残す場合は「未対応」ではなく理由付きの「対象外候補」とします。

### HTTP要求の本文と並行実行（0.2.18以降）

`--param=名前=値`を繰り返すと、標準の`application/x-www-form-urlencoded`では`&`で連結します。
名前と値は必要に応じて呼び出し側でURLエンコードしてください。`名前=値`以外の引数を含む場合や
別のContent-Typeでは、従来形式に合わせてCRLFで連結します。`--param-charset=Shift_JIS`などで
本文の文字コードを指定できます。省略時はUTF-8です。

`--header=Content-Type: multipart/form-data`では、各`--param=名前=値`を独立したフィールドとして送ります。
ファイル添付を含む本文は、MIME形式を組み立てたファイルを`--param-input-file=送信.dat`で指定してください。
この場合は先頭行の`--境界文字列`からboundaryを読み取ります。ファイル本文はバイナリのまま送信します。
`--param-input-file`と`--param`は併用できません。
相対パスはghost/master基準で、読み込み先はそのゴースト内またはUtataneのコンテンツ保存先に限ります。

同じURLへの要求もそれぞれ実行します。ファイル名を省略した場合の保存先は
`ghost/master/var/http-要求ごとの識別子-元のファイル名`です。完了・進捗・ストリーミング通知では
同じ要求の保存先を通知します。`--file=名前`で同じ名前を指定した場合は上書きされるため、
並行要求で結果を残すには別々の名前を指定してください。進捗通知中のファイル書き出しには未対応です。
`\![cancel,http,URL]`は、そのURLに一致する実行中の要求をまとめて取り消します。
ゴーストの終了・再読み込み・切り替え時にも要求を取り消し、終了したゴーストへの通知を破棄します。

## Propertyの読み書きと確認方法

[UKADOCのプロパティ一覧](https://github.com/ukatech/ukadoc-spec/tree/main/list/propertysystem/property-system)のうち、履歴や表示・音声設定の対応範囲を示します。下記のSETはプレイヤーへ反映する操作です。保存先は現在のセッションです。

| Property | GET | SET と制限 |
| --- | --- | --- |
| `currentghost.shelllist.index(N).menu` | hidden または空 | hidden でシェル変更メニューから除外。空で再表示。current・名前でも指定可 |
| `currentghost.mousecursor`、末尾に `.arrow`、`.hand` | 現在の上書き値 | system:arrow、cross、no、hand、grip、finger、text、move、help（各値に system: を付ける）。空で解除。バルーン・独自ファイルは対象外 |
| `currentghost.seriko.zorder` | 設定したグループ | 数値のスコープ指定に限定 |
| `currentghost.sound.index(N)` 以下 | 読み込み済み音声の状態 | playing と pause は 0/1、position は整数ミリ秒または 分:秒・時:分:秒（秒の小数部はミリ秒まで）。先頭に @ を付けると相対位置。非同期で反映 |
| `history.ghost`、balloon、headline、plugin | count、index(N) や名前から name・path・index | 読取専用。最近使った項目から作成 |
| `rateofuselist.index(N)`、`rateofuselist(名前)` | name・sakuraname・keroname、boottime・bootminute・percent と weekly・monthly 付きの各値 | 読取専用。使用時間順で先頭は0、累計・7日・30日を集計。最大約10秒のキャッシュあり |
| `pluginlist` | count、index(N) や名前から id・name・path・index | 読取専用。プラグイン独自値の取得は未対応 |
| `system.year`、month、day、dayofweek 等 | システム日時 | 読取専用。独立した calendar 名前空間は参照資料で未確認 |
| `system.power` | source、battery.percent・flag・lifetime | 読取専用。残り時間は秒、不明時は -1 |
| `system.network` | status・type・ipaddress・cost | 読取専用。ipaddress は先頭のローカルIP、全件は OnNetworkStatusChange の Reference1。cost は同イベントの Reference5 と同じ推定値で、高コスト回線は fixed、それ以外は unrestricted。実際の料金プランは不明 |

手動確認には複数シェルを持つテスト用ゴーストを使います。次の命令を1行ずつ実行し、シェル変更メニューを開き直して項目の消失と復帰を確認します。次に当たり判定の上でポインタを動かして十字と元の形の切り替えを確認します。

```text
\![set,property,currentghost.shelllist.index(0).menu,hidden]
\![set,property,currentghost.shelllist.index(0).menu,]
\![set,property,currentghost.mousecursor,system:cross]
\![set,property,currentghost.mousecursor,]
```

音声を1件再生し、`\![set,property,currentghost.sound.index(0).pause,1]` で再生位置が止まり、末尾を 0 にすると進むことを確認します。画面と実際の音による確認は別途必要です。

## 根拠未確認の✅一覧（下書き案）

✅ 115件中、備考に確認方法の記載があるもの 16件、実機未確認の明記があるもの 0件、根拠の記載がないもの 99件（うちCHANGELOGに項目名の言及があるもの 33件）。判定表の凡例行と「SakuraScript以外のUKADOC領域」節の✅1件は集計対象外。

### A. 実機未確認の明記がある✅（コード照合済み・✅維持）

- なし

実機未確認の明記は✅の定義どおりで、🟡へ下げる根拠にはならない。

### B. 根拠の記載はないがCHANGELOGに言及がある✅

- anim,clear/pause/resume/offset/add/stop,...
- animation,ID
- bind,...
- execute,resetwindowpos
- vanishbymyself
- char/line,...
- online / nouserbreak mode
- balloon repaint / move lock
- execute,resetballoonpos
- align/valign,...
- name,フォント名
- anchor font color
- noclear
- cursor / anchor style・各色
- anchor visited style・各色
- executesntp
- biff(,アカウント名)
- execute,headline,...
- raise,...
- embed,...
- teachbox / communicatebox
- open,inputbox,...
- close,inputbox,...
- close,textareabox,ID
- help / messenger / readme / terms / file
- open/save/folder/color dialog、close dialog
- surfacetest / developer / shiorirequest / errorlog
- open,backlogviewer
- execute,filewatch,...
- cancel,http/http-get/ical,...
- unload/load,shiori
- execute,weather-get,...
- SSTP/1.x

CHANGELOGの言及は出荷・修正の記録であって確認方法の根拠ではない。テスト名か実機確認の範囲を備考へ足せば✅のまま残せる。

### C. 根拠の記載もCHANGELOGの言及もない✅

- ✅
- \\
- \0`, `\h
- \1`, `\u
- 識別子
- ID
- lock/unlock,repaint
- set,alignmentondesktop/alignmenttodesktop,...
- set,scaling,...
- set,alpha,...
- \4`, `\5
- set/reset,position...
- set/reset,sticky-window...
- ID
- \n
- half
- \_n
- \c
- x,y
- set,autoscroll,...
- set,balloontimeout,...
- set,balloonwait,...
- set,serikotalk,true/false
- *
- height,数値
- shadow color/style、outline
- bold / italic / strike / underline
- default
- \w1`〜`\w9
- 時間
- 時間
- \t
- \_q`, quicksection
- syncobject の wait / set / reset
- タイトル,ID
- タイトル,OnID,r0...
- タイトル,ID1,ID2...
- ID
- ID,...
- \z
- set,choicetimeout,時間
- ID
- \e
- \-
- \a
- \+`, `\_+`, change/call ghost
- change shell / balloon
- change,calendarskin,...
- set,trayballoon,...
- set,tasktrayicon,...
- windowstate (その他) / wallpaper
- otherghosttalk / othersurfacechange
- timerraiseplugin / timernotifyplugin
- ID
- configuration / 各explorer / calendar
- dressup explorer
- picture viewer
- archive viewer
- emptyrecyclebin
- set,shioridebugmode,true/false
- ID
- %month/day/hour/minute/second
- %username`, `%selfname`, `%selfname2`, `%keroname
- %screenwidth`, `%screenheight
- %exh`, `%et`, `%wronghour
- %ms/%mz/%ml/%mc/%mh/%mt/%me/%mp/%m?
- %dms`, `%lastghostname`, `%lastobjectname
- %*

一律に🟡へ下げるのではなく、まずテスト／実機確認の記録を備考へ足せるかを確認し、足せないものだけを下げる判断材料にするための一覧。

