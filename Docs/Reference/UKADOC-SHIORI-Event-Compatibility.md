# UKADOC SHIORIイベント互換状況

> **下書き案（2026-12-23、コード照合反映済み）**: 各表に「根拠（確認方法・範囲）」列を追加。判定はコード（origin/main db7a78b）と照合し、不足記載のない🟡の一部を✅化、不足のあるものは備考に明記して🟡維持。実機未確認の明記は✅の定義どおりで、根拠列に確認範囲を書いた。

ゴーストへ送るSHIORIイベントについて、Utataneが通知する条件と、SSPとの違いをまとめています。

基準: [SHIORI Eventリスト](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html)

UKADOC掲載イベント数: 311
調査結果: ✅ 267 / 🟡 35 / ❌ 2 / ➖ 7（集計対象はUKADOC掲載311イベント。末尾の追加情報節など集計対象外の記載は含まない）

## 判定

| 記号 | 意味 | 根拠（確認方法・範囲） |
| --- | --- | --- |
| ✅ | 発生条件・Reference・応答処理を実装。実機未確認やmacOS固有差は備考に記載 | — |
| 🟡 | 発行経路はあるが、実装可能な発生条件・Reference・応答処理の一部が未対応 | — |
| ❌ | Utataneから自動発行する実装がない | — |
| ➖ | Windows固有などmacOSでは非該当、旧仕様に置き換え済み、または現行UKADOCで契約未定義 | — |

一覧には、通知される条件、Referenceの内容、応答の扱い、macOS固有の制約を記載しています。✅は基本的な通知処理への対応を示します。個別ゴーストのすべての分岐での動作確認とは区別してください。


## 起動・終了・切り替えイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnFirstBoot`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFirstBoot) | ✅ | 初回起動時に消滅回数0をReference0へ通知し、無応答ならOnBootへフォールバック | 根拠未確認（CHANGELOGに言及あり） |
| [`OnBoot`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBoot) | ✅ | 起動シェル名をReference0へ通知。OnFirstBoot・OnGhostChanged・OnGhostCalled・OnVanishedが無応答の時にフォールバックする経路に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnClose`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnClose) | ✅ | 終了理由をReference0、メニューと終了対象のscopeをReference1・2へ通知。通常終了とOnCloseAllからのフォールバックに対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnCloseAll`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCloseAll) | ✅ | アプリ終了時にuser、macOSの終了通知時にsystemをReference0へ通知。応答がない場合だけOnCloseへフォールバックし、応答があれば抑制する経路に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnGhostChanged`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostChanged) | ✅ | 切替元の本体名・終了スクリプト・ゴースト名・パスと切替先シェル名をReference0〜3・7へ通知し、無応答ならOnBootへフォールバック | 根拠未確認（CHANGELOGに言及あり） |
| [`OnGhostChanging`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostChanging) | 🟡 | 手動切替前に切替先の本体側名・manual・ゴースト名・パスをReference0〜3へ通知。無応答ならOnCloseへフォールバック。automatic理由を使う自動切替は未実装 | — |
| [`OnGhostCalled`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostCalled) | ✅ | 呼出先で呼出元の本体名・呼出スクリプト・ゴースト名・パスと呼出先シェル名をReference0〜3・7へ通知し、無応答ならOnBootへフォールバック | 根拠未確認 |
| [`OnGhostCalling`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostCalling) | 🟡 | 手動呼出時のReference0〜3を実装。automatic経路は未実装 | — |
| [`OnGhostCallComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostCallComplete) | ✅ | 呼出完了後に呼出先の本体名・起動スクリプト・ゴースト名・シェル名をReference0〜2・7へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnOtherGhostBooted`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherGhostBooted) | ✅ | 呼び出しゴーストの起動完了時、無関係な起動中ゴーストへ本体名・起動スクリプト・ゴースト名・シェル名をReference0〜2・7で通知 | 根拠未確認 |
| [`OnOtherGhostChanged`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherGhostChanged) | ✅ | 呼び出しゴーストの切替時に切替前後の本体名・ゴースト名・パス・シェル名を、メインと他の呼び出しゴーストへ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnOtherGhostClosed`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherGhostClosed) | ✅ | 呼び出しゴーストの終了後、本体名・最終スクリプト・ゴースト名・シェル名をReference0〜2・7へ通知 | 根拠未確認 |
| [`OnShellChanged`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnShellChanged) | ✅ | 切替後に現シェル名・ゴースト名・シェルパスをReference0〜2へ通知 | 根拠未確認 |
| [`OnShellChanging`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnShellChanging) | ✅ | 切替前に新旧シェル名と新シェルパスをReference0〜2へ通知 | 根拠未確認 |
| [`OnDressupChanged`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDressupChanged) | ✅ | script／userの着せ替え変更でReference0〜4を送信。複数変更は最後だけGET、それ以前はNOTIFY、100件以上はOnNotifyDressupInfoのみ。実ゴーストでの操作確認待ち | 実装確認済み・実機未確認 |
| [`OnBalloonChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBalloonChange) | ✅ | 切替後のバルーン名とフルパスをReference0〜1へ通知。メイン・呼び出しゴーストの共通イベント生成に対応 | 根拠未確認 |
| [`OnWindowStateRestore`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnWindowStateRestore) | 🟡 | macOSでアプリの非表示が解除された時にReference0=systemを通知。script・user理由の区別は未対応 | — |
| [`OnWindowStateMinimize`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnWindowStateMinimize) | 🟡 | macOSでアプリが非表示になった時にReference0=systemを通知。script・user理由の区別は未対応 | — |
| [`OnFullScreenAppMinimize`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFullScreenAppMinimize) | ✅ | 前面アプリの通常レイヤに画面全体と一致するウインドウを検出すると、シェル・バルーンを透過してReference0=fullscreenを通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnFullScreenAppRestore`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFullScreenAppRestore) | ✅ | 前面アプリの全画面ウインドウがなくなると、シェル・バルーンを再表示してReference0=fullscreenを通知 | 根拠未確認 |
| [`OnVirtualDesktopChanged`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVirtualDesktopChanged) | ✅ | macOSのactiveSpaceDidChangeでReference0=currentを通知。公開APIでSpace IDを取得できないためReference1は空 | 根拠未確認 |
| [`OnCacheSuspend`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCacheSuspend) | ✅ | 呼び出しゴーストのメニュー休止時に発行。描画・監視を停止し、通常イベントと進行中の応答を復帰まで待機 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnCacheRestore`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCacheRestore) | ✅ | 休止中の呼び出しゴーストの復帰時に発行。応答を受けて描画・イベント配送を再開（実機での長時間確認は未実施） | 実装・テスト確認済み・実機未確認 |
| [`OnInitialize`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInitialize) | ✅ | セッション開始時にNOTIFY。ゴースト・SHIORI再読込時はReference0=reload。実ゴーストの再読込確認待ち | 実装確認済み・実機未確認 |
| [`OnDestroy`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDestroy) | ✅ | 終了・SHIORI再読込前にNOTIFY、再読込時はReference0=reload。実ゴーストの再読込確認待ち | 実装確認済み・実機未確認 |
| [`OnSysResume`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSysResume) | 🟡 | macOSのスリープ復帰通知でReference0=normalを発行。自動復帰理由autoの判定は未対応 | — |
| [`OnSysSuspend`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSysSuspend) | ✅ | macOSがスリープへ入る直前にNOTIFY。実機スリープでの実動未確認 | 実装確認済み・実機未確認 |
| [`OnBasewareUpdating`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBasewareUpdating) | ✅ | Sparkleが更新をインストールする直前に旧バージョンとビルド番号を通知 | 根拠未確認 |
| [`OnBasewareUpdated`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBasewareUpdated) | ✅ | 更新後の初回起動で保存済みの旧版情報と現在版情報を通知 | 根拠未確認 |

## 入力ボックスイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnTeachStart`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTeachStart) | ✅ | TeachBoxを表示する直前にReferenceなしで通知 | 根拠未確認 |
| [`OnTeachInputCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTeachInputCancel) | ✅ | TeachBoxをキャンセルまたは閉じた時に空のReference0とReference1=cancelを通知 | 根拠未確認 |
| [`OnTeach`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTeach) | ✅ | 一連の入力をReference0から順に通知。[311応答](https://ssp.shillest.net/ukadoc/manual/spec_shiori3.html)では履歴を保持し、312応答では直前の入力を破棄して再入力。どちらも入力欄を開き直します。SHIORI/2.4以降のTEACHでは先頭をWord、続きはReference0〜7に格納 | 根拠未確認 |
| [`OnCommunicate`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCommunicate) | ✅ | 他ゴースト連携と入力Boxの両経路で送信元をReference0、本文をReference1へ通知。入力キャンセルはOnCommunicateInputCancelとして通知 | 根拠未確認 |
| [`OnCommunicateInputCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCommunicateInputCancel) | ✅ | CommunicateBoxをキャンセルまたは閉じた時に空のReference0とReference1=cancelを通知 | 根拠未確認 |
| [`OnUserInput`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUserInput) | ✅ | Onで始まらないInputBox IDの決定時にID・入力内容・補足・追加Referenceを通知 | 根拠未確認 |
| [`OnUserInputCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUserInputCancel) | ✅ | InputBoxをキャンセル・閉じた時はclose、時間切れ時はtimeoutを理由としてID・補足とともに通知 | 根拠未確認 |
| [`inputbox.autocomplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#inputbox.autocomplete) | ✅ | inputbox・teachbox・communicatebox展開時に種類とIDを通知し、バイト値1区切りの応答を重複除去してmacOS候補入力欄へ反映。実ゴーストでの操作確認は未実施 | 実装・テスト確認済み・実機未確認 |

## ダイアログボックスイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSystemDialog`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSystemDialog) | ✅ | open/save/folder/colorダイアログの決定時に種別・ID・選択パスまたはRGB値をReference0〜2へ通知。Onで始まるIDは指定イベントとして通知 | 根拠未確認 |
| [`OnSystemDialogCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSystemDialogCancel) | ✅ | open/save/folder/colorダイアログのキャンセル時に種別・IDをReference0〜1へ通知 | 根拠未確認 |
| [`OnConfigurationDialogHelp`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnConfigurationDialogHelp) | ✅ | 本体設定のヘルプボタンから現在の設定ページIDを通知 | 根拠未確認 |
| [`OnGhostTermsAccept`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostTermsAccept) | ✅ | terms.txtの利用規約ダイアログで同意した時に通知。UTF-8とShift_JISを読込 | 根拠未確認 |
| [`OnGhostTermsDecline`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGhostTermsDecline) | ✅ | terms.txtの利用規約ダイアログで拒否した時に通知 | 根拠未確認 |

## 時間イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSecondChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSecondChange) | ✅ | 毎秒Reference0〜4を通知。会話不能時もGETで送り、NOTIFYに切り替えていません | 根拠未確認（CHANGELOGに言及あり） |
| [`OnMinuteChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMinuteChange) | ✅ | 分の変化ごとにReference0〜4を通知。会話不能時は応答を無視するがSHIORIメソッドはGETのまま | 根拠未確認 |
| [`OnHourTimeSignal`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnHourTimeSignal) | ✅ | 正時後、会話可能になるまで保留してReference0〜4を通知。実時間での実動未確認 | 実装確認済み・実機未確認 |

## 消滅イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnVanishSelecting`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVanishSelecting) | ✅ | コンテンツエクスプローラまたは確認付きvanishbymyselfから、確認画面を出す前に発行。実画面での一連操作は未確認 | 実装確認済み・実機未確認 |
| [`OnVanishSelected`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVanishSelected) | ✅ | 確認後または即時vanishbymyselfで、SHIORI終了前に発行して応答スクリプトを再生。実画面での一連操作は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnVanishCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVanishCancel) | ✅ | 消滅確認をキャンセルした時に発行して応答スクリプトを再生。実画面での一連操作は未確認 | 実装確認済み・実機未確認 |
| [`OnVanishButtonHold`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVanishButtonHold) | ✅ | OnVanishSelected再生中のバルーンをダブルクリックした時にスクリプト・操作scope・タグ込みの中断文字位置を通知し、再生と消滅処理を取り消す。日本語とタグを含む位置に対応、実ゴーストでの操作確認待ち | 実装確認済み・実機未確認 |
| [`OnVanished`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVanished) | ✅ | 消滅後の切り替え先へ消滅元の本体名・最終スクリプト・ゴースト名と切替先シェル名をReference0〜2・7で通知し、無応答ならOnBootへフォールバック | 根拠未確認 |
| [`OnOtherGhostVanished`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherGhostVanished) | ✅ | 呼び出しゴーストの消滅後、他の起動中ゴーストへReference0〜2・7を発行し、204時はOnVanishedへフォールバック。実画面での一連操作は未確認 | 実装確認済み・実機未確認 |

