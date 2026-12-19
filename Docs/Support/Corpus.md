# 公開NARの互換性調査

2026-12-19 に配布元 55 件を調査し、52 件を取得しました。NARが複数あり選定対象外（multiple）が 3 件、取得失敗（download）が 0 件です。

取得したゴースト 47 件のうち、静的検査で pass または partial になったものは 47 件です。実行試験は0件で、起動や会話の成功率は未算出です。

全種別の取得分 52 件の内訳は pass 25 件、partial 27 件、unsupported 0 件、fail 0 件です。

## 対象と判定方法

公開配布一覧とGitHubの ukagaka-ghost トピックから、リリースでNARを配布する候補を選び、Scripts/compatibility-targets.tsv に固定しました。配布者に偏りがあるため、全作品の互換率を示す標本ではありません。

配布者別の候補数は Zichqec 36件、nikolat 8件、Tatakinov 3件、ponapalt 2件、YAYA-shiori 1件、Shimofumi 1件、tukinami 1件、lost-nd-xxx 1件、syobocat 1件、apxxxxxxe 1件 です。作者欄には確認できた共同制作者も記載しています。

pass はバリデータの supportStatus が supported で、エラーも警告もないゴーストです。partial は警告・実験対応・判定保留、unsupported は栞が利用不可、fail は検査エラーです。バルーンとプラグインは install.txt の種別のみを調べ、partial に含めます。

栞の欄は識別子、supportStatus、カタログ照合結果の順です。掲載と照合外は識別子の照合による参考情報（misaka は misaka-native も対象）で、pass の条件には含みません。照合対象は akari、aosora、dnproxy、ese-shiori、hisui、hitomi、kagari、kawari、konoka、mae、minato、misaka-native、nise-shiori、pasta、satori、shino、yaya、yaya-6、yuhna です。

## 再検査の条件

- バリデータのビルド情報　Utatane 85f188296594c987eb47229ab9cffbf06758d50a / 実行ファイル SHA-256 90cb00a8aa1a708ae795c085655ef9d69af4521a852b14d672053ae66b477e57
- カタログ　--catalog ../utatane-modules/catalog/modules / utatane-modules fc51ac4f15f95cd7fbb2e6b47a9ac71f3b86aac1
- 各配布元の実行時点での最新リリースで、NARが1件かつ32 MiB以下の場合に取得します。表のリンクとSHA-256で検査時の版を確認できます。検査後に一時ファイルを削除します。

標準の再検査では、隣に utatane-modules を置き、上記のリビジョンを用意して次のコマンドを実行します。配布内容が更新されると結果も変わります。

~~~sh
swift build --package-path packages --product utatane-validate
python3 Scripts/compatibility-corpus.py --catalog ../utatane-modules/catalog/modules
~~~

