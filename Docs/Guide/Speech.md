# 音声合成・音声認識

ゴーストの発話を読み上げられます。本体と相方で別のエンジン・話者を指定できます。

「本体設定」→「音声」で「ゴーストの発話を読み上げる」を有効にし、スコープごとにエンジンを選びます。外部エンジンは同梱していないので、使うものは別途インストールして起動しておいてください。

APIキーやパスワードはmacOSのKeychainにスコープごとに保存します。設定JSONには書きません。送信先は各サービスの公式API、ローカルAPIではlocalhostとループバックIPだけに制限しています。

## ローカルで動かすエンジン

### macOS標準

追加のアプリは不要です。macOSにインストールされている声から選べます。

### VOICEVOX互換API

[VOICEVOX](https://voicevox.hiroshiba.jp/)のほか、VOICEVOX Nemo、SHAREVOX、AivisSpeechなど同じAPIのエンジンが使えます。エンジンを起動してAPI URLを入力し、「話者一覧を取得」から話者を選びます。VOICEVOXの既定値は`http://127.0.0.1:50021`です。

### COEIROINK v2

[COEIROINK](https://coeiroink.com/)を起動し、API URL、話者UUID、スタイルIDを設定します。既定値は`http://127.0.0.1:50032`です。「話者一覧を取得」から組み合わせを選ぶこともできます。

### VOICEPEAK

[VOICEPEAK](https://www.ah-soft.com/voice/)の実行ファイルとナレーター名を指定します。標準の実行ファイルは`/Applications/voicepeak.app/Contents/MacOS/voicepeak`です。「話者一覧を取得」にはインストール済みナレーターだけが出ます。コマンドラインAPIの入力文字数制限で、長い発話は読み上げに失敗することがあります。

### VoiSona Talk

[VoiSona TalkのREST API](https://manual.voisona.com/ja/talk/pc/2b6e9bc7efb180ea86ccc6c7347e9ca6)を有効にしてから設定します。

1. API URL。既定値は`http://127.0.0.1:32766/api/talk/v1`
2. APIユーザー名。VoiSona Talkへログインしているメールアドレス
3. VoiSona TalkのAPI設定で作成したAPI用パスワード（ログイン用とは別にできます）
4. 「話者一覧を取得」でボイス、バージョン、言語を選択

### OpenAI互換ローカルAPI

OpenAIの`POST /v1/audio/speech`互換のローカル音声合成サーバーに接続できます。API URL、モデル名、声を設定し、必要なサーバーではBearerトークンも入れます。

[Irodori-TTS](https://github.com/Aratako/Irodori-TTS)は[Irodori-TTS-Server](https://github.com/Aratako/Irodori-TTS-Server)経由でこの方式で使えます。既定値はAPI URLが`http://127.0.0.1:8088/v1`、モデルが`irodori-tts`です。リファレンス音声を登録している場合は、そのIDを「声」へ入力します。

## クラウドAPI

いずれも発話テキストをサービスへ送信し、利用量に応じて料金がかかります。

### OpenAI

[OpenAIの音声生成API](https://developers.openai.com/api/reference/cli/resources/audio/subresources/speech/methods/create)を使います。APIキー、モデル、声を設定します。既定のモデルは`gpt-4o-mini-tts`です。対応するモデルでは「話し方の指示」も送れます。

### ElevenLabs

[ElevenLabsの音声生成API](https://elevenlabs.io/docs/api-reference/text-to-speech/convert)を使います。APIキーとモデルを入力し、「話者一覧を取得」からアカウントで利用できる声を選びます。既定のモデルは`eleven_multilingual_v2`です。

### Aivis Cloud API

[Aivis Cloud API](https://aivis-project.com/cloud-api/)を使います。APIキーと、AivisHubで確認できるモデルUUIDを設定します。限定公開モデルではモデルUUIDの代わりに`ak_`から始まるアクセスキーを指定できます。複数話者・スタイルを持つモデルでは、話者UUIDとスタイルIDも任意で指定できます。共通設定の速さと高さが効きます。

### Azure Speech

[Azure SpeechのText to Speech REST API](https://learn.microsoft.com/azure/ai-services/speech-service/rest-text-to-speech)を使います。SpeechリソースのAPIキーとリージョンを設定し、「話者一覧を取得」から声を選びます。既定のリージョンは`japaneast`です。共通設定の速さと高さが効きます。

### Google Cloud TTS

[Google Cloud Text-to-Speech API](https://cloud.google.com/text-to-speech/docs/reference/rest/v1/text/synthesize)を使います。Text-to-Speech APIを有効にしたプロジェクトのAPIキーを設定し、「話者一覧を取得」から声と言語を選びます。

### AITalk WebAPI

[AITalk WebAPI v5](https://www.ai-j.jp/manual/business/webapi/5/)を使います。利用には法人向けAITalk WebAPIの契約が必要です。契約時に発行されたユーザー名とパスワードを入力し、標準話者から選ぶか、契約しているカスタム話者の`speaker_name`を「声」へ入力します。共通設定の速さと高さが効きます。

### CoeFont Cloud

[CoeFont API v2](https://docs.coefont.cloud/)を使います。CoeFontのAPI情報ページで取得したアクセスキーとアクセスシークレットを設定し、「話者一覧を取得」から契約中のCoeFontを選びます。詳細画面のCoeFont UUIDを「声」へ直接入力することもできます。共通設定の速さと高さが効きます。使える声と料金は契約内容によります。

## SakuraScriptから読み上げを調整する

`\__v[disable]`以降は読み上げず、`\__v[alternate,テキスト]`で画面表示とは別の読みを指定できます。引数なしの`\__v`で通常の読み上げに戻ります。対応状況の詳細は[SakuraScript互換状況](../Reference/UKADOC-SakuraScript-Compatibility.md)へ。

## 音声認識を設定する

「本体設定」→「音声」で「マイクから音声を認識する」を有効にします。初回はmacOSからマイクと音声認識の許可を求められます。確定した認識結果は`OnVoiceRecognitionWord`でゴーストへ通知されます。

利用できる環境ではオンデバイス認識を選べます。選択した言語やmacOSの状態によっては利用できません。