## 選択肢イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnChoiceSelect`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnChoiceSelect) | ✅ | 通常選択肢のIDをReference0、追加引数をReference1以降へ渡す。OnChoiceSelectExが無応答の時だけ続けて発行 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnChoiceSelectEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnChoiceSelectEx) | ✅ | 選択肢ラベル・ID・追加引数をReference0以降へ通知し、応答にトークがあれば通常OnChoiceSelectを抑制。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| [`OnChoiceEnter`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnChoiceEnter) | ✅ | 選択肢への出入りでラベル・ID・追加引数を通知し、外れた時はReferenceなし。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| [`OnChoiceTimeout`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnChoiceTimeout) | ✅ | 選択肢タイムアウト時に対象スクリプト全文をReference0へ通知。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| [`OnChoiceHover`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnChoiceHover) | ✅ | 選択肢上で1秒静止した時にラベル・ID・追加引数を通知。PlayerテストでReferenceを確認 | 自動テスト（Player） |
| [`OnAnchorSelect`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnAnchorSelect) | ✅ | OnAnchorSelectExがスクリプトを返さない場合のみアンカーIDをReference0へ通知。メイン・呼び出しゴーストの両経路で対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnAnchorSelectEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnAnchorSelectEx) | ✅ | アンカーの表示ラベル・ID・追加引数をReference0以降へ通知し、非空応答時はOnAnchorSelectを抑止。応答は割り込み再生 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnAnchorEnter`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnAnchorEnter) | ✅ | アンカーへの出入りでラベル・ID・追加引数を通知し、外れた時はReferenceなし。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| [`OnAnchorHover`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnAnchorHover) | ✅ | アンカー上で1秒静止した時にラベル・ID・追加引数を通知。PlayerテストでReferenceを確認 | 自動テスト（Player） |

## サーフェスイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSurfaceChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSurfaceChange) | ✅ | surface変更をNOTIFYで送り、本体・相方IDと変更キャラクターのID・サーフェス番号・画像幅・高さを通知。追加scope・倍率に対応、実ゴーストでの通知確認待ち | 実装確認済み・実機未確認 |
| [`OnSurfaceRestore`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSurfaceRestore) | ✅ | SSP同様、バルーン消去15秒後に、その時点の現在surfaceをReference0〜1へ通知。待機中に次の会話が始まった場合は通知を取り消します。ゴースト側が標準イベントを無効にしている場合は、SHIORI側で独自に復帰することがあります | 根拠未確認 |
| [`OnOtherSurfaceChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherSurfaceChange) | ✅ | set,othersurfacechangeを有効にしたゴーストへ、他ゴーストの本体名・Sakura名・scope・新旧surface・矩形をReference0〜5で通知 | 根拠未確認 |

## マウスイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnMouseClick`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseClick) | ✅ | Reference0〜6を通知。OnMouseUpが無応答の場合だけ発行する応答規則に対応 | 根拠未確認 |
| [`OnMouseClickEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseClickEx) | ✅ | 中・拡張ボタンのクリックをボタン名付きReference0〜6で通知。OnMouseUpExが無応答の場合だけ発行する応答規則に対応 | 根拠未確認 |
| [`OnMouseDoubleClick`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseDoubleClick) | ✅ | 左・右ボタンのダブルクリックをReference0〜6で通知。OnMouseUpの応答では抑止されないことを含めて自動テスト済み | 根拠未確認 |
| [`OnMouseDoubleClickEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseDoubleClickEx) | ✅ | 中・拡張ボタンのダブルクリックをボタン名付きReference0〜6で通知。OnMouseUpExの応答では抑止されないことを含めて自動テスト済み | 根拠未確認 |
| [`OnMouseMultipleClick`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseMultipleClick) | ✅ | 左・右ボタンの3連打以上を回数付きReference0〜7で通知。無応答時は奇数回をClick、偶数回をDoubleClickへ戻し、OnMouseUp応答時は通常Clickへのフォールバックだけを抑止する規則に対応 | 根拠未確認 |
| [`OnMouseMultipleClickEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseMultipleClickEx) | ✅ | 中・拡張ボタンの3連打以上を回数付きReference0〜7で通知。無応答時は通常のClickEx／DoubleClickExへ戻し、OnMouseUpEx応答時は通常ClickExへのフォールバックだけを抑止する規則に対応 | 根拠未確認 |
| [`OnMouseUp`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseUp) | ✅ | 左・右ボタンが放された時にReference0〜6を通知。応答があれば後続の通常OnMouseClickだけを抑止する規則に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnMouseUpEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseUpEx) | ✅ | 中・拡張ボタンが放された時にボタン名付きReference0〜6で通知。応答があれば後続の通常OnMouseClickExだけを抑止する規則に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnMouseDown`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseDown) | ✅ | 左・右ボタンが押された時に座標・scope・collision・button・入力種別を通知。入力からSHIORI変換まで自動テスト済み | 根拠未確認 |
| [`OnMouseDownEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseDownEx) | ✅ | 中・拡張ボタンが押された時にボタン名付きReference0〜6で通知。入力経路とSHIORI変換に対応 | 根拠未確認 |
| [`OnMouseMove`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseMove) | 🟡 | 移動量がcollision別の閾値を超えた時にReference0〜6を通知。SSPの全移動通知とは頻度が異なります | — |
| [`OnMouseWheel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseWheel) | 🟡 | 座標・wheel量・scope・collision・button・入力種別を通知。gestureフォールバックは未対応 | — |
| [`OnMouseEnterAll`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseEnterAll) | ✅ | キャラクターウインドウへ入った時に座標・scope・collision・入力種別をReference0〜6へ通知。入力からSHIORI変換まで自動テスト済み | 根拠未確認 |
| [`OnMouseLeaveAll`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseLeaveAll) | ✅ | キャラクターウインドウから出た時に直前のcollisionと座標をReference0〜6へ通知。入力からSHIORI変換まで自動テスト済み | 根拠未確認 |
| [`OnMouseEnter`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseEnter) | 🟡 | 当たり判定へ入った時に座標・scope・collision・入力種別をReference0〜6へ通知。マウス以外の入力種別は未対応 | — |
| [`OnMouseLeave`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseLeave) | 🟡 | 当たり判定から出た時に直前のcollisionと座標をReference0〜6へ通知。マウス以外の入力種別は未対応 | — |
| [`OnMouseDragStart`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseDragStart) | 🟡 | 2px以上のキャラクター移動ドラッグ開始時にReference0〜6を通知。左ボタン以外のドラッグは未対応 | — |
| [`OnMouseDragEnd`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseDragEnd) | 🟡 | キャラクター移動ドラッグ終了時にReference0〜6を通知。左ボタン以外のドラッグは未対応 | — |
| [`OnMouseHover`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseHover) | ✅ | キャラクター上でマウス移動が1秒止まった時にReference0〜6を通知。入力からSHIORI変換まで自動テスト済み | 根拠未確認 |
| [`OnMouseGesture`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMouseGesture) | 🟡 | 右ボタンまたはホイールの8方向ドラッグと終了を、scope・現在位置／開始位置・各collision・角度とともに通知。circle.cw／circle.ccwは未対応 | — |

## ゲームパッドイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnGamepadButtonDown`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGamepadButtonDown) | 🟡 | GameControllerのボタン押下を、パッド番号とSSPのボタン名で全ゴーストへ通知。extendedGamepadのみ対応でボタンは固定14種（LT/RTは軸として通知）、microGamepad等は未対応 | — |
| [`OnGamepadButtonUp`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGamepadButtonUp) | 🟡 | GameControllerのボタン解放を、パッド番号とSSPのボタン名で全ゴーストへ通知。extendedGamepadのみ対応でボタンは固定14種（LT/RTは軸として通知）、microGamepad等は未対応 | — |
| [`OnGamepadAxisMove`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGamepadAxisMove) | 🟡 | GameControllerの左右スティックとトリガーの変化を、0.08のデッドゾーン付きで全ゴーストへ通知。通知頻度はGameControllerに従う。extendedGamepadのみ対応でボタンは固定14種（LT/RTは軸として通知）、microGamepad等は未対応 | — |
| [`OnGamepadConnected`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGamepadConnected) | ✅ | GameController接続時と起動時の接続済みコントローラを0始まり番号で全ゴーストへ通知。実機未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnGamepadDisconnected`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnGamepadDisconnected) | ✅ | GameController切断時に割当済みパッド番号を全ゴーストへ通知。実機未確認 | 実装・テスト確認済み・実機未確認 |

## バルーンイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnBalloonBreak`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBalloonBreak) | ✅ | 通常トークを別のトークが置き換える時に、再生中スクリプト・scope・タグ込みの中断文字位置を通知。日本語・エスケープ・翻訳・埋め込み／割り込み応答に対応。補助文字・結合文字のSSPとの数え方の照合と、実ゴーストでの操作確認待ち | 実装確認済み・実機未確認 |
| [`OnBalloonClose`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBalloonClose) | ✅ | 再生完了後にユーザーがバルーンをクリックして閉じた時、表示スクリプトをReference0へ通知。Playerテストで確認 | 自動テスト／自動テスト（Player） |
| [`OnBalloonTimeout`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBalloonTimeout) | ✅ | 選択肢のないバルーンが表示期限で閉じる時、スクリプトと残り時間0を通知。Playerテストで確認 | 自動テスト／自動テスト（Player） |

## トレイバルーンイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnTrayBalloonClick`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTrayBalloonClick) | ✅ | set,trayballoonをmacOSのメニューバーポップオーバーとして表示し、ポップオーバーまたはステータスアイコンのクリック時にタイトルと本文を通知 | 根拠未確認 |
| [`OnTrayBalloonTimeout`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTrayBalloonTimeout) | ✅ | メニューバーポップオーバーが指定時間で閉じた時にタイトルと本文を通知。指定時間はSSP互換で10〜30秒に制限 | 根拠未確認 |

## インストールイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnInstallBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallBegin) | ✅ | NARインストール開始前にReferenceなしで発行。実機でのゴースト応答は未確認 | 実装確認済み・実機未確認 |
| [`OnInstallComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallComplete) | ✅ | 各NARの`OnInstallCompleteEx`に応答がない場合、識別子・主項目名・同梱項目名をReference0〜2へ入れて発行。実機応答は未確認 | 実装確認済み・実機未確認 |
| [`OnInstallCompleteEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallCompleteEx) | ✅ | 各NARのインストール後、識別子・名前・インストール先絶対パスをバイト値1区切りでReference0〜2へ通知。実機応答は未確認 | 実装確認済み・実機未確認 |
| [`OnInstallCompleteAll`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallCompleteAll) | ✅ | 複数NARがすべて成功した場合、各完了通知の後に全項目をバイト値1区切りで通知。実機応答は未確認 | 実装確認済み・実機未確認 |
| [`OnInstallFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallFailure) | ✅ | 静的照合ではNARインストール失敗理由をReference0へ通知。実行経路は未確認 | 実装確認済み・実機未確認 |
| [`OnInstallRefuse`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallRefuse) | ✅ | `install.txt`のaccept対象が起動していない場合、対象名・識別子・項目名をReference0〜2へ通知して拒否。実機応答は未確認 | 実装確認済み・実機未確認 |
| [`OnInstallReroute`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInstallReroute) | ✅ | accept対象が呼び出しゴーストとして起動中なら元ゴーストへ通知し、以降の完了イベントを対象へ転送。実機応答は未確認 | 実装確認済み・実機未確認 |

## ファイルドロップイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnFileDropping`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFileDropping) | ✅ | ファイルドラッグ進入時に先頭ファイルのパスとscopeをReference0〜1へ通知。サーフェス入力からの経路とイベント生成に対応 | 根拠未確認 |
| [`OnFileDropped`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFileDropped) | ➖ | 旧仕様のため対象外。複数項目とMIME typeを扱えるOnFileDrop2を発行 | — |
| [`OnFileDrop`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFileDrop) | ✅ | OnFileDrop2とOnFileDropExが無応答の場合、ファイルごとにパス・scope・MIME typeをReference0〜2へ通知。順序と複数応答に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnFileDropEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFileDropEx) | ✅ | OnFileDrop2が無応答の場合に同じReferenceで問い合わせる。旧イベントからの応答があれば既定アプリを開かない。順序・重複防止に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnFileDrop2`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnFileDrop2) | ✅ | 全ファイル／ディレクトリのパスとMIME typeをバイト値1区切りでReference0・2へ、scopeをReference1へ通知。複数項目の順序とMIME判定に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnMediaPlayerOpen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMediaPlayerOpen) | ✅ | `OnFileDrop2`未応答の音声・動画を既定アプリで開いた後、同じReferenceで通知。実機応答は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnPictureViewerOpen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnPictureViewerOpen) | ✅ | `OnFileDrop2`未応答の画像を既定アプリで開いた後、同じReferenceで通知。実機応答は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnArchiveViewerOpen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnArchiveViewerOpen) | ✅ | `OnFileDrop2`未応答の一般アーカイブを既定アプリで開いた後、同じReferenceで通知。NARはインストールを優先。実機応答は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnOtherObjectDropping`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherObjectDropping) | ➖ | Windows Shellの仮想オブジェクトを表すイベント。macOSのファイル・URL・テキストDnDは各専用イベントで処理 | — |
| [`OnOtherObjectDropped`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherObjectDropped) | ➖ | Windows Shellの仮想オブジェクトを表すイベント。macOSのファイル・URL・テキストDnDは各専用イベントで処理 | — |
| [`OnDirectoryDrop`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDirectoryDrop) | ✅ | ドロップされた各ディレクトリについてパスとscopeをReference0〜1へ個別通知。混在する複数項目に対応 | 根拠未確認 |
| [`OnWallpaperChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnWallpaperChange) | ✅ | 画像をサーフェスへドロップして全macOS画面の壁紙変更に成功した時に画像パスを通知 | 根拠未確認 |
| [`OnUpdatedataCreating`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdatedataCreating) | 🟡 | `createupdatedata`による更新定義生成の直前にReferenceなしで通知。フォルダD&Dからの作成UIは未実装 | — |
| [`OnUpdatedataCreated`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdatedataCreated) | ✅ | 更新定義生成成功後にReferenceなしで通知。実機応答は未確認 | 実装確認済み・実機未確認 |
| [`OnNarCreating`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNarCreating) | 🟡 | `createnar`実行直前にinstall.txt由来の名前、出力絶対パス、識別子をReference0〜2へ通知。フォルダD&Dからの作成UIは未実装 | — |
| [`OnNarCreated`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNarCreated) | ✅ | NAR作成成功後に同じReference0〜2を通知。実機応答は未確認 | 実装確認済み・実機未確認 |

## URLドロップイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnURLDragDropping`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnURLDragDropping) | 🟡 | Web URLがサーフェスへ重なった時にURLとscopeを通知。受入可否の詳細判定は未実装 | — |
| [`OnURLDropping`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnURLDropping) | ✅ | Web URLがサーフェスへドロップされた時にURLとscopeを通知。NARの取得とwebcal/webcalsからのカレンダー購読に対応。一般のURLはゴースト側の処理を優先 | 実装確認済み・実機未確認 |
| [`OnURLDropped`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnURLDropped) | ✅ | NARのダウンロード完了後・インストール直前にローカルパス・元URL・scopeを通知。実ネットワークでの確認は未実施 | 実装確認済み・実機未確認 |
| [`OnURLDropFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnURLDropFailure) | ✅ | NAR取得失敗時に空のローカルパス、timeout・HTTP status・fileio、元URL、scopeをReference0〜3へ通知。実ネットワークでの確認は未実施 | 実装確認済み・実機未確認 |
| [`OnURLQuery`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnURLQuery) | 🟡 | URL・scope・推定MIME type・nar/ical/unknownを通知。webcal/webcalsはicalとして扱い、スクリプト応答時はゴースト側の処理を優先。feed・homeurlの自動判定は今後の対応項目 | — |
| [`OnXUkagakaLinkOpen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnXUkagakaLinkOpen) | ✅ | `x-ukagaka-link`をOSへ登録。eventはghost指定を本体名・キャラクター名と照合し、URLデコード済みinfoをメイン／呼び出しゴーストへ通知。installはNAR取得、homeurlは更新定義取得後のインストールへ接続 | 根拠未確認 |