| 配布ページ | 作者・配布者 | 種別 | 判定 | 栞・理由 | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| [Zichqec/spectre](https://github.com/Zichqec/spectre/releases/tag/v1.0.3) | Zichqec, Galla | plugin | partial | install.txt の種別のみ確認 | f912a500bfa552dc 15b8b58198097412 51cb15ff58db5ba7 096a27efeaf74f7c |
| [Zichqec/weather_station](https://github.com/Zichqec/weather_station/releases/tag/v1.1.0) | Zichqec | plugin | partial | install.txt の種別のみ確認 | 2231b7481dbfcae2 0b37b2af82f48b0d 31cd8e751e41ad41 c2faeac0a1777884 |
| [Zichqec/ancient_gem_balloon](https://github.com/Zichqec/ancient_gem_balloon/releases/tag/v1.0.1) | Zichqec | balloon | partial | install.txt の種別のみ確認 | 184284a52e3f1db3 995fff06aa0b5406 840b75ab848f4669 83d2480232ab4115 |
| [Zichqec/celestial_emblem](https://github.com/Zichqec/celestial_emblem/releases/tag/v1.0.0) | Zichqec | balloon | partial | install.txt の種別のみ確認 | 0289ad8419ca884d 2283cca2cef01cba aba5a0a01e732d24 620678848541937f |
| [Zichqec/chicken_scratch](https://github.com/Zichqec/chicken_scratch/releases/tag/v1.0.0) | Zichqec | balloon | partial | install.txt の種別のみ確認 | a018a5bcd8bf259a 8b5a69f3a46b19b9 62c004499e5e77b1 9ed882eac9971d58 |
| [Zichqec/funkylittlemothman](https://github.com/Zichqec/funkylittlemothman/releases/tag/v1.0.0) | Zichqec, Venelona | ghost | pass | yaya / supported / 掲載 | 2c6727de5ab8f728 189ba76f956f92a3 903346444e689292 92ab2b408dadd1a3 |
| [Zichqec/atm_machine](https://github.com/Zichqec/atm_machine/releases/tag/v2.0.3) | Zichqec | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 9f071e7e67f00ebb 47ab1c8b43f0dd06 6cee8593ade78c06 18a547ad8a4cef72 |
| [Zichqec/call_of_the_sea](https://github.com/Zichqec/call_of_the_sea/releases/tag/v1.0.1) | Zichqec | ghost | pass | yaya / supported / 掲載 | 8c12d5fb0cf1e191 b9f05c184f265fa8 0f5e97d677285e12 3559051e5567497c |
| [Zichqec/countdown](https://github.com/Zichqec/countdown/releases/tag/v1.0.0) | Zichqec | ghost | pass | satori / supported / 掲載 | be885eed9e6053b3 c9af31a288410030 adf991b7eff8ae22 44a62360e7a108ed |
| [Zichqec/dont_hold_your_breath](https://github.com/Zichqec/dont_hold_your_breath/releases/tag/v1.0.0) | Zichqec, Galla | ghost | pass | yaya / supported / 掲載 | 3b426a800abd14a9 3b05ceac4abded9e c94e1e7e3ee0484e 8bed12c8dc6c0e0c |
| [Zichqec/doodle_daydreams](https://github.com/Zichqec/doodle_daydreams/releases/tag/v1.0.1) | Zichqec, Kipali, Galla | ghost | pass | yaya / supported / 掲載 | 7df3bc07bcac7825 25109805a8eec205 00e0d5e01df35b5d 884aaca6d4bb5d6f |
| [Zichqec/flakes_of_fancy](https://github.com/Zichqec/flakes_of_fancy/releases/tag/v1.0.0) | Zichqec, Blue, Galla | ghost | partial | aosora / experimental / 掲載 / sakurascript.unknown | 009f898caa27d726 c025f6210c38d09d 2936017cc5b3213f db185311c0b794f7 |
| [Zichqec/FLUX](https://github.com/Zichqec/FLUX/releases/tag/v2.0.0) | Zichqec, Zdzisiu | ghost | pass | yaya / supported / 掲載 | 654bbbb6f6734a82 474e91294c8fd5e8 18ec0c8921310387 25b4228579dbcbdb |
| [Zichqec/gallery_512](https://github.com/Zichqec/gallery_512/releases/tag/v1.0.1) | Zichqec, Galla, Kat | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | be67dc58411721e2 39ffdbfdab4a9085 462d890d37ed396f 1a116504ac7ee254 |
| [Zichqec/ghost_club](https://github.com/Zichqec/ghost_club/releases/tag/v1.0.0) | Zichqec | ghost | pass | misaka / supported / 掲載（misaka-native） | f34e7a1b1a598528 07ecde7a70faa496 f32b52d83cf291f9 faad121f06135432 |
| [Zichqec/ghost_guides](https://github.com/Zichqec/ghost_guides/releases/tag/v1.0.1) | Zichqec | ghost | pass | yaya / supported / 掲載 | f66fbce633f0d1d7 5cdf8d05fff9afe5 673325fbf45561db d3db7dbffc8a4f4e |
| [Zichqec/hoard_of_shinies](https://github.com/Zichqec/hoard_of_shinies/releases/tag/v1.0.8) | Zichqec | ghost | partial | aosora / experimental / 掲載 / sakurascript.unknown | 78de856c97d6016f 8bde0cb408e23a36 40acd1b2cf8faba3 3aca237ae0cb8095 |
| [Zichqec/hydrate](https://github.com/Zichqec/hydrate/releases/tag/v2.0.7) | Zichqec, Zdzisiu | ghost | pass | yaya / supported / 掲載 | 7aad9102aeb6a8aa 043674b8c84e9139 190e17163b2b8b28 92aac19cc0e5ec26 |
| [Zichqec/KEEP_FROZEN](https://github.com/Zichqec/KEEP_FROZEN/releases/tag/v1.1.6) | Zichqec, Galla | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 6eaa7cd2aa12c638 459ebf4340a5cd95 cd99ffaddda09e39 78410c64d8481e4a |
| [Zichqec/left_unattended](https://github.com/Zichqec/left_unattended/releases/tag/v1.1.0) | Zichqec, Galla | ghost | partial | aosora / experimental / 掲載 / sakurascript.unknown | dfa9d58d643d8b25 5b71acc15d3eb653 0b5aac00308d2a59 2407bb2760cd6128 |
| [Zichqec/literally_just_a_mess_why_did_you_download_this](https://github.com/Zichqec/literally_just_a_mess_why_did_you_download_this/releases/tag/v1.0.0) | Zichqec, Galla, SmokyCinnamonRoll, Zdzisiu, Softie, Koguri3108 | ghost | pass | yaya / supported / 掲載 | feeeaf5110a301c1 c93fa022d15d5bb3 fdda8523da1981ba fdda094cd842086b |
| [Zichqec/may_i_have_a_book_please](https://github.com/Zichqec/may_i_have_a_book_please/releases/tag/v1.0.2) | Zichqec | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 849f381a3e300033 7bef1ec26f26802f 4055ab4286bf2edd 9011893fd849fb99 |
| [Zichqec/Needle](https://github.com/Zichqec/Needle/releases/tag/v1.1.6) | Zichqec, Galla | ghost | pass | yaya / supported / 掲載 | def281f965a6e30c af0678d512caf001 66f34bb552bab959 513b006e50417fac |
| [Zichqec/noodle](https://github.com/Zichqec/noodle/releases/tag/v1.0.3) | Zichqec, Galla | ghost | pass | yaya / supported / 掲載 | 3664c364f4d0d3f7 3ec6001005cf4efb fc5e4d20a24b8046 f47880aeec908bc4 |
| [Zichqec/please_arrive_15_minutes_before_your_scheduled_interview_time](https://github.com/Zichqec/please_arrive_15_minutes_before_your_scheduled_interview_time/releases/tag/v1.0.0) | Zichqec, Galla, Naryu | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 0f493d3862aab625 0676d2a46f7b47ff 2d82f4ee7044238a d4bf4cfc591a3ebf |
| [Zichqec/quiet_conversation_over_tea](https://github.com/Zichqec/quiet_conversation_over_tea/releases/tag/v1.0.0) | Zichqec, logic.png | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 81d3609da25d9549 1860e2b53691b27d 9274a55d4d0418ce 4cd103dd4e59a3cf |
| [Zichqec/SSP_Angel](https://github.com/Zichqec/SSP_Angel/releases/tag/v1.1.3) | Zichqec, Ayakamtka, Galla, Yuyudev | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | dbdc1c558d591191 bd9767efa2ffd67b 3050f21819ec1b98 519a23b4c1c997ad |
| [Zichqec/sweet_dreams](https://github.com/Zichqec/sweet_dreams/releases/tag/v1.0.0) | Zichqec | ghost | pass | satori / supported / 掲載 | 6998bb8756fee20f 5c2278c452498093 0eed826a036f8da2 eb2732085d62c789 |
| [Zichqec/the_garden_of_lost_souls](https://github.com/Zichqec/the_garden_of_lost_souls/releases/tag/v1.0.0) | Zichqec | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 45d914b93f554dc7 5c60f7579da511d1 99613a9406a89a28 2aa7baf3e520cf86 |
| [Zichqec/thoughtful_replies](https://github.com/Zichqec/thoughtful_replies/releases/tag/v1.0.1) | Zichqec, Blue, Galla, okuajub, vita | ghost | partial | aosora / experimental / 掲載 / sakurascript.unknown | 1dfb7ce694b2143d baf7bb32c944d83f 4b7968eef4db7895 02ab45e438639043 |
| [Zichqec/under_the_stars](https://github.com/Zichqec/under_the_stars/releases/tag/v1.0.0) | Zichqec, Galla, YudiDoodles, おもちよいち (OmochiYoichi) | ghost | pass | yaya / supported / 掲載 | ef51676b4485eeb6 b9c6cf11bea1cc09 c707feb74f17ca17 1c06da8c0aaea8ca |
| [Zichqec/wanted_dead_alive_or_other](https://github.com/Zichqec/wanted_dead_alive_or_other/releases/tag/v1.0.1) | Zichqec, Galla, Miss | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | fc0ba0d6c1cfe8ce 927fc23c6f5548ec 231eb9866cc51a13 cccd34a12189bd1e |
| [Zichqec/xanders_refuge](https://github.com/Zichqec/xanders_refuge/releases/tag/v1.0.4) | Zichqec | ghost | pass | yaya / supported / 掲載 | 04ab7a4ece7b3073 4c7ee213d8776d6d cf3ca6c31091a390 dd34476a20347d52 |
| [Zichqec/xanders_refuge_aosora](https://github.com/Zichqec/xanders_refuge_aosora/releases/tag/v1.0.4-a01) | Zichqec | ghost | partial | aosora / experimental / 掲載 | 376ebb2ec5dfe526 a9036b8fd303d1e5 62386387da83a940 2f42e7f986032e7a |
| [Zichqec/ye_olde_cursed_tower](https://github.com/Zichqec/ye_olde_cursed_tower/releases/tag/v1.0.1) | Zichqec, Galla, Pommy | ghost | partial | aosora / experimental / 掲載 / sakurascript.unknown | 97029bd2d21db1f0 61741a3934b6aee6 c0a8d631ba231d06 1339a960d8372a30 |
| [Zichqec/zanas_laws](https://github.com/Zichqec/zanas_laws/releases/tag/v1.0.2) | Zichqec, Galla, 月波 清火 (Tsukinami Seika) | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | afc020451e8cb8b7 abc75c74ec1ac43a 24a205785c48c4a7 5334c97e9568ffca |
| [YAYA-shiori/konnoyayame](https://github.com/YAYA-shiori/konnoyayame/releases/tag/40829307071) | YAYA-shiori | ghost | pass | yaya / supported / 掲載 | a884a766bff92c55 b04ef71bc49236a8 20f29d623339e870 ec9d5538dbbf0e27 |
| [nikolat/jong-bari](https://github.com/nikolat/jong-bari/releases/tag/v1.0.6) | nikolat | ghost | pass | akari / supported / 掲載 | 9b2e76cedab6a776 b4ed66d87b04e005 0664c4e16144cc94 d3b5e0056e6fdcc6 |
| [nikolat/ukagaka-simultaneous-interpreter](https://github.com/nikolat/ukagaka-simultaneous-interpreter/releases/tag/v1.0.1) | nikolat | ghost | pass | akari / supported / 掲載 | 9440341106216a38 5fd7a6841cacb044 50306d138dd51fbc 168e452e87bc8511 |
| [nikolat/nostalk](https://github.com/nikolat/nostalk/releases/tag/v0.6.0) | nikolat | ghost | multiple | NAR 2件のため選定対象外 | — |
| [Shimofumi/HamirLore](https://github.com/Shimofumi/HamirLore/releases/tag/v2.0.0) | Shimofumi | ghost | pass | yaya / supported / 掲載 | e8d56d743ef75e45 e449582cb22f8990 2dc146e079951219 2a133121f0dc2f43 |
| [Tatakinov/banjou_no_sumikko_de](https://github.com/Tatakinov/banjou_no_sumikko_de/releases/tag/1.0.0) | Tatakinov | ghost | pass | kagari / supported / 掲載 | 7f619f3267b8a921 72234822f5d405fc e1fd2d96c276828e 8497165c6c9c03a4 |
| [nikolat/ghostbook](https://github.com/nikolat/ghostbook/releases/tag/v1.0.0) | nikolat | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | 5ae66b414c1ba24e b231fbd42cc9053d e66ff8fec0047bce 5555a5c1393b9bd3 |
| [nikolat/crawler_uploader](https://github.com/nikolat/crawler_uploader/releases/tag/v1.0.0) | nikolat | ghost | partial | dnproxy / experimental / 掲載 | f8b57374c6343da9 0e2561c3e094bf18 355ff9eb705e3a50 37a627c4d3ae9d86 |
| [nikolat/ukagaka-party-parrot](https://github.com/nikolat/ukagaka-party-parrot/releases/tag/v1.6.0) | nikolat | ghost | multiple | NAR 8件のため選定対象外 | — |
| [Tatakinov/mosu](https://github.com/Tatakinov/mosu/releases/tag/1.1.0) | Tatakinov | ghost | multiple | NAR 2件のため選定対象外 | — |
| [ponapalt/ponyaduma](https://github.com/ponapalt/ponyaduma/releases/tag/latest) | ponapalt | ghost | pass | yaya / supported / 掲載 | 969abce34f9c62e9 0b4bf493040fb0ed 718c87687ccc1c0a a06b364bff7a6ae6 |
| [Tatakinov/my_own_translator](https://github.com/Tatakinov/my_own_translator/releases/tag/v2.1.0) | Tatakinov | ghost | pass | yaya / supported / 掲載 | cbcd708b070b6e01 2b64ec69b2dde393 00c9369d63171906 829a0ecdaa940f6c |
| [tukinami/taidanaSanoSan](https://github.com/tukinami/taidanaSanoSan/releases/tag/v1.23.0) | tukinami | ghost | pass | yaya / supported / 掲載 | fee93b6e2282e8e8 b7aa131a4a74df21 62540bb3c502dbaf 766efda837cc2d39 |
| [nikolat/shellbook](https://github.com/nikolat/shellbook/releases/tag/v1.0.3) | nikolat | ghost | pass | akari / supported / 掲載 | e9265f9bdb32b2cb c61f8a3c7c694808 adad43fcbcd75175 82b55b27fa5714d6 |
| [lost-nd-xxx/LilyNovelPlayer](https://github.com/lost-nd-xxx/LilyNovelPlayer/releases/tag/v1.0.5) | lost-nd-xxx | ghost | partial | satori / supported / 掲載 / sakurascript.unknown | 6eaca35531054b14 074dcf9c9c931ff3 bb717f49f87f7cfa f28605bd482607d5 |
| [ponapalt/claudia](https://github.com/ponapalt/claudia/releases/tag/latest) | ponapalt | ghost | partial | yaya / supported / 掲載 / sakurascript.unknown | fa968afbf58a12af 4c8c42e70c1528ee 720b1f27830d7a6b 5ca72f22424219f8 |
| [syobocat/ghost_in_a_nutshell](https://github.com/syobocat/ghost_in_a_nutshell/releases/tag/v0.1.1) | syobocat | ghost | partial | external-windows-shiori / compatibilityLayer / 照合外 | 51f3a568455c4636 5db74c323dd2b382 f2206d10c7d0a353 8205cafbb73cf19e |
| [apxxxxxxe/Youto](https://github.com/apxxxxxxe/Youto/releases/tag/v1.0.5) | apxxxxxxe | ghost | pass | yaya / supported / 掲載 | 4e38648bb955f0f1 4b9340595cae7ea3 01eb2fd1ce5815b3 7a9cf6e00d48255b |
| [nikolat/reshibainu](https://github.com/nikolat/reshibainu/releases/tag/v1.0.0) | nikolat | ghost | partial | dnproxy / experimental / 掲載 | 6a8967f9b1de3f76 d81e21311636a8d2 b89c427c8aa1f938 8ba2bcb8d7a95ea1 |
