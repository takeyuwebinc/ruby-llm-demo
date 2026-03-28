# RubyLLM Agent機能 調査報告書

**作成日**: 2026/03/27
**ステータス**: Draft

## 概要

### 調査の背景

AquaLogicでは RubyLLM 1.14.0 を使用し、5つのAgentクラス（画像抽出、マニフェスト構造化、アクション提案、アクション提案更新、チャット）を運用している。RubyLLM の Agent 機能は v1.12.0（2026年2月14日）で導入された新しい機能であり、公式ドキュメントを体系的に調査して、Rails開発者が技術記事等で啓蒙する際に有効な機能群を整理する必要がある。

### 調査の目的

RubyLLM の Agent 機能について、Rails開発者への訴求力が高い機能群を特定し、実装サンプル付きで整理する。

### 調査範囲

- RubyLLM Agent API の全体像（DSL、ライフサイクル、Rails統合）
- Tool Calling の定義と実行フロー
- Agentic Workflows（マルチエージェント構成パターン）
- Structured Output（Schema DSL）
- ストリーミング + Turbo Streams 連携
- 制限事項・既知の問題点

調査範囲外: 画像生成、音声文字起こし、埋め込み（Agent以外の単機能）の詳細

## 調査内容

### 調査対象

- RubyLLM 公式ドキュメント（[rubyllm.com](https://rubyllm.com/)）
- GitHub リポジトリ（[crmne/ruby_llm](https://github.com/crmne/ruby_llm)）の Issue・Release Notes
- コミュニティでの評価・比較記事

### 調査方法

- 公式ドキュメント全ページの通読と情報抽出
- GitHub Issue（未解決30件）の確認
- 技術記事・Hacker News での評判調査

## 調査結果

### 1. Agent DSL — ActiveRecordライクなクラス定義

RubyLLM の Agent は `RubyLLM::Agent` を継承したクラスとして定義する（[公式ドキュメント: Agents](https://rubyllm.com/agents/)）。

#### 基本構文

```ruby
class SupportAgent < RubyLLM::Agent
  model "gemini-2.5-flash", provider: "vertexai"
  instructions "あなたはサポート担当のAIアシスタントです。"
  tools SearchDocs, LookupAccount
  temperature 0.2
end

response = SupportAgent.new.ask("APIキーのリセット方法を教えてください")
```

利用可能なクラスマクロ:

| マクロ | 用途 |
|--------|------|
| `model` | 使用するLLMモデルとプロバイダの指定 |
| `instructions` | システムプロンプトの設定 |
| `tools` | 利用可能なToolクラスの宣言 |
| `schema` | 出力スキーマの定義（構造化出力） |
| `temperature` | 応答のランダム性制御 |
| `thinking` | Extended Thinking の有効化 |
| `params` | 追加APIパラメータ |
| `headers` | カスタムHTTPヘッダ |
| `inputs` | ランタイム入力変数の宣言 |
| `chat_model` | Rails ActiveRecord統合の有効化 |
| `context` | 設定コンテキスト |

#### 訴求ポイント

Rails開発者にとって `model`, `instructions`, `tools` といったクラスマクロは、ActiveRecord の `belongs_to`, `validates`, `scope` と同じ宣言的パターンである。`RubyLLM.chat` による手続き的な呼び出しと比較すると、設定の再利用性と可読性が向上する。ただし、DSLの見た目が似ていることと実際の学習コストは別であり、Tool定義やストリーミング連携など Agent 固有の概念は別途習得が必要。

#### 動的な設定（ブロック・Lambda）

ランタイムに依存する値はブロックまたはLambdaで遅延評価できる（[公式ドキュメント: Agents](https://rubyllm.com/agents/)）。

```ruby
class WorkAssistant < RubyLLM::Agent
  chat_model Chat
  inputs :workspace

  # ブロックによる遅延評価
  instructions { "あなたは #{workspace.name} の管理を支援します" }

  # Lambda による遅延評価（ERBテンプレートの変数として渡す）
  instructions current_date: -> { Time.current.strftime("%Y-%m-%d") },
               user_name: -> { chat.user.display_name }

  # ランタイムのchatオブジェクトに依存するTool構成
  tools do
    [
      TodoTool.new(chat: chat),
      SearchTool.new(user: chat.user)
    ]
  end
end
```

`chat` オブジェクトは常にアクセス可能で、通常は `RubyLLM::Chat` のインスタンスを返す。`chat_model Chat` を宣言して ActiveRecord 統合を有効化した場合（詳細はセクション5参照）は、指定した ActiveRecordモデルのインスタンスを返す。ランタイムの `chat` に依存する値をクラスロード時に評価するとエラーになるため、必ずブロックまたはLambdaで包む必要がある。

#### プロンプトのファイル管理

引数なしの `instructions` 呼び出しで、規約ベースのERBテンプレートを自動参照する（[公式ドキュメント: Agents](https://rubyllm.com/agents/)）。

```ruby
class WorkAssistant < RubyLLM::Agent
  instructions  # → app/prompts/work_assistant/instructions.txt.erb を参照
end

# 名前空間付きクラスの場合
class Admin::SupportAgent < RubyLLM::Agent
  instructions  # → app/prompts/admin/support_agent/instructions.txt.erb を参照
end
```

ファイルが存在しない場合は `RubyLLM::PromptNotFoundError` が発生する。

### 2. Tool Calling — LLMとRubyコードの接続

Tool は `RubyLLM::Tool` を継承し、`description`, `params`, `execute` の3要素で構成する（[公式ドキュメント: Tools](https://rubyllm.com/tools/)）。

#### 基本構文

```ruby
class Weather < RubyLLM::Tool
  description "指定された場所の現在の天気を取得する"

  params do
    string :city, description: "都市名（例: 東京）"
  end

  def execute(city:)
    response = Faraday.get("https://api.weather.example.com/current?city=#{city}")
    JSON.parse(response.body)
  rescue Faraday::ConnectionFailed
    { error: "天気サービスに接続できません" }
  end
end
```

#### 実行フロー

Tool呼び出しは `chat.ask` の1回の呼び出し内で以下の手順が自動実行される（[公式ドキュメント: Tools](https://rubyllm.com/tools/)）:

1. LLMがクエリと利用可能なToolを分析
2. LLMがToolの呼び出しとパラメータを決定
3. RubyLLMが `execute` メソッドを呼び出し
4. 実行結果を `:tool` ロールのメッセージとしてLLMに返送
5. LLMが結果を踏まえて自然言語の応答を生成

開発者が明示的にToolを呼び出すコードを書く必要はない。

#### パラメータDSL（v1.9+）

ネストしたオブジェクト、配列、Union型をサポートする（[公式ドキュメント: Tools](https://rubyllm.com/tools/)）。

```ruby
class Scheduler < RubyLLM::Tool
  description "ミーティングを予約する"

  params do
    object :window, description: "予約時間帯" do
      string :start, description: "ISO8601形式の開始時刻"
      string :finish, description: "ISO8601形式の終了時刻"
    end

    array :participants, of: :string, description: "参加者のメールアドレス"

    any_of :format, description: "ミーティング形式" do
      string enum: %w[virtual in_person]
      null
    end
  end

  def execute(window:, participants:, format: nil)
    # 実装
  end
end
```

#### halt — Toolの実行結果を直接返す

`halt` を使うと、Tool実行後にLLMによる追加の応答生成をスキップし、Toolの出力をそのまま最終応答として返す（[公式ドキュメント: Tools](https://rubyllm.com/tools/)）。

```ruby
class SaveFileTool < RubyLLM::Tool
  description "コンテンツをファイルに保存する"
  param :path, desc: "ファイルパス"
  param :content, desc: "保存する内容"

  def execute(path:, content:)
    File.write(path, content)
    halt "#{path} に保存しました"
  end
end
```

用途: トークン節約（単純な確認応答）、サブエージェントへの委譲、正確な出力制御。

#### Tool Choice 制御（v1.13.0+）

LLMによるTool呼び出しの振る舞いを制御できる（[公式ドキュメント: Tools](https://rubyllm.com/tools/)）。

```ruby
# LLMが判断（デフォルト）
chat.with_tools(Weather, Calculator, choice: :auto)

# 必ずToolを呼ぶ
chat.with_tools(Weather, Calculator, choice: :required)

# 特定のToolを強制
chat.with_tools(Weather, Calculator, choice: :weather)

# Tool呼び出しを無効化
chat.with_tools(Weather, Calculator, choice: :none)

# 1応答あたりの呼び出し回数制御
chat.with_tools(Weather, Calculator, calls: :one)   # 1回のみ
chat.with_tools(Weather, Calculator, calls: :many)  # 複数回可
```

#### セキュリティ上の注意

公式ドキュメントは以下を明記している（[公式ドキュメント: Tools](https://rubyllm.com/tools/)）:

> `execute` メソッドに渡される引数は、AIモデルが会話に基づいて生成するものであり、潜在的に信頼できないユーザー入力として扱うこと。

具体的な禁止事項:
- `eval`, `system`, `send` の使用禁止
- SQLの直接補間禁止
- パラメータの型・範囲・形式のバリデーション必須
- 実行スコープの最小権限原則の適用

### 3. Structured Output — Schema DSL

Agent の出力を型安全な構造に強制する。3つの定義方法がある（[公式ドキュメント: Agents](https://rubyllm.com/agents/)）。

```ruby
# 方法1: インラインDSL
class CriticAgent < RubyLLM::Agent
  schema do
    string :verdict, enum: ["pass", "revise"]
    string :feedback
  end
end

# 方法2: 外部Schemaクラス（ruby_llm-schema gem）
class PersonSchema < RubyLLM::Schema
  string :name
  integer :age
  string :city, required: false
end

class ExtractAgent < RubyLLM::Agent
  schema PersonSchema
end

# 方法3: JSON Schemaハッシュ
class RawAgent < RubyLLM::Agent
  schema({
    type: "object",
    properties: {
      name: { type: "string" },
      score: { type: "integer" }
    },
    required: %w[name score]
  })
end
```

レスポンスの `content` は自動的にパースされたHashとして返される。Rails統合時はJSON文字列としてDBに永続化される。

### 4. Agentic Workflows — 純Rubyでのマルチエージェント構成

RubyLLMは5つのワークフローパターンを提供する。いずれも特別なフレームワークやDSLを使わず、純Rubyのクラスとメソッド呼び出しで構成する（[公式ドキュメント: Agentic Workflows](https://rubyllm.com/agentic-workflows/)）。

#### 4.1 Sequential（直列実行）

あるAgentの出力を次のAgentの入力として渡すパターン。

```ruby
class ResearchAgent < RubyLLM::Agent
  model "gemini-2.5-pro"
  instructions "トピックについて、信頼性の高い要点を簡潔にまとめてください。"
end

class WriterAgent < RubyLLM::Agent
  model "claude-sonnet-4-6"
  instructions "リサーチノートを元に、読みやすい記事を書いてください。"
end

class ResearchWriterWorkflow
  def create_article(topic)
    research = ResearchAgent.new.ask(topic).content
    WriterAgent.new.ask(research).content
  end
end
```

#### 4.2 Routing（タスク分類→専門Agent）

分類Agentがクエリを判別し、適切な専門Agentにルーティングする。モデルの使い分けを自動化できる。

```ruby
class CodeAgent < RubyLLM::Agent
  model "gpt-5.4"
  instructions "コーディングアシスタントです。正確で実用的な回答をしてください。"
end

class CreativeAgent < RubyLLM::Agent
  model "claude-opus-4-6"
  instructions "クリエイティブライティングアシスタントです。"
end

class TaskClassifierAgent < RubyLLM::Agent
  model "gpt-5-mini"
  instructions "リクエストを1語で分類してください: code, creative, factual"
end

class ModelRouterWorkflow
  def call(query)
    agent_for(query).new.ask(query).content
  end

  private

  def agent_for(query)
    case classify(query)
    when :code then CodeAgent
    when :creative then CreativeAgent
    else FactualAgent
    end
  end

  def classify(query)
    TaskClassifierAgent.new.ask(query).content.downcase.to_sym
  end
end
```

#### 4.3 Parallel（並列実行）

Async gem を使い、独立した分析を並行実行する。

```ruby
require 'async'

class SentimentAgent < RubyLLM::Agent
  instructions "テキストの感情を1語で返してください: positive, negative, neutral"
end

class SummaryAgent < RubyLLM::Agent
  instructions "テキストを1文で要約してください。"
end

class KeywordAgent < RubyLLM::Agent
  instructions "テキストから関連キーワードを5つ抽出してください。"
end

class ParallelAnalyzer
  def analyze(text)
    Async do |task|
      sentiment = task.async { SentimentAgent.new.ask(text).content }
      summary   = task.async { SummaryAgent.new.ask(text).content }
      keywords  = task.async { KeywordAgent.new.ask(text).content }

      {
        sentiment: sentiment.wait,
        summary:   summary.wait,
        keywords:  keywords.wait
      }
    end.wait
  end
end
```

RubyLLM は `Net::HTTP` を使用しており、Rubyの Fiber scheduler と協調する。そのため `Async` ブロック内では自動的にノンブロッキングになり、追加設定は不要（[公式ドキュメント: Async](https://rubyllm.com/async/)）。

#### 4.4 Fan-Out/Fan-In（並列分析→統合）

複数の専門Agentが並行して分析し、Synthesizer Agentが結果を統合する。

```ruby
class SecurityReviewAgent < RubyLLM::Agent
  model "claude-sonnet-4-6"
  instructions "コードのセキュリティ上の問題をレビューしてください。"
end

class PerformanceReviewAgent < RubyLLM::Agent
  model "gpt-5.4"
  instructions "コードのパフォーマンス問題をレビューしてください。"
end

class ReviewSynthesizerAgent < RubyLLM::Agent
  instructions "複数のレビュー結果を優先度順にまとめてください。"
end

class CodeReviewSystem
  def review_code(code)
    Async do |task|
      security    = task.async { SecurityReviewAgent.new.ask(code).content }
      performance = task.async { PerformanceReviewAgent.new.ask(code).content }

      ReviewSynthesizerAgent.new.ask(
        "セキュリティ:\n#{security.wait}\n\n" \
        "パフォーマンス:\n#{performance.wait}"
      ).content
    end.wait
  end
end
```

#### 4.5 Evaluator-Optimizer（品質保証ループ）

Draft Agentが生成→Critic Agentが評価→不合格なら再生成、を最大N回繰り返す。

```ruby
class DraftAgent < RubyLLM::Agent
  instructions "タスクに対して最善のドラフト回答を作成してください。"
end

class CriticAgent < RubyLLM::Agent
  schema do
    string :verdict, enum: ["pass", "revise"],
           description: "ドラフトの合否判定"
    string :feedback,
           description: "改善のための具体的なフィードバック"
  end
  instructions "ドラフトをタスクの要件と照らし合わせて評価してください。"
end

class EvaluatorOptimizerWorkflow
  MAX_ROUNDS = 3

  def call(task)
    draft = DraftAgent.new.ask(task).content

    MAX_ROUNDS.times do
      verdict, feedback = review(task:, draft:)
      return draft if verdict == "pass"

      draft = revise(task:, draft:, feedback:)
    end

    draft
  end

  private

  def review(task:, draft:)
    result = CriticAgent.new.ask(
      "タスク:\n#{task}\n\nドラフト:\n#{draft}"
    ).content
    [result.fetch("verdict"), result.fetch("feedback")]
  end

  def revise(task:, draft:, feedback:)
    DraftAgent.new.ask(
      "タスク:\n#{task}\n\n現在のドラフト:\n#{draft}\n\nフィードバック:\n#{feedback}"
    ).content
  end
end
```

### 5. Rails統合

#### acts_as_chat による永続化

Rails ジェネレータでChat/Message/ToolCallモデルを一括生成できる（[公式ドキュメント: Rails](https://rubyllm.com/rails/)）。

```bash
bin/rails generate ruby_llm:install
bin/rails db:migrate
```

```ruby
class Chat < ApplicationRecord
  acts_as_chat
  belongs_to :user, optional: true
end

class Message < ApplicationRecord
  acts_as_message
  has_many_attached :attachments
  # content の presence バリデーションは付けてはいけない
  # （ストリーミング時に空のassistantメッセージが先に作成されるため）
end

class ToolCall < ApplicationRecord
  acts_as_tool_call
end
```

#### Agent + chat_model によるRails統合

```ruby
class SupportAgent < RubyLLM::Agent
  chat_model Chat  # ActiveRecord統合を有効化
  model "gemini-2.5-flash", provider: "vertexai"
  instructions "あなたはサポート担当です。"
  tools SearchDocs
end

# 新規チャット作成（設定がDBに永続化される）
chat = SupportAgent.create!(user: current_user)

# 既存チャットの再開（ランタイム設定のみ適用、DB更新なし）
chat = SupportAgent.find(params[:id])
```

`create`/`create!` と `find` でinstructionsの永続化挙動が異なる点に注意が必要。

#### Turbo Streams によるストリーミング

```ruby
# app/jobs/chat_stream_job.rb
class ChatStreamJob < ApplicationJob
  def perform(chat_id)
    chat = Chat.find(chat_id)

    chat.complete do |chunk|
      assistant_message = chat.messages.last
      if chunk.content
        assistant_message.broadcast_append_chunk(chunk.content)
      end
    end
  end
end

# app/models/message.rb
class Message < ApplicationRecord
  acts_as_message

  def broadcast_append_chunk(chunk_content)
    broadcast_append_to "chat_#{chat_id}",
      target: "message_#{id}_content",
      partial: "messages/content",
      locals: { content: chunk_content }
  end
end
```

Action Cable はメッセージを並行処理するため、トークンの到着順序が保証されない。公式ドキュメントはクライアント側でのメッセージ並べ替えを推奨している（[公式ドキュメント: Rails](https://rubyllm.com/rails/)）。

#### v1.14.0 のジェネレータ群

```bash
bin/rails generate ruby_llm:install         # 基盤インストール
bin/rails generate ruby_llm:chat_ui         # Tailwind チャットUI
bin/rails generate ruby_llm:agent Support   # Agentクラス生成
bin/rails generate ruby_llm:tool Weather    # Toolクラス生成
bin/rails generate ruby_llm:schema Product  # Schemaクラス生成
```

### 6. エラーハンドリングとリトライ

#### エラー階層

RubyLLMは階層的なエラークラスを提供する（[公式ドキュメント: Error Handling](https://rubyllm.com/error-handling/)）。

| エラークラス | HTTPステータス | 用途 |
|------------|--------------|------|
| `BadRequestError` | 400 | 無効なリクエスト |
| `UnauthorizedError` | 401 | API認証失敗 |
| `RateLimitError` | 429 | レート制限 |
| `ContextLengthExceededError` | — | トークン上限超過 |
| `ServerError` | 500 | プロバイダ障害 |
| `ServiceUnavailableError` | 502/503/504 | サービス停止 |
| `OverloadedError` | 529 | サービス過負荷 |

#### 自動リトライ

ネットワークタイムアウト、429、500系エラーに対して自動リトライする。`ContextLengthExceededError` はリトライ対象外。

```ruby
RubyLLM.configure do |config|
  config.max_retries = 5          # デフォルト: 3
  config.retry_interval = 0.5     # デフォルト: 0.1
  config.retry_backoff_factor = 2 # デフォルト: 2
end
```

#### Tool内のエラーハンドリング

- 回復可能なエラー: `{ error: "メッセージ" }` を返す → LLMが再試行を判断
- 回復不可能なエラー: 例外をraiseする → 処理を中断

```ruby
def execute(city:)
  return { error: "都市名が短すぎます" } if city.length < 2

  fetch_weather(city)
rescue Faraday::ConnectionFailed
  { error: "天気サービスに接続できません" }
end
```

### 7. エコシステム

RubyLLM 周辺の公式エコシステム gem（[公式ドキュメント: Ecosystem](https://rubyllm.com/ecosystem/)）:

| gem | 用途 |
|-----|------|
| [ruby_llm-schema](https://github.com/danielfriis/ruby_llm-schema) | JSON Schema 定義用DSL |
| [ruby_llm-mcp](https://github.com/patvice/ruby_llm-mcp) | Model Context Protocol サーバー連携 |
| [ruby_llm-instrumentation](https://github.com/sinaptia/ruby_llm-instrumentation) | ActiveSupport::Notifications 計装 |
| [ruby_llm-monitoring](https://github.com/sinaptia/ruby_llm-monitoring) | コスト・スループット・エラー監視ダッシュボード |
| [ruby_llm-red_candle](https://github.com/scientist-labs/ruby_llm-red_candle) | 量子化GGUFモデルによるローカルLLM実行 |
| [opentelemetry-instrumentation-ruby_llm](https://github.com/thoughtbot/opentelemetry-instrumentation-ruby_llm) | OpenTelemetry トレーシング |

## 分析・考察

### Rails開発者への訴求力が高い機能群

以下の分類は、公式ドキュメントの機能説明と AquaLogic での実装経験に基づく主観的な整理であり、ユーザー調査等の定量的根拠はない。

#### 導入障壁が低い機能

1. **Agent DSL**: ActiveRecordと同じ宣言的パターンのクラスマクロ。ただし、Tool定義・ストリーミング連携等の Agent 固有概念は別途習得が必要
2. **Railsジェネレータ**: `rails generate ruby_llm:install` 1コマンドで Chat/Message/ToolCall が揃う
3. **Structured Output**: `schema do; string :name; integer :age; end` でLLMの出力を型制約できる

#### LLM連携の中核機能

4. **Tool Calling**: `execute` メソッドを書くだけでLLMが適切なタイミングでRubyコードを呼び出す
5. **Agentic Workflows**: 5パターンが純Rubyで構成できる。LangChain/LangGraph 等の外部フレームワークが不要な反面、ワークフローの状態管理・可視化・デバッグは自前で実装する必要がある
6. **Turbo Streams連携**: `broadcast_append_to` によるリアルタイムストリーミングが Hotwire の既知パターンで実装できる

#### 本番運用で重要になる機能

7. **エラー階層と自動リトライ**: プロバイダ障害に対する回復性が組み込み済み
8. **Tool Choice制御**: `choice: :required` で確実にToolを呼ばせる、`choice: :none` で無効化する等のきめ細かい制御
9. **halt**: サブエージェント委譲時のトークン節約

### 技術記事での実装サンプル候補

以下は公式ドキュメントのコード例を基にした段階的な構成案:

**サンプル1: Agent + Schema で構造化データ抽出（入門向け）**

自然言語テキストから型安全な構造を抽出する最小例。LLMの出力が `Hash` として返ることのインパクトが大きい。

```ruby
class SentimentSchema < RubyLLM::Schema
  string :sentiment, description: "positive, negative, neutral のいずれか"
  number :confidence, description: "確信度（0.0〜1.0）"
  string :reason, description: "判定理由"
end

class SentimentAgent < RubyLLM::Agent
  model "gemini-2.5-flash", provider: "vertexai"
  schema SentimentSchema
  instructions "テキストの感情分析を行ってください。"
end

result = SentimentAgent.new.ask("今日の水質検査は全て正常値でした！")
# => {"sentiment"=>"positive", "confidence"=>0.95, "reason"=>"..."}
```

**サンプル2: Agent + Tool で外部API連携（初中級向け）**

LLMが状況に応じてRubyコードを呼び出すデモ。Tool定義の簡潔さと、呼び出し判断がLLMに委ねられることの驚きが訴求力になる。

```ruby
class FetchWeather < RubyLLM::Tool
  description "都市の現在の天気を取得する"

  params do
    string :city, description: "都市名"
  end

  def execute(city:)
    response = Faraday.get(
      "https://api.open-meteo.com/v1/forecast",
      { latitude: geocode(city)[:lat], longitude: geocode(city)[:lon],
        current: "temperature_2m,wind_speed_10m" }
    )
    JSON.parse(response.body)["current"]
  end
end

class WeatherAssistant < RubyLLM::Agent
  model "gemini-2.5-flash", provider: "vertexai"
  tools FetchWeather
  instructions "天気に関する質問に回答してください。必要に応じてツールを使ってください。"
end

response = WeatherAssistant.new.ask("東京の天気は？")
# LLMが自動的にFetchWeatherを呼び出し、結果を自然言語で回答
```

**サンプル3: Evaluator-Optimizer パターン（中級向け）**

LLM出力の品質を別のLLMが評価し、不合格なら再生成するループ。3クラス・約45行で品質保証の仕組みが構成できる。上記セクション4.5のコード例がそのまま使える。

**サンプル4: Rails統合 + Turbo Streams チャット（中級向け）**

`rails generate ruby_llm:install` → `rails generate ruby_llm:chat_ui` → Agent定義 → ストリーミングチャットUI が数分で動く。Rails開発者にとって「AIチャットがこの手順で作れる」という体験は訴求力が高い。

### リスクと制約

#### 未解決の技術的問題

- **Vertex AI + Tool Calling の不具合**: `gemini-3.1-flash-lite-preview` で tool calling が動作しない（[GitHub Issue #678](https://github.com/crmne/ruby_llm/issues/678)）。AquaLogicが使用する Vertex AI 環境では、モデル選択によって同種の問題に遭遇する可能性がある。ワークアラウンドとしてモデルを `gemini-2.5-flash` 等の安定版に固定する対応が考えられる
- **Bedrock Streaming + Thinking**: ストリーミングチャンクで thinking content が欠落する（[GitHub Issue #702](https://github.com/crmne/ruby_llm/issues/702)）。Bedrock経由でClaude等を使用し、Extended Thinkingとストリーミングを併用する場合に影響する
- **ActiveRecord with_tool/with_tools のリセット問題**: 会話途中でToolを変更するとメッセージがリセットされる（[GitHub PR #689](https://github.com/crmne/ruby_llm/pull/689) で修正中）。Tool構成を動的に変更するユースケースでは注意が必要

#### 設計上の制約

- **Agent機能の成熟度**: v1.12.0（2026年2月14日）で導入され、報告書作成時点で約1.5ヶ月。v1.13.0でAgent関連の複数バグ修正（schema + tool call の競合、instruction永続化等）が行われており、エッジケースが継続的に発見・修正されている段階
- **Async対応**: Agent固有のAsync対応はなく、Chat レベルの Fiber 対応に依存。Agent内部でのステート管理と並行実行の組み合わせについて公式ドキュメントに言及がない
- **プロンプト管理**: 組み込みのERBテンプレート方式と、外部プロンプト管理（Langfuse等）は別アプローチ。併用する場合は自前で統合する必要がある（AquaLogicの `LangfuseObservable` がその例）。技術記事で紹介する際は、ERBテンプレート方式を前提として書くか、外部管理との統合パターンも示すかを決める必要がある
- **純Rubyワークフローの代償**: Agentic Workflows は LangChain/LangGraph 等の外部フレームワークなしで構成できるが、これはワークフローの状態管理、条件分岐のデバッグ、実行フローの可視化を自前で実装することを意味する。ワークフローが複雑化した場合の保守性は開発者の設計力に依存する
- **`ruby_llm-agents` との混同**: 同名の別gem（[adham90/ruby_llm-agents](https://github.com/adham90/ruby_llm-agents)）が存在し、プロダクションモニタリング・コスト管理等の機能を提供する。RubyLLM本体のAgent機能とは別物であり、記事執筆時に混同を避ける必要がある

#### 依存関係

公式サイトでは「依存は Faraday, Zeitwerk, Marcel の3つのみ」と記載されている（[rubyllm.com](https://rubyllm.com/)）が、gemspec上の実際の依存は9つ（base64, event_stream_parser, faraday, faraday-multipart, faraday-net_http, faraday-retry, marcel, ruby_llm-schema, zeitwerk）である。公式の「3つ」はアプリケーション開発者が意識する主要依存を指していると考えられるが、正確ではない。HTTP クライアントは Faraday に固定される。

## 結論・推奨事項

### 結論

RubyLLM の Agent 機能は、Rails開発者が既知のパターン（クラスマクロ、ActiveRecord統合、ジェネレータ）でLLMアプリケーションを構築できる設計になっている。技術記事での啓蒙に有効な特徴は以下の通り。

**訴求力のある機能:**
1. **Agent DSL の宣言的構文**: ActiveRecordと同じパターンで馴染みやすい
2. **Tool Calling の自動実行フロー**: `execute` メソッドを書くだけでLLMがRubyコードを呼ぶ
3. **純Ruby による Agentic Workflows**: 5パターンが特別なフレームワークなしで構成可能

**記事で併記すべき制約:**
1. **成熟度**: v1.12.0（2026年2月）導入から約1.5ヶ月。v1.13.0で複数のAgent関連バグが修正されており、エッジケースが継続的に発見されている段階
2. **Vertex AI との互換性**: 一部モデル（gemini-3.1-flash-lite-preview）で tool calling が動作しない未解決Issue（#678）がある
3. **純Rubyアプローチの代償**: ワークフローの状態管理・可視化・デバッグは自前実装になる。ワークフローが複雑化した場合の保守性は、LangChain/LangGraph 等のフレームワークが提供する構造化された抽象化の方が有利な場面もある
4. **プロンプト管理**: ERBテンプレート方式が組み込みだが、Langfuse等の外部管理との統合は自前実装が必要

### 推奨事項

1. **技術記事の構成案**: Agent + Schema（入門）→ Agent + Tool（初中級）→ Evaluator-Optimizer（中級）の段階的な構成を推奨する
   - 理由: 読者が段階的にRubyLLMの能力を理解でき、各サンプルが独立して動作するため記事のどこからでも試せる
   - 根拠: 公式ドキュメントも Getting Started → Core Features（Chat, Tools）→ Advanced（Agents, Agentic Workflows）の段階的構成を採用している

2. **AquaLogicの実例を活用**: 実プロダクトでの使用例（画像からの水質データ抽出、マニフェスト構造化、チャットアシスタント）を具体的なユースケースとして紹介することで、「実際に動いている」説得力を付加できる
   - 理由: 汎用的なサンプルコードより、実際のプロダクトコードの方が読者の信頼を得やすい
   - 根拠: AquaLogicの5つのAgentクラスはそれぞれ異なるパターン（一括処理、対話型チャット、Tool利用）を使い分けており、RubyLLMの機能の幅を示す好例となる
   - 注意: AquaLogicではプロンプト管理にLangfuseを使用しており、RubyLLM組み込みのERBテンプレート方式とは異なる。記事で紹介する際はこの差異を明示する必要がある

3. **制約事項の明記**: Agent機能の成熟度、Vertex AI での互換性問題、純Rubyアプローチの保守性トレードオフ、プロンプト管理の外部連携コストは、記事内で明記する
   - 理由: 制約を隠した記事は読者が実装時に問題に直面し、技術への不信感につながる
   - 根拠: GitHub Issue #678（Vertex AI）、PR #689（ActiveRecord tool reset）が未解決。Agent機能自体がv1.12.0（2026年2月）導入の新機能

### 次のアクション

- [ ] 技術記事のアウトライン作成（対象読者・掲載媒体の決定）
- [ ] サンプルコードの動作検証（特にEvaluator-Optimizerパターン）
- [ ] AquaLogicの実装例から記事に引用可能な箇所の選定

## 参考資料

- [RubyLLM 公式ドキュメント](https://rubyllm.com/)
  - [Agents](https://rubyllm.com/agents/)
  - [Tools](https://rubyllm.com/tools/)
  - [Rails Integration](https://rubyllm.com/rails/)
  - [Agentic Workflows](https://rubyllm.com/agentic-workflows/)
  - [Streaming](https://rubyllm.com/streaming/)
  - [Error Handling](https://rubyllm.com/error-handling/)
  - [Async](https://rubyllm.com/async/)
  - [Ecosystem](https://rubyllm.com/ecosystem/)
- [GitHub: crmne/ruby_llm](https://github.com/crmne/ruby_llm)
- [GitHub: crmne/ruby_llm Releases](https://github.com/crmne/ruby_llm/releases)
- [GitHub: adham90/ruby_llm-agents](https://github.com/adham90/ruby_llm-agents)（別gem、本体のAgent機能とは別物）