## ネットワーク更新イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnUpdateProcessExec`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateProcessExec) | ✅ | 更新指示時にmanual・auto・scriptを通知し、応答スクリプトがあれば標準更新を中止 | 根拠未確認 |
| [`OnUpdateBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateBegin) | ✅ | ゴースト名・フルパス・ghost・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateReady`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateReady) | ✅ | 更新対象の最終番号・ファイル名一覧・ghost・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateComplete) | ✅ | none／changed・変更ファイル一覧・ghost・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateFailure) | ✅ | 分類した失敗理由・失敗ファイル・ghost・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdate.OnDownloadBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdate.OnDownloadBegin) | ✅ | 取得前にファイル名・0始まり番号・最終番号・ghost・更新理由をReference0〜4へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdate.OnMD5CompareBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdate.OnMD5CompareBegin) | ✅ | 照合前にファイル名・期待値・実測MD5・ghost・更新理由をReference0〜4へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdate.OnMD5CompareComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdate.OnMD5CompareComplete) | ✅ | MD5一致時にファイル名・期待値・実測値・ghost・更新理由をReference0〜4へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdate.OnMD5CompareFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdate.OnMD5CompareFailure) | ✅ | MD5不一致時にファイル名・期待値・実測値・ghost・更新理由をReference0〜4へ通知して更新を中断 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdateOtherBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOtherBegin) | ✅ | ゴースト以外の更新開始時に名前・フルパス・対象種別・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateOtherReady`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOtherReady) | ✅ | 更新対象の最終番号・ファイル名一覧・対象種別・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateOtherComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOtherComplete) | ✅ | none／changed・変更ファイル一覧・対象種別・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateOtherFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOtherFailure) | ✅ | 分類した失敗理由・失敗ファイル・対象種別・更新理由をReference0・1・3・4へ通知 | 根拠未確認 |
| [`OnUpdateOther.OnDownloadBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOther.OnDownloadBegin) | ✅ | 取得前にファイル名・0始まり番号・最終番号・対象種別・更新理由をReference0〜4へ通知 | 根拠未確認 |
| [`OnUpdateOther.OnMD5CompareBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOther.OnMD5CompareBegin) | ✅ | 照合前にファイル名・期待値・実測MD5・対象種別・更新理由をReference0〜4へ通知 | 根拠未確認 |
| [`OnUpdateOther.OnMD5CompareComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOther.OnMD5CompareComplete) | ✅ | MD5一致時に期待値・実測値・対象種別・更新理由をReference1〜4へ通知 | 根拠未確認 |
| [`OnUpdateOther.OnMD5CompareFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateOther.OnMD5CompareFailure) | ✅ | MD5不一致時に期待値・実測値・対象種別・更新理由をReference1〜4へ通知して更新を中断 | 根拠未確認 |
| [`OnUpdateCheckComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateCheckComplete) | ✅ | 更新チェック成功時にnone／changed・対象ファイル一覧・対象種別・Reference4=scriptを通知 | 根拠未確認 |
| [`OnUpdateCheckFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateCheckFailure) | ✅ | 更新チェック失敗時に分類した失敗理由とReference4=scriptを通知 | 根拠未確認 |
| [`OnUpdateResult`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateResult) | ✅ | 複数対象の名前・種別・成否・件数または失敗理由・失敗パスを順番どおりReference0以降へ集約し、Exが無応答の時に通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdateResultEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateResultEx) | ✅ | 複数対象の名前・種別・成否・件数または失敗理由・失敗パスを順番どおりReference0以降へ集約して通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdateCheckResult`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateCheckResult) | ✅ | 複数対象の更新チェック結果を順番どおりReference0以降へ集約し、Exが無応答の時に通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdateCheckResultEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateCheckResultEx) | ✅ | 複数対象の更新チェック結果を順番どおりReference0以降へ集約して通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnUpdateResultExplorer`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnUpdateResultExplorer) | ✅ | コンテンツエクスプローラからの単体・一括更新と修復の結果を旧形式でReference0以降へ集約して通知 | 根拠未確認 |

## 時計合わせイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSNTPBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSNTPBegin) | ✅ | 時計合わせ開始時に接続先サーバをReference0へ通知。共通イベント生成に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnSNTPCompareEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSNTPCompareEx) | ✅ | 取得時刻・ローカル時刻・符号付き秒差／ミリ秒差をReference0〜4へ通知。時刻比較とイベント生成に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnSNTPCompare`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSNTPCompare) | ✅ | CompareExが無応答の時に従来形式へフォールバックし、絶対値の秒差／ミリ秒差を通知。時刻比較とイベント生成に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnSNTPCorrectEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSNTPCorrectEx) | ❌ | `\6`の要求は受理するが、macOSのシステム時刻を実際に補正する経路がなく、成功イベントは発行されない | — |
| [`OnSNTPCorrect`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSNTPCorrect) | ❌ | OnSNTPCorrectExからのフォールバック処理はあるが、実補正の成功経路がないため発行されない | — |
| [`OnSNTPFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSNTPFailure) | ✅ | HTTP接続・応答・Date解析の失敗時に接続先サーバをReference0へ通知。共通イベント生成に対応 | 根拠未確認（CHANGELOGに言及あり） |

## メールチェックイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnBIFFBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBIFFBegin) | ✅ | biffコマンドによるPOP3メールチェック開始時に設定アカウント名を通知 | 根拠未確認 |
| [`OnBIFFComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBIFFComplete) | 🟡 | POP3 STAT成功時に通数・総バイト数・アカウント名・前回との差分を通知。LIST・UIDL・ヘッダ一覧は空欄 | — |
| [`OnBIFF2Complete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBIFF2Complete) | ✅ | 新着がありOnBIFFCompleteが無応答だった場合に通数・総バイト数・アカウント名を通知 | 根拠未確認 |
| [`OnBIFFFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBIFFFailure) | ✅ | POP3設定不足・接続・認証・応答解析失敗を理由とアカウント名付きで通知 | 根拠未確認 |

## ヘッドライン/RSSセンスイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnHeadlinesenseBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnHeadlinesenseBegin) | ✅ | HEADLINE取得開始時にサイト名とURLをReference0〜1へ通知 | 根拠未確認 |
| [`OnHeadlinesense.OnFind`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnHeadlinesense.OnFind) | ✅ | 取得項目ごとにサイト名・URL・phase・サニタイズ済み見出しをReference0〜3へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnHeadlinesenseComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnHeadlinesenseComplete) | ✅ | 取得成功かつ更新なしの場合にReference0=no updateを通知 | 根拠未確認 |
| [`OnHeadlinesenseFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnHeadlinesenseFailure) | ✅ | 取得失敗時はcan't download、解析失敗時はcan't analyzeをReference0へ通知 | 根拠未確認 |
| [`OnRSSBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRSSBegin) | ✅ | サイト名・URLを通知し、無応答時はOnHeadlinesenseBeginへフォールバック | 根拠未確認 |
| [`OnRSSComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRSSComplete) | ✅ | フィード情報とSSP形式日時を通知。同一内容の再取得はReference0=no updateとし、無応答時はOnHeadlinesense.OnFind／Completeへフォールバック。指紋判定に対応 | 根拠未確認 |
| [`OnRSSFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRSSFailure) | ✅ | can't download／can't analyzeを通知し、無応答時はOnHeadlinesenseFailureへフォールバック | 根拠未確認 |

## カレンダーイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnScheduleTodayNotify`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnScheduleTodayNotify) | ✅ | 予定の追加・編集・削除・取り込みや日付変更で今日の予定が変化した時、全起動ゴーストへNOTIFY | 根拠未確認（CHANGELOGに言及あり） |
| [`OnSchedule5MinutesToGo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSchedule5MinutesToGo) | ✅ | 時刻指定予定の5分前にReference0〜3へtype/caption/subtitle/scriptを通知。アプリが停止中だった期間の追跡はしません | 根拠未確認（CHANGELOGに言及あり） |
| [`OnScheduleRead`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnScheduleRead) | 🟡 | カレンダー詳細の「予定を読む」からReference0〜3を通知。スキンアイコンのホバー読み上げは未実装 | — |
| [`OnSchedulesenseBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSchedulesenseBegin) | 🟡 | 内蔵iCalendarセンサの読み込み開始時にReference0へファイル名、Reference1へURLを全起動ゴーストへ通知。外部calendar pluginは未対応 | — |
| [`OnSchedulesenseComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSchedulesenseComplete) | ✅ | iCalendar読み込み完了時にReference0へ名前、Reference1へ件数を通知 | 根拠未確認 |
| [`OnSchedulesenseFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSchedulesenseFailure) | ✅ | iCalendarの解析・ファイル入出力失敗時にcan't analyzeまたはcan't downloadをReference0、センサ名をReference1へ全起動ゴーストへ通知 | 根拠未確認 |
| [`OnSchedulepostBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSchedulepostBegin) | ✅ | iCalendar書き出し開始時にReference0=iCalendarで通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnSchedulepostComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSchedulepostComplete) | ✅ | iCalendar書き出し成功時にReference0=iCalendarで通知。キャンセル・失敗時は完了イベントを発行しません | 根拠未確認 |

## SSTPイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSSTPBreak`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSSTPBreak) | 🟡 | nobreakなしの新しいSSTPが再生中SSTPを中断する際に、実際の再生スクリプト・scope・タグ込みの中断文字位置を通知。予約中・完了済み・通常会話と区別するテスト済み。SSTP以外からの中断経路と、補助文字・結合文字のSSPとの数え方の照合は未完了 | — |
| [`OnSSTPBlacklisting`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSSTPBlacklisting) | ➖ | UKADOCではMateria専用の送信元ブラックリストイベントであり、SSP互換対象外 | — |

