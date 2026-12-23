# nijigenerateシェル拡張

Utatane独自の拡張です。通常の伺かシェルと一緒にnijigenerateのパペットを任意で使用できます。他のベースウェアでもシェルを使えるよう、通常の`surface*.png`は残したまま、次のファイルをシェルのディレクトリへ配置してください。

- `puppet.inp`: nijigenerateから書き出したパペット
- `nijigenerate.json`: 表示範囲、サーフェス対応、マウス反応の設定

一通りの設定を含む[`nijigenerate.sample.json`](nijigenerate.sample.json)を雛形として利用できます。パペットと同じ場所へコピーし、`nijigenerate.json`へ改名してください。

スコープ0では、`puppet.inp`が見つかった場合にnijigenerateレンダラーを使用します。nicxliveランタイムはUtataneに同梱されているので、別途用意する必要はありません。パペットがなければ通常のシェル表示へフォールバックします。パペットに`Body::Roll`と`Body::Breath`が存在する場合、待機中の揺れと呼吸をUtataneが自動で動かします。設定ファイル、サーフェス対応、マウス反応で明示した値は自動値より優先されます。

## 設定

```json
{
  "viewport": {
    "width": 420,
    "height": 720,
    "contentScale": 0.96,
    "contentOffsetX": 0,
    "contentOffsetY": 0,
    "interactionOffsetX": 0,
    "interactionOffsetY": 0,
    "interactionScaleX": 1,
    "interactionScaleY": 1
  },
  "pointer": {
    "xParameter": "Interaction::LookX",
    "yParameter": "Interaction::LookY",
    "centerX": 171,
    "centerY": 155,
    "rangeX": 150,
    "rangeY": 145,
    "response": 0.35,
    "restoreMilliseconds": 180
  },
  "parameters": {
    "Expression::Smile": 0
  },
  "surfaces": {
    "105": {
      "Expression::Smile": 1
    }
  },
  "reactions": [
    {
      "event": "doubleClick",
      "region": "Head",
      "button": 0,
      "transitionMilliseconds": 140,
      "durationMilliseconds": 2500,
      "restoreMilliseconds": 280,
      "parameters": {
        "Expression::Smile": 1
      }
    }
  ]
}
```

- `viewport.width`／`height`: 拡大・縮小前のウィンドウサイズ（ポイント単位）。`contentScale`は変形時に制作用キャンバスの外へ出るパーツのための余白です。`contentOffsetX`は右へ、`contentOffsetY`は下へ移動します。既定値は順に420、720、0.96、0、0です。
- `interactionOffsetX`／`Y`: 通常シェルの当たり判定をパペットへ個別に位置合わせします。省略時は対応する`contentOffset`を引き継ぎます。`interactionScaleX`／`Y`は通常シェルのキャンバス左上を基準に当たり判定を拡大・縮小してからオフセットを適用します。既定値はどちらも1です。
- `pointer`: 通常シェルの元座標におけるカーソル位置を2つのパラメータへ対応させます。`centerX`／`centerY`が値0、そこから`rangeX`／`rangeY`だけ離れると-1または1になります。Yの正方向は上です。`response`はマウス移動ごとの追従の滑らかさ、`restoreMilliseconds`はカーソルが外れたあと正面へ戻る時間です。ブロック自体は任意で、視線追従が不要なら削除できます。
- `drag`: 指定した`region`内から始まる左ドラッグを2次元の`parameter`へ渡します。そのドラッグ中はウィンドウを移動しません。`rangeX`／`rangeY`はパラメータ値が1になるまでの移動距離と向きを通常シェルの元座標で指定し、左または上へ引いたときに値を増やす場合は負数にします。マウスを離すと`restoreMilliseconds`かけて(0, 0)へ戻ります。
- `parameters`は通常状態の値、`surfaces`の数値キーはSakuraScriptのサーフェスIDとパラメータ値の対応です。
- `reactions`の`event`は`down`、`up`、`click`、`doubleClick`、`multipleClick:N`、`enter`、`leave`、`hover`、`move`、`dragStart`、`dragEnd`が使えます。`move`は同じ当たり判定上をカーソルで撫でている間に発生します。`region`は通常シェルの当たり判定名と大文字・小文字を区別せずに照合し、省略時はすべての領域に一致します。`button`はAppKitのマウスボタン番号で、省略も可能です。

## パペットの作成

Utataneが操作できるのは、書き出したパペットに存在するパラメータだけです。待機用の2つを除き、パラメータ名は設定ファイルで変更できます。最小構成として次のパラメータがあると便利です。

- `Body::Roll`: 範囲-1〜1。待機中の左右の揺れ
- `Body::Breath`: 範囲0〜1。待機中の呼吸
- `Interaction::Pet`: 範囲0〜1。当たり判定を撫でたときの変形
- `Interaction::Cheek`: 2次元で範囲0〜1。頬を引っぱったときの変形
- 表情用パラメータ: 範囲0〜1。サーフェス対応やマウス反応に使用
- 任意で`Interaction::LookX`と`Interaction::LookY`: 範囲-1〜1。視線追従

アニメーションを作ったあとでパーツを別ノードへ分離した場合、必要に応じて元の親と同じ`Body::Roll`および`Body::Breath`の割り当てを追加してください。たとえば前髪だけを分離して割り当てを直さないと、待機アニメーション中に頭からずれて見えます。

簡単な髪撫で反応では、`Interaction::Pet = 1`に前髪の小さな変形を割り当て、`move`反応から表情と一緒に有効化します。指定した当たり判定内でカーソルを動かし続けると反応が維持され、動きを止めると通常状態へ戻ります。

## ローカルでの確認

書き出したパペットの隣へ設定ファイルを配置します。外部パペットはシェルへコピーせず、次のように確認できます。ランタイムは同梱版が使われます（自前ビルドの`libnicxlive.dylib`を試す場合だけ`UTATANE_NICXLIVE_LIBRARY`で指定してください）。

```sh
UTATANE_NIJIGENERATE_PUPPET=/absolute/path/to/puppet.inp \
/absolute/path/to/Utatane.app/Contents/MacOS/Utatane
```

外部パペットを指定した場合も、当たり判定とフォールバック表示には選択中のゴーストの通常シェルを使用します。反応を調整する前に、Utataneの当たり判定表示を使って`interactionOffsetX`、`interactionOffsetY`、`interactionScaleX`、`interactionScaleY`を合わせてください。