## その他通信イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnExecuteHTTPComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPComplete) | ✅ | 取得成功時に小文字のメソッド・識別ID・URL・本文または保存先・HTTPコード・Cookie・全ヘッダをReference0〜6へ通知。標準／独自イベントIDに対応 | 根拠未確認 |
| [`OnExecuteHTTPFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPFailure) | ✅ | HTTPステータス、timeout、fileio、artificial、toomanyredirect等をReference4へ入れ、Completeと同じReference0〜6で通知 | 根拠未確認 |
| [`OnExecuteHTTPProgress`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPProgress) | ✅ | progress-notify指定時に受信済みバイト数と期待総量をデータ受信ごとに通知 | 根拠未確認 |
| [`OnExecuteHTTPStreaming`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPStreaming) | ✅ | streaming指定時に改行単位の受信データを通知 | 根拠未確認 |
| [`OnExecuteHTTPSSLInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPSSLInfo) | 🟡 | HTTPS通信のTLSバージョン・暗号スイート・証明書概要をURLSession metricsから通知。証明書日時は空欄 | — |
| [`OnExecuteICalComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteICalComplete) | ✅ | ical-get／ical-postで取得したiCalendarを解析し、カレンダー情報とVEVENTをReference列へ通知。主要フィールド、期間指定・繰り返し展開・件数制限に対応。RRULEの対応範囲はSakuraScript表を参照 | 根拠未確認 |
| [`OnExecuteICalFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteICalFailure) | ✅ | iCalendarの通信・HTTP・解析失敗をHTTP系と同じReference形式で通知 | 根拠未確認 |
| [`OnExecuteICalProgress`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteICalProgress) | ✅ | --progress-notify指定時にiCalendar取得の進捗を通知 | 根拠未確認 |
| [`OnExecuteICal_SSLInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteICal_SSLInfo) | ✅ | HTTPSでiCalendarを取得した時にTLS情報を通知 | 根拠未確認 |
| [`OnExecuteRSSComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteRSSComplete) | ✅ | RSS各項目をタイトル・URL・SSP形式日時・作者・要約のバイト値1区切りでReference0以降へ通知。標準／独自イベントIDに対応 | 根拠未確認 |
| [`OnExecuteRSSFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteRSSFailure) | ✅ | 解析失敗はReference4=parse、通信失敗はHTTPと同じReference0〜6で通知。標準／独自イベントIDに対応 | 根拠未確認 |
| [`OnExecuteRSS_SSLInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteRSS_SSLInfo) | 🟡 | HTTPSのRSS取得時にHTTPと同じTLS情報を通知。証明書日時は空欄 | — |
| [`OnExecuteScheduleComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteScheduleComplete) | ✅ | schedule-add／schedule-deleteで共有予定表への登録・削除が完了した時に操作種別とUIDを通知 | 根拠未確認 |
| [`OnExecuteScheduleFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteScheduleFailure) | ✅ | schedule-add／schedule-deleteの入力不正・対象なしを理由とUID付きで通知 | 根拠未確認 |
| [`OnExecuteScheduleGetComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteScheduleGetComplete) | ✅ | schedule-getで共有予定表をiCalendarと同じReference形式で通知。期間指定と繰り返し展開、複数日予定の発生日を返す | 根拠未確認 |
| [`OnExecuteFileWatchChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteFileWatchChange) | ✅ | filewatchで指定したファイルまたはディレクトリの作成・更新・削除をdebounce後に通知 | 根拠未確認 |
| [`OnExecuteFileWatchFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteFileWatchFailure) | ✅ | filewatchの監視先ディレクトリがない場合や監視を継続できない場合に理由を通知 | 根拠未確認 |
| [`OnExecuteWebSocketOpen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteWebSocketOpen) | ✅ | HTTP 101成立後にReference0〜2を発行 | 根拠未確認 |
| [`OnExecuteWebSocketReceive`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteWebSocketReceive) | ✅ | text/binary opcodeと本文またはBase64をReference0〜3へ発行 | 根拠未確認 |
| [`OnExecuteWebSocketReconnect`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteWebSocketReconnect) | ✅ | WebSocket受信失敗後の自動再接続を最大5回行い、試行回数を通知 | 根拠未確認 |
| [`OnExecuteWebSocketClose`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteWebSocketClose) | ✅ | 正常終了、明示的なclose、ユーザー中断時にclose codeまたはuserbreakを通知。異常切断時は再接続へ移行 | 根拠未確認 |
| [`OnExecuteWebSocketFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteWebSocketFailure) | ✅ | 接続・受信エラーから最大5回の自動再接続に失敗した時にreconnect failedを通知 | 根拠未確認 |
| [`OnExecuteWebSocket_SSLInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteWebSocket_SSLInfo) | 🟡 | wss接続のTLSバージョンと暗号スイートを通知。証明書subject・issuerは空欄 | — |
| [`OnPingComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnPingComplete) | 🟡 | ping完了を通知するがReference1の送信元アドレスとReference2以降の1応答1Reference構造が未対応 | — |
| [`OnPingProgress`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnPingProgress) | ✅ | pingの応答行ごとに指定イベントID・ホスト・応答番号・解析した遅延を通知 | 根拠未確認 |
| [`OnNSLookupComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNSLookupComplete) | ✅ | nslookup成功時に指定イベント名・ホスト・lookup/reverse・結果をReference0〜3へ通知。executeタグのコマンド解析とイベント生成に対応 | 根拠未確認 |
| [`OnNSLookupFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNSLookupFailure) | ✅ | nslookup失敗時に指定イベント名・ホスト・lookup/reverseをReference0〜2へ通知し、不要なReference3は付けない | 根拠未確認 |

## イベント送信失敗イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnRaisePluginFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRaisePluginFailure) | ✅ | raisepluginの対象未発見・無効・非200・実行例外時に、理由・対象・イベント・元Referenceを通知し、応答スクリプトを反映 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnNotifyPluginFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyPluginFailure) | ✅ | notifypluginの対象未発見・無効・非200・実行例外時に、理由・対象・イベント・元ReferenceをNOTIFY相当で通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnRaiseOtherFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRaiseOtherFailure) | 🟡 | raiseotherの宛先がない時はnotfound、宛先SHIORIが204の時は204をReference0へ入れ、宛先・イベントID・元Referenceとともに送信元へ通知。全ゴースト宛ての複数結果列挙は未対応 | — |
| [`OnNotifyOtherFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyOtherFailure) | 🟡 | notifyotherの宛先がない時にnotfoundをReference0へ入れ、宛先・イベントID・元Referenceとともに送信元へ通知。全ゴースト宛ての複数結果列挙は未対応 | — |

## 見切れ・重なりイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnMoveComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMoveComplete) | ✅ | ID付きの移動の結果、終了位置、残りの移動量、経過時間を通知。IDがOnで始まる場合はそのIDをイベント名に使う。同期移動はNOTIFYの処理後にスクリプトを再開し、非同期移動はGETの応答を再生する | 根拠未確認 |
| [`OnOverlap`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOverlap) | ✅ | 同一ゴースト内の重なりの変化時に現在と直前のscope組、関与する移動中のscopeと移動IDを通知 | 根拠未確認 |
| [`OnOtherOverlap`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherOverlap) | ✅ | 呼び出しゴーストを含む重なりの変化時に現在と直前のSakura名/scope組、関与する移動中のSakura名/scopeと受信側ゴーストの移動IDを通知 | 根拠未確認 |
| [`OnOffscreen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOffscreen) | ✅ | 画面の作業領域からの見切れが変化した時に現在と直前のscope一覧、関与する移動中のscopeと移動IDを通知 | 根拠未確認 |
| [`OnOtherOffscreen`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherOffscreen) | ✅ | 呼び出しゴーストを含む見切れの変化時に現在と直前のSakura名/scope一覧、関与する移動中のSakura名/scopeと受信側ゴーストの移動IDを通知 | 根拠未確認 |

SakuraScriptによる時間指定の移動中は約100ミリ秒ごとと移動終了時、通常は1秒ごとに重なりと見切れを判定します。一般設定の「ウィンドウ表示」で通知を制御できます。`--option=force-overlap-events` を指定した移動中は、そのゴーストへの通知を有効にします。

## ネットワーク状態イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnNetworkHeavy`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNetworkHeavy) | 🟡 | SakuraScriptのHTTP/RSS要求が設定時間でタイムアウトした時、設定秒数と経過秒数を通知。HEADLINEや更新通信は未接続 | — |
| [`OnNetworkStatusChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNetworkStatusChange) | ✅ | Network.frameworkで起動時と接続状態変化時にonline/offline・IP一覧・wifi/ethernet/cellular等・従量制状態を通知。通信速度は0 | 根拠未確認（CHANGELOGに言及あり） |

## OS状態イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnScreenSaverStart`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnScreenSaverStart) | ✅ | macOS分散通知でスクリーンセーバ開始を検出。名称は固定、実行ファイルと待ち時間は空欄 | 根拠未確認 |
| [`OnScreenSaverEnd`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnScreenSaverEnd) | ✅ | macOS分散通知でスクリーンセーバ終了を検出。名称は固定、実行ファイルと待ち時間は空欄 | 根拠未確認 |
| [`OnSessionLock`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSessionLock) | ✅ | macOSユーザーセッションが非アクティブになった時に通知。実機ロックでの実動未確認 | 実装確認済み・実機未確認 |
| [`OnSessionUnlock`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSessionUnlock) | ✅ | macOSユーザーセッションが再びアクティブになった時に通知。実機ロック解除での実動未確認 | 実装確認済み・実機未確認 |
| [`OnSessionDisconnect`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSessionDisconnect) | ✅ | macOSユーザーセッションが非アクティブになった時にLockと併せて通知。簡易ユーザー切替と画面ロックを区別しません | 根拠未確認 |
| [`OnSessionReconnect`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSessionReconnect) | ✅ | macOSユーザーセッションがアクティブへ戻った時にUnlockと併せて通知。簡易ユーザー切替と画面ロックを区別しません | 根拠未確認 |
| [`OnCPULoadHigh`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCPULoadHigh) | ✅ | OS全体のCPU使用率が80%以上で5秒間隔3回続いた時に現在率をReference0へ通知。状態遷移テストで確認 | 自動テスト／自動テスト（状態遷移） |
| [`OnCPULoadLow`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCPULoadLow) | ✅ | CPU High通知後に使用率が60%未満へ戻った時、現在率をReference0へ通知。状態遷移テストで確認 | 自動テスト／自動テスト（状態遷移） |
| [`OnMemoryLoadHigh`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMemoryLoadHigh) | ✅ | VM統計のメモリ使用率が80%以上で5秒間隔3回続いた時に現在率をReference0へ通知。状態遷移テストで確認 | 自動テスト／自動テスト（状態遷移） |
| [`OnMemoryLoadLow`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMemoryLoadLow) | ✅ | Memory High通知後に使用率が60%未満へ戻った時、現在率をReference0へ通知。状態遷移テストで確認 | 自動テスト／自動テスト（状態遷移） |
| [`OnDisplayChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDisplayChange) | ✅ | 起動時NOTIFY、画面構成・ウインドウモード・コンテナ表示領域の変更時GETで、そのゴーストの表示領域のbpp・幅・高さを通知。共有／個別ウインドウの通知先と生成処理に対応、実機での画面変更確認待ち | 実装確認済み・実機未確認 |
| [`OnDisplayHandover`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDisplayHandover) | ✅ | シェル位置の初期化時と別スクリーンへの移動時に、scopeと移動前後の画面座標・色深度・主画面フラグを通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnDisplayChangeEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDisplayChangeEx) | ✅ | 起動時init/NOTIFY、画面構成・ウインドウモード・コンテナ表示領域の変更時update/GET。上原点の画面矩形・色深度・プライマリ判定を通知し、末尾はunknown,0。ウインドウモード中は実モニター変更を通知せず、コンテナの最終レイアウトを通知。配送・重複抑止に対応、実機確認待ち | 実装確認済み・実機未確認 |
| [`OnDisplayPowerStatus`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDisplayPowerStatus) | ✅ | macOSのスリープ直前に0、復帰時に1を通知。単独ディスプレイの電源断は検出しません | 根拠未確認 |
| [`OnBatteryNotify`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBatteryNotify) | ✅ | 起動時と30秒ごとの状態変化時に残量・残り分数・給電状態・状態フラグを通知。バッテリーなしもno_batteryとして通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnBatteryLow`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBatteryLow) | ✅ | 残量が33%以下へ遷移した時にOnBatteryNotifyと同じReferenceを通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnBatteryCritical`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBatteryCritical) | ✅ | 残量が5%以下へ遷移した時にOnBatteryNotifyと同じReferenceを通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnBatteryChargingStart`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBatteryChargingStart) | ✅ | 充電状態への遷移時にOnBatteryNotifyと同じReferenceを通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnBatteryChargingStop`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBatteryChargingStop) | ✅ | 非充電状態への遷移時にOnBatteryNotifyと同じReferenceを通知 | 根拠未確認 |
| [`OnDeviceArrival`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDeviceArrival) | ✅ | macOSでボリュームがマウントされた時、volume・名前・空の製造者・パスをバイト値1区切りで通知。一般USB機器は対象外 | 根拠未確認 |
| [`OnDeviceRemove`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDeviceRemove) | ✅ | macOSでボリュームがアンマウントされた時、OnDeviceArrivalと同形式で通知。一般USB機器は対象外 | 根拠未確認 |
| [`OnTabletMode`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTabletMode) | ➖ | macOSに対応するタブレットモードがないため対象外 | — |
| [`OnDarkTheme`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDarkTheme) | ✅ | 起動時とアプリ再アクティブ化時にmacOSのダークモード状態をReference0〜1へ通知。非アクティブ中の変更は復帰時通知 | 根拠未確認 |
| [`OnDesktopWallpaperChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnDesktopWallpaperChange) | ✅ | 起動時はNOTIFY、macOSの壁紙変更時はGETで、画面・画像パス・表示方法・背景色を通知。状態遷移とReferenceに対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnWindowModeChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnWindowModeChange) | ✅ | 起動時とウインドウモード切替時に現在・直前のモードを通知し、切替時はOnDisplayChangeも発行 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnOSUpdateInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOSUpdateInfo) | ✅ | macOSのsystem_profilerインストール履歴から直近20件の名称・版・導入日を起動時に通知。Windows固有項目は空欄 | 根拠未確認 |
| [`OnRecycleBinEmpty`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRecycleBinEmpty) | ✅ | emptyrecyclebinでユーザーの~/.Trashを空にし、前後の件数・容量と成否を通知 | 根拠未確認 |
| [`OnRecycleBinEmptyFromOther`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRecycleBinEmptyFromOther) | ✅ | 他ゴーストがemptyrecyclebinを実行した時に同じ結果を通知 | 根拠未確認 |
| [`OnRecycleBinStatusUpdate`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRecycleBinStatusUpdate) | ✅ | 起動時と5秒ごとの変化時にmacOSゴミ箱内の通常ファイル数・合計サイズ・直前との差を通知。外部ボリュームのゴミ箱と隠しファイルは対象外 | 根拠未確認 |

## 選択領域モードイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSelectModeBegin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSelectModeBegin) | ✅ | enter,selectrectで全画面の矩形選択オーバーレイを開始して通知 | 根拠未確認 |
| [`OnSelectModeCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSelectModeCancel) | ✅ | selectrectをEscまたは選択未完了で終了した時に通知 | 根拠未確認 |
| [`OnSelectModeComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSelectModeComplete) | ✅ | leave,selectrectで選択矩形の画面座標を通知 | 根拠未確認 |
| [`OnSelectModeMouseDown`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSelectModeMouseDown) | ✅ | 矩形選択開始点をクリックした時にscope・モード・画面座標を通知 | 根拠未確認 |
| [`OnSelectModeMouseUp`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSelectModeMouseUp) | ✅ | 矩形選択終了点でボタンを離した時にscope・モード・画面座標を通知 | 根拠未確認 |

## 音声認識・合成イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnSpeechSynthesisStatus`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSpeechSynthesisStatus) | ✅ | 起動時と音声合成のON/OFF時に有効状態を通知 | 合成データで確認 |
| [`OnVoiceRecognitionStatus`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVoiceRecognitionStatus) | ✅ | 起動時とmacOS音声認識のON/OFF時に有効状態を通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnVoiceRecognitionWord`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVoiceRecognitionWord) | ✅ | 確定した認識結果だけを通知。キャラクター名と完全一致した場合は対応scopeをReference0に設定 | 根拠未確認（CHANGELOGに言及あり） |

## その他イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnKeyPress`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnKeyPress) | ✅ | Utataneがアクティブな時のキー入力を、キー名・Win32互換の仮想キーコード・押下回数・scope・修飾キーで通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnRecommendsiteChoice`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnRecommendsiteChoice) | ✅ | おすすめ・ポータルメニュー選択時にサイト名・URL・バナー・種別・選択scope・0始まりの位置をReference0〜5へ通知 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnTranslate`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTranslate) | ✅ | イベント応答の再生前に元スクリプト・イベントID・Reference等で同じSHIORIを再呼出しし、応答があれば置換 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnAITalk`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnAITalk) | ✅ | \a・手動ランダムトークからGETで発行。Referenceなし | 根拠未確認（CHANGELOGに言及あり） |
| [`OnOtherGhostTalk`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnOtherGhostTalk) | ✅ | set,otherghosttalkでopt-inしたゴーストへ他ゴーストの再生前または再生後のスクリプトと発生元情報を通知 | 根拠未確認 |
| [`OnEmbryoExist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnEmbryoExist) | ➖ | Windows用Materiaの同時起動検出イベントでありmacOS版では対象外 | — |
| [`OnNekodorifExist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNekodorifExist) | ➖ | Windows用猫どりふの同時起動検出イベントでありmacOS版では対象外 | — |
| [`OnSoundStop`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSoundStop) | ✅ | SakuraScript音声の自然終了時にファイル名とendを通知。sound,stopは通知せず、次の再生命令へ継続する。再生ウィンドウのclose通知は未実装 | 根拠未確認 |
| [`OnSoundLoop`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSoundLoop) | ✅ | SakuraScriptのループ音声が末尾から次の周回へ入るたびにファイル名をReference0へ通知。周回・終了・失敗の判定に対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnSoundError`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSoundError) | ✅ | 音声ファイル解決・AVAudioPlayer生成・再生終了失敗時にplay・エラーコード・ファイル・説明を通知。実動未確認 | 実装確認済み・実機未確認 |
| [`OnMusicPlayEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMusicPlayEx) | ✅ | 設定有効時、ブラウザ以外の曲変更を検出して通知。無反応ならOnMusicPlayへフォールバック。判定不能な再生元もこちらへ送る。実アプリでの通知は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnMusicPlay`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnMusicPlay) | ✅ | 拡張イベントへの無反応時にタイトル・アーティストを通知。SSTP/1.1のSongヘッダ経路も対応 | 根拠未確認（CHANGELOGに言及あり） |
| [`OnVideoPlayEx`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnVideoPlayEx) | ✅ | MediaRemoteの親アプリまたは再生クライアントのbundle IDから主要ブラウザを判定し、動画・音楽を共通Referenceで通知。メイン・呼び出しゴーストの両経路へ接続済み。実ブラウザでの通知は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnTextDrop`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTextDrop) | ✅ | サーフェスへのテキストDnDで改行をバイト値1に変換し本文とscopeを通知 | 根拠未確認 |
| [`OnShellScaling`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnShellScaling) | ✅ | 設定でシェル倍率が変わった時に新旧の縦横パーセントをReference0〜3へ通知。Utataneの倍率設定は縦横同値 | 根拠未確認 |
| [`OnBalloonScaling`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnBalloonScaling) | ✅ | 設定でバルーン倍率が変わった時に新旧の縦横パーセントをReference0〜3へ通知。Utataneの倍率設定は縦横同値 | 根拠未確認 |
| [`OnLanguageChange`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnLanguageChange) | 🟡 | 起動時に現在の言語名とLocale IDをReference0〜1へ通知。実行中の言語変更監視とUtatane言語フォルダ・ヘルプURLは未対応 | — |
| [`OnResetWindowPos`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnResetWindowPos) | ✅ | メニュー操作でGETを送り、空でない返答を再生。無応答・空文字列なら標準のシェル・バルーン位置初期化へ進む。分岐に対応、メニュー実操作は確認待ち | 実装確認済み・実機未確認 |
| [`OnExtractArchiveComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExtractArchiveComplete) | ✅ | 実際のZIP展開成功後に書庫・出力先・形式・ユーザーIDをReference0〜3へ通知。展開処理とイベント生成に対応 | 根拠未確認 |
| [`OnExtractArchiveFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExtractArchiveFailure) | ✅ | ZIP展開失敗時に対象書庫とエラー内容をReference0〜1へ通知。失敗経路とイベント生成に対応 | 根拠未確認 |
| [`OnCompressArchiveComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCompressArchiveComplete) | ✅ | 実際のZIP圧縮成功後にファイル・出力先・形式・ユーザーIDをReference0〜3へ通知。圧縮処理とイベント生成に対応 | 根拠未確認 |
| [`OnCompressArchiveFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnCompressArchiveFailure) | ✅ | ZIP圧縮失敗時に対象ファイルとエラー内容をReference0〜1へ通知。失敗経路とイベント生成に対応 | 根拠未確認 |
| [`property.get`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#property.get) | ✅ | activeghostlist.extの対象ゴーストへ拡張プロパティ取得を中継 | 根拠未確認（CHANGELOGに言及あり） |
| [`property.set`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#property.set) | ✅ | activeghostlist.extの対象ゴーストへ拡張プロパティ設定を中継 | 根拠未確認（CHANGELOGに言及あり） |

## Notifyイベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`basewareversion`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#basewareversion) | ✅ | 起動時にUtataneの表示バージョン・本体名・ビルド番号をNOTIFY。SSPの数値形式との完全一致は未確認 | 実装確認済み・実機未確認 |
| [`hwnd`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#hwnd) | ✅ | 起動時に各scopeのNSWindow番号をバイト値1区切りでNOTIFY。macOSのwindowNumberでありWindows HWNDではなく、未生成バルーンは空欄 | 根拠未確認 |
| [`uniqueid`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#uniqueid) | ✅ | 起動時にゴーストのインストールディレクトリ名を一意IDとしてNOTIFY。SSTPでの利用は未確認 | 実装確認済み・実機未確認 |
| [`capability`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#capability) | 🟡 | 起動時にUtataneが扱う主要SHIORIリクエスト・レスポンスヘッダをNOTIFY。拡張ヘッダの網羅は未対応 | — |
| [`ownerghostname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#ownerghostname) | ✅ | 起動時に現在のゴースト名をReference0へNOTIFY | 根拠未確認 |
| [`otherghostname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#otherghostname) | ✅ | 起動時に呼び出し起動中の他ゴースト名とscope 0/1のsurface番号をバイト値1区切りでNOTIFY。通常起動側から見える呼出ゴーストのみ | 根拠未確認 |
| [`installedsakuraname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedsakuraname) | ✅ | 起動時に全インストール済みゴーストのscope 0名を同一順序のReference列へNOTIFY | 根拠未確認 |
| [`installedkeroname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedkeroname) | ✅ | 起動時に全インストール済みゴーストのscope 1名を同一順序のReference列へNOTIFY | 根拠未確認 |
| [`installedghostname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedghostname) | ✅ | 起動時に全インストール済みゴースト名をReference列へNOTIFY | 根拠未確認 |
| [`installedshellname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedshellname) | ✅ | 起動中ゴーストにインストールされたシェル名をReference列へNOTIFY。他ゴーストのシェルは含めません | 根拠未確認 |
| [`installedballoonname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedballoonname) | ✅ | 起動時に全インストール済みバルーン名をReference列へNOTIFY | 根拠未確認 |
| [`installedheadlinename`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedheadlinename) | ✅ | 起動時に全インストール済みRSS・ヘッドライン名をReference列へNOTIFY | 根拠未確認 |
| [`installedcalendarskinname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedcalendarskinname) | ✅ | 起動時に利用可能なカレンダースキン名をReference列へNOTIFY | 根拠未確認 |
| [`installedcalendarpluginname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedcalendarpluginname) | ✅ | 起動時に空のNOTIFYを送り、利用可能な外部カレンダープラグインがない状態を通知 | 根拠未確認 |
| [`installedplugin`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#installedplugin) | ✅ | 起動時に認識済みプラグインの「名前、ID」をバイト値1で結合し、Reference列へNOTIFY。ネイティブSHIORI型のロード、定期イベント、メニュー・SakuraScript明示呼び出しを接続 | 根拠未確認 |
| [`configuredbiffname`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#configuredbiffname) | ✅ | 起動時に本体設定で利用可能なPOP3アカウント名をNOTIFY。パスワードはmacOS Keychainへ保存 | 根拠未確認 |
| [`ghostpathlist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#ghostpathlist) | ✅ | 起動時に有効な全ゴーストフォルダの絶対パスを優先順でNOTIFY。DebugではBundledも含みます | 根拠未確認 |
| [`balloonpathlist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#balloonpathlist) | ✅ | 起動時に有効な全バルーンフォルダの絶対パスを優先順でNOTIFY。DebugではBundledも含みます | 根拠未確認 |
| [`headlinepathlist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#headlinepathlist) | ✅ | 起動時に有効な全ヘッドラインフォルダの絶対パスを優先順でNOTIFY | 根拠未確認 |
| [`pluginpathlist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#pluginpathlist) | ✅ | 起動時に有効な全プラグインフォルダの絶対パスを優先順でNOTIFY。DebugではLocalも含みます | 根拠未確認 |
| [`calendarskinpathlist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#calendarskinpathlist) | ✅ | 起動時にカレンダースキン格納パスをNOTIFY | 根拠未確認 |
| [`calendarpluginpathlist`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#calendarpluginpathlist) | ✅ | 起動時にカレンダープラグイン格納パスをNOTIFY | 根拠未確認 |
| [`rateofusegraph`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#rateofusegraph) | 🟡 | 起動回数・利用時間を永続保存し、全期間・7日・30日の集計を13フィールドで起動時と毎分NOTIFY。boot／install／vanishを区別する。導入前の履歴は復元しない。グラフの実機表示は確認待ち | — |
| [`enable_log`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#enable_log) | ✅ | 起動時にUtataneのアプリ内ログが有効であることをReference0=1でNOTIFY。Utataneでは実行中の切替UIを提供しない | 根拠未確認 |
| [`enable_debug`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#enable_debug) | ✅ | 起動時にDebugビルドなら1、Releaseなら0をReference0へNOTIFY。Utataneでは実行中の切替UIを提供しない | 根拠未確認 |
| [`OnNotifySelfInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifySelfInfo) | ✅ | 起動時にゴースト・キャラクター・シェル・バルーンの名前と絶対パスをReference0〜6へNOTIFY | 根拠未確認 |
| [`OnNotifyBalloonInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyBalloonInfo) | ✅ | 起動時にバルーン名・絶対パス・sakura/kero/追加キャラクターの画像番号をNOTIFY。画像以外を除く列挙に対応、実ゴーストへの通知確認待ち | 実装確認済み・実機未確認 |
| [`OnNotifyShellInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyShellInfo) | ✅ | 起動時にシェル名・絶対パス・定義済みsurface番号一覧をReference0〜2へNOTIFY | 根拠未確認 |
| [`OnNotifyDressupInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyDressupInfo) | ✅ | 起動時NOTIFY、着せ替え操作後GETで全着せ替え情報をバイト値1区切りで通知し、返答を利用。実ゴーストでの操作確認待ち | 実装確認済み・実機未確認 |
| [`OnNotifyUserInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyUserInfo) | ✅ | 起動時にmacOSアカウント名とフルネームを通知。誕生日は空、性別はundef固定 | 根拠未確認 |
| [`OnNotifyOSInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyOSInfo) | ✅ | 起動時にmacOS・CPUコア数・物理メモリ・uptimeをReference0〜3へNOTIFY。CPUクロックと仮想メモリは概算値 | 根拠未確認 |
| [`OnNotifyFontInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyFontInfo) | 🟡 | 起動時にmacOSで利用可能なフォント名をReference列へNOTIFY。フォント変更の動的再通知は未対応 | — |
| [`OnNotifyInternationalInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyInternationalInfo) | ✅ | 起動時にUTC時差・夏時間・国・言語コードをReference0〜3へNOTIFY。Locale未設定時は空欄 | 根拠未確認 |

## オンラインUKADOC追加イベント

| イベント | 状況 | Utataneの挙動・差分 | 根拠（確認方法・範囲） |
| --- | --- | --- | --- |
| [`OnNotifyHolidayInfo`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnNotifyHolidayInfo) | ✅ | 起動時にOnNotifyUserInfoの直後へNOTIFY。日本の1955〜2027年の祝日名・日付・国コードを通知。国別の独自表と仮想日付に対応。未掲載年や祝日以外は通知しない。実機トークは確認待ち | 実装確認済み・実機未確認 |
| [`OnInternalSaoriComplete`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInternalSaoriComplete) | ✅ | 改修版SHIORIから内蔵SAORIを非同期実行した時、識別子・結果・モジュール・関数・Value列を呼び出し元へGET通知。Onで始まる識別子はその名前を使用。終了・再読込後の配送を抑止。実ゴーストの画面操作は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnInternalSaoriFailure`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnInternalSaoriFailure) | ✅ | 内蔵SAORIの非同期失敗を識別子・失敗理由・モジュール・関数でGET通知。Onで始まる識別子はFailureを付けた名前を使用。入力個数・オプション名の誤りは受付時に拒否。実ゴーストは未確認 | 実装確認済み・実機未確認 |
| [`OnSoundSpectrum`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnSoundSpectrum) | 🟡 | AVFoundation対応音声の波形を解析し、指定間隔・0/5/10/15/31帯域・チャンネル別レベル・ピークホールド・再生位置をGET通知。停止時はゼロ、ポーズ中は通知しない。メイン・呼び出しゴーストに接続。MIDI/CD/動画やSSPとの数値の完全一致は未対応。 `--spectrum-skipbusy=true`で再生中・再生待ちの定期通知を間引く。 | — |
| [`OnTextAreaInput`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTextAreaInput) | ✅ | textareabox決定時にID・バイト値1区切りの内容・空欄・追加Referenceを通知。Onで始まるIDはそのイベントへ内容から通知。メイン・呼び出しゴーストに接続。実ゴースト操作は未確認 | 実装・テスト確認済み・実機未確認 |
| [`OnTextAreaInputCancel`](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnTextAreaInputCancel) | ✅ | ID・timeout／close・編集中の内容・追加Referenceを通知。時間切れでも決定イベントへフォールバックしない。実ゴースト操作は未確認 | 実装・テスト確認済み・実機未確認 |

## 更新ルール

- 実装または調査時に、発生条件・Reference・GET/NOTIFY・応答利用の4点を確認します。
- ✅へ変更する場合は、テストまたは実機確認の根拠を備考に残します。
- UKADOC側の増減確認には生成スクリプトを使い、既存の手動判定を上書きしないよう差分を確認します。
- 外部からのSHIORI EventとSHIORI Resourceは、この表とは分けて管理します。

## 外部SHIORIの旧電文（部分対応）

[旧仕様書](https://usada.sakura.vg/contents/shiori.html)と[shiori.version](https://github.com/ukatech/ukadoc-spec/blob/main/descript/ghost/descript-txt/shiori.version.md)を参照。外部の共通ホスト、Wine、同梱のWindows DLLホストではゴーストごとの指定を優先し、省略時は実際の要求を3.0で送ります。SHIORI/2.0〜2.6の400応答を受けると、その要求から該当バージョンへ切り替えます。明示的な3.0指定には従来の400時の単発再試行を残しています。400を返さない旧栞では shiori.version の指定が必要です。

2026年12月19日にApple Silicon上でモジュールごとに新しい一時フォルダと合成辞書を用意し、先に GET Version SHIORI/2.0 を送る場合と直接 OnBoot を送る場合を比較しました。直接送った場合は6件とも200応答です。辞書によって挙動は変わります。

| 栞 | 先行要求への応答と影響 |
| --- | --- |
| YAYA 5 Tc574-11、YAYA 6 Tc608-11 | 合成辞書が SHIORI/3.0 200 を返し、OnBoot 時の要求数が1から2に増加 |
| 里々 Mc206-9 | SHIORI/3.0 200。起動台詞は同一 |
| 華和梨 9.3.4、灯 2.003 | ホストが不正な応答として扱い、同じセッションでの次の要求も失敗 |
| 美坂 101 | モジュールが要求形式を拒否 |

このため通常の起動では先行要求を省いています。再測定は UTATANE_PROBE_LIBS に各dylibを置いたディレクトリ、UTATANE_PROBE_HOST にネイティブホストを指定し、VersionProbeTests テストで行えます。

- 2.0のユーザー入力、Word、Status、2.2のイベント（Reference0〜7）、2.3の名前通知と会話、2.4のTEACH、2.5の文字列取得を合成電文で確認。2.0のみの栞では任意イベントを表現できません。Word・Statusは変換経路のみです。
- 2.3の返信先は起動中のローカルゴースト。Ageは増加する0〜31の範囲。Surfaceが分かる相手にはGhostExを使います。310と204は無言、311は履歴継続、312は直近の入力を破棄します。
- 2.6のTRANSLATE Sentenceは試験的で、旧仕様書での詳細記載が不足しています。BalloonOffsetの表示位置、会話の往復、学習入力や翻訳の実ゴースト操作は未確認です。WindowsホストのShift_JISはCP932として扱います。

## 通信の追加情報（部分対応）

[OnExecuteHTTPInfo](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPInfo) など、一覧集計後に追加されたイベントの扱いです。

- `--info` でHTTP・RSS・iCalの取得に対して `OnExecuteHTTPInfo`、`OnExecuteRSS_Info`、`OnExecuteICal_Info` を通知します。応答があればSSL情報の処理後、完了・失敗の処理前に送ります。Reference0 は識別子、1 は要求URL、2 以降は項目名と値をバイト1で区切ります。
- 取得できる範囲で response_code、content_type、num_redirects、redirect_url_N、url_effective、time_total を返します。接続失敗や中断時には情報が限られます。
- `OnExecuteWebSocket_Info` は初回接続時の経過秒と取得できた応答コードのみです。再接続ごとの情報とSSL通知との順序は未検証です。
- `--http3` はHTTPSのURLSessionにHTTP/3を試行するよう伝えます。実際のプロトコルは接続先・OS・ネットワークに依存します。
- [OnExecuteHTTPFailure](https://ssp.shillest.net/ukadoc/manual/list_shiori_event.html#OnExecuteHTTPFailure) の Reference3 では、`--keep-error-body` 指定時にHTTPエラー本文を通常のメモリ出力またはファイル出力で受け取れます。既定では本文は空、保存先は元の内容を維持します。

## 根拠未確認の✅一覧（下書き案）

✅ 267件中、備考に確認方法の記載があるもの 13件、実機未確認の明記があるもの 38件（コード照合で全件に発行・処理箇所を確認済み。うちテストあり13件）、2026-12-23に🟡から✅化したもの 11件（実装確認済み・実機未確認）、根拠の記載がないもの 205件（うちCHANGELOGに項目名の言及があるもの 54件）。判定表の凡例行は件数に含まない。

### A. 実機未確認の明記がある✅（コード照合済み・✅維持）

- OnCacheRestore
- OnSysSuspend
- inputbox.autocomplete
- OnHourTimeSignal
- OnVanishSelecting
- OnVanishSelected
- OnVanishCancel
- OnVanishButtonHold
- OnOtherGhostVanished
- OnGamepadConnected
- OnGamepadDisconnected
- OnInstallBegin
- OnInstallComplete
- OnInstallCompleteEx
- OnInstallCompleteAll
- OnInstallFailure
- OnInstallRefuse
- OnInstallReroute
- OnMediaPlayerOpen
- OnPictureViewerOpen
- OnArchiveViewerOpen
- OnUpdatedataCreated
- OnNarCreated
- OnURLDropped
- OnURLDropFailure
- OnSessionLock
- OnSessionUnlock
- OnSoundError
- OnMusicPlayEx
- OnVideoPlayEx
- basewareversion
- uniqueid
- OnNotifyHolidayInfo
- OnInternalSaoriComplete
- OnInternalSaoriFailure
- OnTextAreaInput
- OnTextAreaInputCancel

✅の定義は「発生条件・Reference・応答処理を実装。実機未確認やmacOS固有差は備考に記載」であり、実機未確認の明記は定義どおり。2026-12-23のコード照合（origin/main db7a78b）で38件全てに本番コードの発行・処理箇所を確認したため✅を維持し、根拠列に確認範囲を書いた。

### B. 根拠の記載はないがCHANGELOGに言及がある✅

- OnFirstBoot
- OnBoot
- OnClose
- OnCloseAll
- OnGhostChanged
- OnGhostCallComplete
- OnOtherGhostChanged
- OnFullScreenAppMinimize
- OnCacheSuspend
- OnSecondChange
- OnChoiceSelect
- OnAnchorSelect
- OnAnchorSelectEx
- OnMouseUp
- OnMouseUpEx
- OnFileDrop
- OnFileDropEx
- OnFileDrop2
- OnUpdate.OnDownloadBegin
- OnUpdate.OnMD5CompareBegin
- OnUpdate.OnMD5CompareComplete
- OnUpdate.OnMD5CompareFailure
- OnUpdateResult
- OnUpdateResultEx
- OnUpdateCheckResult
- OnUpdateCheckResultEx
- OnSNTPBegin
- OnSNTPCompareEx
- OnSNTPCompare
- OnSNTPFailure
- OnHeadlinesense.OnFind
- OnScheduleTodayNotify
- OnSchedule5MinutesToGo
- OnSchedulepostBegin
- OnRaisePluginFailure
- OnNotifyPluginFailure
- OnNetworkStatusChange
- OnDisplayHandover
- OnBatteryNotify
- OnBatteryLow
- OnBatteryCritical
- OnBatteryChargingStart
- OnDesktopWallpaperChange
- OnWindowModeChange
- OnVoiceRecognitionStatus
- OnVoiceRecognitionWord
- OnKeyPress
- OnRecommendsiteChoice
- OnTranslate
- OnAITalk
- OnSoundLoop
- OnMusicPlay
- property.get
- property.set

CHANGELOGの言及は出荷・修正の記録であって確認方法の根拠ではない。テスト名か実機確認の範囲を備考へ足せば✅のまま残せる。

### C. 根拠の記載もCHANGELOGの言及もない✅

- OnGhostCalled
- OnOtherGhostBooted
- OnOtherGhostClosed
- OnShellChanged
- OnShellChanging
- OnBalloonChange
- OnFullScreenAppRestore
- OnVirtualDesktopChanged
- OnBasewareUpdating
- OnBasewareUpdated
- OnTeachStart
- OnTeachInputCancel
- OnTeach
- OnCommunicate
- OnCommunicateInputCancel
- OnUserInput
- OnUserInputCancel
- OnSystemDialog
- OnSystemDialogCancel
- OnConfigurationDialogHelp
- OnGhostTermsAccept
- OnGhostTermsDecline
- OnMinuteChange
- OnVanished
- OnSurfaceRestore
- OnOtherSurfaceChange
- OnMouseClick
- OnMouseClickEx
- OnMouseDoubleClick
- OnMouseDoubleClickEx
- OnMouseMultipleClick
- OnMouseMultipleClickEx
- OnMouseDown
- OnMouseDownEx
- OnMouseEnterAll
- OnMouseLeaveAll
- OnMouseHover
- OnTrayBalloonClick
- OnTrayBalloonTimeout
- OnFileDropping
- OnDirectoryDrop
- OnWallpaperChange
- OnXUkagakaLinkOpen
- OnUpdateProcessExec
- OnUpdateBegin
- OnUpdateReady
- OnUpdateComplete
- OnUpdateFailure
- OnUpdateOtherBegin
- OnUpdateOtherReady
- OnUpdateOtherComplete
- OnUpdateOtherFailure
- OnUpdateOther.OnDownloadBegin
- OnUpdateOther.OnMD5CompareBegin
- OnUpdateOther.OnMD5CompareComplete
- OnUpdateOther.OnMD5CompareFailure
- OnUpdateCheckComplete
- OnUpdateCheckFailure
- OnUpdateResultExplorer
- OnBIFFBegin
- OnBIFF2Complete
- OnBIFFFailure
- OnHeadlinesenseBegin
- OnHeadlinesenseComplete
- OnHeadlinesenseFailure
- OnRSSBegin
- OnRSSComplete
- OnRSSFailure
- OnSchedulesenseComplete
- OnSchedulesenseFailure
- OnSchedulepostComplete
- OnExecuteHTTPComplete
- OnExecuteHTTPFailure
- OnExecuteHTTPProgress
- OnExecuteHTTPStreaming
- OnExecuteICalComplete
- OnExecuteICalFailure
- OnExecuteICalProgress
- OnExecuteICal_SSLInfo
- OnExecuteRSSComplete
- OnExecuteRSSFailure
- OnExecuteScheduleComplete
- OnExecuteScheduleFailure
- OnExecuteScheduleGetComplete
- OnExecuteFileWatchChange
- OnExecuteFileWatchFailure
- OnExecuteWebSocketOpen
- OnExecuteWebSocketReceive
- OnExecuteWebSocketReconnect
- OnExecuteWebSocketClose
- OnExecuteWebSocketFailure
- OnPingProgress
- OnNSLookupComplete
- OnNSLookupFailure
- OnMoveComplete
- OnOverlap
- OnOtherOverlap
- OnOffscreen
- OnOtherOffscreen
- OnScreenSaverStart
- OnScreenSaverEnd
- OnSessionDisconnect
- OnSessionReconnect
- OnDisplayPowerStatus
- OnBatteryChargingStop
- OnDeviceArrival
- OnDeviceRemove
- OnDarkTheme
- OnOSUpdateInfo
- OnRecycleBinEmpty
- OnRecycleBinEmptyFromOther
- OnRecycleBinStatusUpdate
- OnSelectModeBegin
- OnSelectModeCancel
- OnSelectModeComplete
- OnSelectModeMouseDown
- OnSelectModeMouseUp
- OnOtherGhostTalk
- OnSoundStop
- OnTextDrop
- OnShellScaling
- OnBalloonScaling
- OnExtractArchiveComplete
- OnExtractArchiveFailure
- OnCompressArchiveComplete
- OnCompressArchiveFailure
- hwnd
- ownerghostname
- otherghostname
- installedsakuraname
- installedkeroname
- installedghostname
- installedshellname
- installedballoonname
- installedheadlinename
- installedcalendarskinname
- installedcalendarpluginname
- installedplugin
- configuredbiffname
- ghostpathlist
- balloonpathlist
- headlinepathlist
- pluginpathlist
- calendarskinpathlist
- calendarpluginpathlist
- enable_log
- enable_debug
- OnNotifySelfInfo
- OnNotifyShellInfo
- OnNotifyUserInfo
- OnNotifyOSInfo
- OnNotifyInternationalInfo

一律に🟡へ下げるのではなく、まずテスト／実機確認の記録を備考へ足せるかを確認し、足せないものだけを下げる判断材料にするための一覧。

