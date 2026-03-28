# RubyLLM デモアプリ — 技術ブログ記事作成アシスタント 機能設計書

**作成日**: 2026/03/28
**ステータス**: Draft
**入力文書**:
- `docs/requirements/requirements.md`（要件定義書）
- `docs/glossary/glossary.md`（用語集）
- `docs/rubyllm-agent-features.md`（RubyLLM Agent機能 調査報告書）

---

## 1. 概要

### 1.1 設計方針

本設計書は、RubyLLM の Agent 機能（v1.12.0+）を1つの Rails アプリケーション内で網羅的に実証するデモアプリの機能設計を定義する。

- **可読性重視**: デモアプリとして、コードを読む技術記事の読者が各機能の使い方を即座に理解できることを最優先する。過度な抽象化・メタプログラミングは避ける
- **RubyLLM 機能の実証が主目的**: Agent DSL、Tool Calling、Structured Output、Agentic Workflows（5パターン）、Rails 統合、エラーハンドリングを1つのワークフロー内で自然に使用する構成とする
- **単一責任**: 各 Agent、Tool、Schema クラスは1つの役割のみを担う
- **純 Ruby 実装**: 全 Tool は外部 API を使用せず、文字列操作・正規表現・統計計算で実装する

### 1.2 前提条件

| 項目 | 仕様 |
|------|------|
| Ruby | 最新安定版 |
| Rails | 最新安定版 |
| RubyLLM | 最新安定版（v1.14.0+） |
| LLMプロバイダ | Gemini API（Google AI Studio 経由） |
| LLMモデル | `gemini-2.5-flash`（全 Agent 共通） |
| 非同期処理 | Async gem（Fiber scheduler ベース） |
| CSS | Tailwind CSS（`ruby_llm:chat_ui` ジェネレータ付属） |
| フロントエンド | Hotwire（Turbo + Stimulus） |
| データベース | SQLite |
| バックグラウンドジョブ | Solid Queue または Active Job（Rails 標準） |

---

## 2. アプリケーション構成

### 2.1 ディレクトリ構成

```
app/
├── agents/                    # RubyLLM::Agent サブクラス群（11クラス）
│   ├── classifier_agent.rb
│   ├── research_agent.rb
│   ├── writer_agent.rb
│   ├── seo_analyzer_agent.rb
│   ├── readability_analyzer_agent.rb
│   ├── technical_accuracy_agent.rb
│   ├── grammar_reviewer_agent.rb
│   ├── structure_reviewer_agent.rb
│   ├── technical_reviewer_agent.rb
│   ├── synthesizer_agent.rb
│   └── critic_agent.rb
├── tools/                     # RubyLLM::Tool サブクラス群（6クラス）
│   ├── character_count_tool.rb
│   ├── keyword_extract_tool.rb
│   ├── readability_score_tool.rb
│   ├── seo_check_tool.rb
│   ├── code_block_analyzer_tool.rb
│   └── article_export_tool.rb
├── schemas/                   # RubyLLM::Schema サブクラス（1クラス）
│   └── review_result_schema.rb
├── workflows/                 # 統合ワークフロー制御クラス
│   └── article_workflow.rb
├── models/                    # ActiveRecord モデル
│   ├── chat.rb
│   ├── message.rb
│   ├── tool_call.rb
│   └── application_record.rb
├── prompts/                   # ERB テンプレート（instructions 用）
│   └── research_agent/
│       └── instructions.txt.erb
├── controllers/               # Rails コントローラ
│   ├── chats_controller.rb
│   └── messages_controller.rb
├── views/                     # チャット UI（ruby_llm:chat_ui ベース）
│   ├── chats/
│   │   ├── index.html.erb
│   │   └── show.html.erb
│   ├── messages/
│   │   ├── _message.html.erb
│   │   └── _content.html.erb
│   └── layouts/
│       └── application.html.erb
├── jobs/                      # バックグラウンドジョブ
│   └── chat_stream_job.rb
└── channels/                  # Action Cable チャネル
    └── chat_channel.rb
```

### 2.2 主要ファイル一覧

| ファイル | 役割 | 対応要件 |
|---------|------|---------|
| `app/agents/classifier_agent.rb` | 記事タイプ分類（Routing） | FR-010 |
| `app/agents/research_agent.rb` | トピックリサーチ（Sequential） | FR-011 |
| `app/agents/writer_agent.rb` | 記事ドラフト生成・改善（Sequential, Evaluator-Optimizer） | FR-012 |
| `app/agents/seo_analyzer_agent.rb` | SEO 分析（Parallel） | FR-018 |
| `app/agents/readability_analyzer_agent.rb` | 可読性分析（Parallel） | FR-019 |
| `app/agents/technical_accuracy_agent.rb` | 技術正確性チェック（Parallel） | FR-020 |
| `app/agents/grammar_reviewer_agent.rb` | 文法レビュー（Fan-Out/Fan-In） | FR-013 |
| `app/agents/structure_reviewer_agent.rb` | 構成レビュー（Fan-Out/Fan-In） | FR-014 |
| `app/agents/technical_reviewer_agent.rb` | 技術レビュー（Fan-Out/Fan-In） | FR-015 |
| `app/agents/synthesizer_agent.rb` | レビュー統合（Fan-Out/Fan-In） | FR-016 |
| `app/agents/critic_agent.rb` | 品質評価（Evaluator-Optimizer） | FR-017 |
| `app/tools/character_count_tool.rb` | 文字数カウント（通常の Tool Calling） | FR-030 |
| `app/tools/keyword_extract_tool.rb` | キーワード抽出（バリデーション） | FR-031 |
| `app/tools/readability_score_tool.rb` | 可読性スコア算出（ネストパラメータ） | FR-032 |
| `app/tools/seo_check_tool.rb` | SEO チェック（配列パラメータ） | FR-033 |
| `app/tools/code_block_analyzer_tool.rb` | コードブロック解析（回復可能なエラー） | FR-034 |
| `app/tools/article_export_tool.rb` | 記事エクスポート（halt） | FR-035 |
| `app/schemas/review_result_schema.rb` | レビュー結果 Schema（外部 Schema クラス） | FR-041 |
| `app/workflows/article_workflow.rb` | 統合ワークフロー制御 | FR-001 |
| `app/prompts/research_agent/instructions.txt.erb` | ResearchAgent の instructions テンプレート（ERBテンプレート単独実証） | FR-011 |
| `app/models/chat.rb` | チャット永続化（acts_as_chat） | FR-050 |
| `app/models/message.rb` | メッセージ永続化（acts_as_message） | FR-050 |
| `app/models/tool_call.rb` | Tool 呼び出し永続化（acts_as_tool_call） | FR-050 |
| `app/jobs/chat_stream_job.rb` | ストリーミング配信ジョブ | FR-052 |
| `config/initializers/ruby_llm.rb` | RubyLLM 設定（API キー、リトライ） | FR-061 |

---

## 3. 統合ワークフロー設計

### 3.1 ArticleWorkflow クラス詳細設計

`ArticleWorkflow` は統合ワークフロー全体を制御する純 Ruby クラスである。Agent ではない。各ステップの呼び出し、データの受け渡し、Evaluator-Optimizer ループの制御を担当する。

#### 公開インターフェース

```ruby
class ArticleWorkflow
  MAX_ROUNDS = 3

  # @param topic [String] ユーザーが入力したトピック
  # @param chat [Chat] Turbo Streams broadcast 用の Chat インスタンス
  # @return [String] 完成した記事テキスト
  def call(topic:, chat:)
    # Step 1: Routing — 記事タイプ分類
    classification = classify(topic)

    # Step 2: Sequential — リサーチ → 執筆
    research = research_topic(topic, classification)
    draft = write_draft(research, classification)

    # Step 3: Parallel — 3つの分析を並行実行
    analysis_results = analyze_in_parallel(draft)

    # Step 4: Fan-Out/Fan-In — 3つのレビュー → 統合
    synthesis = review_and_synthesize(draft)

    # Step 5: Evaluator-Optimizer — 品質評価ループ
    final_article = evaluate_and_optimize(
      draft:, analysis_results:, synthesis:, classification:, research:
    )

    final_article
  end

  private

  attr_reader :chat

  # ... 各ステップのプライベートメソッド（後述）
end
```

#### 各ステップのメソッド分割とデータの受け渡し

**Step 1: classify（Routing パターン）**

```ruby
private

def classify(topic)
  broadcast_progress("記事タイプを分類中...")

  result = ClassifierAgent.new.ask(topic).content
  # result => { "article_type" => "tutorial", "reasoning" => "..." }
  result
end
```

- 入力: `topic`（String — ユーザー入力テキスト）
- 出力: `classification`（Hash — `{ "article_type" => String, "reasoning" => String }`）
- ClassifierAgent の Structured Output により、常に Hash が返る

**Step 2: research_topic + write_draft（Sequential パターン）**

```ruby
def research_topic(topic, classification)
  broadcast_progress("リサーチ中...")

  article_type = classification.fetch("article_type")
  ResearchAgent.new.ask(
    "トピック: #{topic}\n記事タイプ: #{article_type}\n" \
    "このトピックについて記事執筆に必要な情報をリサーチしてください。"
  ).content
end

def write_draft(research, classification)
  broadcast_progress("記事を執筆中...")

  article_type = classification.fetch("article_type")

  # Tool Choice 制御の実証:
  # Agent DSL の tools マクロでは choice: オプションを指定しない。
  # ワークフロー側で RubyLLM.chat を直接使い、with_tools の choice: :required で
  # CharacterCountTool の呼び出しを強制する。
  writer = WriterAgent.new(article_type:)

  RubyLLM.chat(model: "gemini-2.5-flash")
    .with_tools(CharacterCountTool, choice: :required)
    .ask(
      "あなたは技術ブログの執筆専門家です。\n\n" \
      "以下のリサーチ結果を元に#{article_type}形式の記事を執筆してください。" \
      "文字数を CharacterCountTool で確認してください。\n\n#{research}"
    ).content
end
```

- ResearchAgent 入力: `topic` + `article_type`（String）
- ResearchAgent 出力: `research`（String — リサーチ結果テキスト）
- write_draft は Tool Choice 制御（`choice: :required`）の実証のため、`RubyLLM.chat` を直接使用する。Agent 経由での Tool Choice 制御は調査報告書で確認できないため、`RubyLLM.chat` + `with_tools` で CharacterCountTool の呼び出しを強制するアプローチを採用
- WriterAgent 自体は `inputs :article_type` と `tools CharacterCountTool` を宣言し、Agent DSL の実証として独立して利用可能（Evaluator-Optimizer の改善ループでは WriterAgent を使用）

**Step 3: analyze_in_parallel（Parallel パターン）**

```ruby
require 'async'

def analyze_in_parallel(draft)
  broadcast_progress("分析中...")

  Async do |task|
    seo_task = task.async do
      SEOAnalyzerAgent.new.ask(
        "以下の記事をSEO観点で分析してください。\n\n#{draft}"
      ).content
    end

    readability_task = task.async do
      ReadabilityAnalyzerAgent.new.ask(
        "以下の記事の可読性を分析してください。\n\n#{draft}"
      ).content
    end

    technical_task = task.async do
      TechnicalAccuracyAgent.new.ask(
        "以下の記事の技術的正確性をチェックしてください。\n\n#{draft}"
      ).content
    end

    {
      seo: seo_task.wait,
      readability: readability_task.wait,
      technical: technical_task.wait
    }
  end.wait
end
```

- 入力: `draft`（String）
- 出力: `analysis_results`（Hash — `{ seo: String, readability: String, technical: String }`）
- Async gem の `task.async` で3つの Agent を並行実行。RubyLLM の `Net::HTTP` は Fiber scheduler と協調するため、ノンブロッキングで動作する

**Step 4: review_and_synthesize（Fan-Out/Fan-In パターン）**

```ruby
def review_and_synthesize(draft)
  broadcast_progress("レビュー中...")

  reviews = Async do |task|
    grammar_task = task.async do
      GrammarReviewerAgent.new.ask(
        "以下の記事の文法・表現をレビューしてください。\n\n#{draft}"
      ).content
    end

    structure_task = task.async do
      StructureReviewerAgent.new.ask(
        "以下の記事の構成・論理展開をレビューしてください。\n\n#{draft}"
      ).content
    end

    technical_task = task.async do
      TechnicalReviewerAgent.new.ask(
        "以下の記事の技術的正確性をレビューしてください。\n\n#{draft}"
      ).content
    end

    {
      grammar: grammar_task.wait,
      structure: structure_task.wait,
      technical: technical_task.wait
    }
  end.wait

  # Fan-In: SynthesizerAgent が統合
  SynthesizerAgent.new.ask(
    "以下の3つのレビュー結果を統合し、優先度順のフィードバックをまとめてください。\n\n" \
    "【文法レビュー】\n#{format_review(reviews[:grammar])}\n\n" \
    "【構成レビュー】\n#{format_review(reviews[:structure])}\n\n" \
    "【技術レビュー】\n#{format_review(reviews[:technical])}"
  ).content
end

def format_review(review)
  return review if review.is_a?(String)

  "スコア: #{review['score']}/100\n" \
  "問題点: #{review['issues']&.join(', ')}\n" \
  "改善提案: #{review['suggestions']}"
end
```

- Fan-Out 入力: `draft`（String）
- Fan-Out 出力: 各レビュアーAgent の Structured Output（Hash — ReviewResultSchema 準拠）
- Fan-In 入力: 3つのレビュー結果を整形した文字列
- Fan-In 出力: `synthesis`（String — 統合レビューテキスト）

**Step 5: evaluate_and_optimize（Evaluator-Optimizer パターン）**

```ruby
def evaluate_and_optimize(draft:, analysis_results:, synthesis:, classification:, research:)
  broadcast_progress("品質評価中...")

  current_draft = draft

  MAX_ROUNDS.times do |round|
    result = CriticAgent.new.ask(
      "以下の記事を総合的に評価してください。\n\n" \
      "【記事】\n#{current_draft}\n\n" \
      "【分析結果】\nSEO: #{analysis_results[:seo]}\n" \
      "可読性: #{analysis_results[:readability]}\n" \
      "技術正確性: #{analysis_results[:technical]}\n\n" \
      "【統合レビュー】\n#{synthesis}"
    ).content

    verdict = result.fetch("verdict")
    feedback = result.fetch("feedback")

    if verdict == "pass"
      broadcast_progress("品質評価: 合格（#{round + 1}回目）")
      return export_article(current_draft, classification)
    end

    broadcast_progress("改善中...（#{round + 1}/#{MAX_ROUNDS}回目）")

    current_draft = WriterAgent.new(article_type: classification.fetch("article_type")).ask(
      "以下のフィードバックに基づいて記事を改善してください。\n\n" \
      "【現在の記事】\n#{current_draft}\n\n" \
      "【フィードバック】\n#{feedback}"
    ).content
  end

  # MAX_ROUNDS 到達時も最終ドラフトをエクスポートして返す
  broadcast_progress("完成！")
  export_article(current_draft, classification)
end
```

- 入力: `draft`, `analysis_results`, `synthesis`, `classification`, `research`
- 出力: `final_article`（String — Markdown フロントマター付きの最終記事テキスト）
- `MAX_ROUNDS = 3` で改善ループを制限
- CriticAgent の Structured Output（`verdict` / `feedback`）でループ継続を判断
- 合格時・ループ上限到達時ともに `export_article` で ArticleExportTool を使い、`halt` により整形済み Markdown を直接返却する

**Step 6: export_article（ArticleExportTool による最終整形）**

```ruby
def export_article(article, classification)
  broadcast_progress("記事をエクスポート中...")

  article_type = classification.fetch("article_type")

  # ArticleExportTool を持つ RubyLLM.chat で halt による直接返却を実証
  RubyLLM.chat(model: "gemini-2.5-flash")
    .with_tools(ArticleExportTool)
    .ask(
      "以下の記事を ArticleExportTool でエクスポートしてください。\n\n" \
      "記事タイプ: #{article_type}\n\n#{article}"
    ).content
end
```

- 入力: `article`（String — 完成記事テキスト）、`classification`（Hash）
- 出力: Markdown フロントマター付き記事テキスト（String）
- ArticleExportTool 内の `halt` により、LLM の追加応答生成をスキップし、整形済み Markdown をそのまま返す

#### エラーハンドリング

```ruby
def call(topic:, chat:)
  @chat = chat

  classification = classify(topic)
  research = research_topic(topic, classification)
  draft = write_draft(research, classification)
  analysis_results = analyze_in_parallel(draft)
  synthesis = review_and_synthesize(draft)
  final_article = evaluate_and_optimize(
    draft:, analysis_results:, synthesis:, classification:, research:
  )
  final_article
rescue RubyLLM::RateLimitError
  broadcast_progress("レート制限に達しました。しばらくお待ちください。")
  nil
rescue RubyLLM::ContextLengthExceededError
  broadcast_progress("コンテキスト長の上限を超えました。トピックを絞ってお試しください。")
  nil
rescue RubyLLM::ServerError, RubyLLM::ServiceUnavailableError, RubyLLM::OverloadedError
  broadcast_progress("LLMサービスが一時的に利用できません。しばらくお待ちください。")
  nil
rescue RubyLLM::Error => e
  broadcast_progress("エラーが発生しました: #{e.message}")
  nil
end
```

#### 進捗通知（Turbo Streams broadcast）

```ruby
def broadcast_progress(message)
  Turbo::StreamsChannel.broadcast_replace_to(
    "chat_#{chat.id}",
    target: "workflow_progress",
    partial: "chats/progress",
    locals: { message: }
  )
end

# broadcast_error は不要 — エラー時も broadcast_progress で統一的にUIへ通知する
```

### 3.2 ワークフロー全体のシーケンス図

```mermaid
sequenceDiagram
    participant User
    participant UI as チャットUI
    participant Job as ChatStreamJob
    participant WF as ArticleWorkflow
    participant CA as ClassifierAgent
    participant RA as ResearchAgent
    participant WA as WriterAgent
    participant SEO as SEOAnalyzerAgent
    participant Read as ReadabilityAnalyzerAgent
    participant Tech as TechnicalAccuracyAgent
    participant GR as GrammarReviewerAgent
    participant SR as StructureReviewerAgent
    participant TR as TechnicalReviewerAgent
    participant Syn as SynthesizerAgent
    participant Crit as CriticAgent

    User->>UI: トピックを入力
    UI->>Job: ChatStreamJob.perform_later
    Job->>WF: call(topic:, chat:)

    Note over WF: Step 1: Routing
    WF->>UI: broadcast "記事タイプを分類中..."
    WF->>CA: ask(topic)
    CA-->>WF: { article_type, reasoning }

    Note over WF: Step 2: Sequential
    WF->>UI: broadcast "リサーチ中..."
    WF->>RA: ask(topic + article_type)
    RA-->>WF: research (text)

    WF->>UI: broadcast "記事を執筆中..."
    WF->>WA: ask(research) [article_type via inputs]
    WA-->>WF: draft (text)

    Note over WF: Step 3: Parallel (Async)
    WF->>UI: broadcast "分析中..."
    par 並行実行
        WF->>SEO: ask(draft)
        WF->>Read: ask(draft)
        WF->>Tech: ask(draft)
    end
    SEO-->>WF: seo_analysis (text)
    Read-->>WF: readability_analysis (text)
    Tech-->>WF: technical_analysis (text)

    Note over WF: Step 4: Fan-Out/Fan-In (Async)
    WF->>UI: broadcast "レビュー中..."
    par Fan-Out
        WF->>GR: ask(draft)
        WF->>SR: ask(draft)
        WF->>TR: ask(draft)
    end
    GR-->>WF: grammar_review (Hash)
    SR-->>WF: structure_review (Hash)
    TR-->>WF: technical_review (Hash)
    WF->>Syn: ask(3つのレビュー結果)
    Syn-->>WF: synthesis (text)

    Note over WF: Step 5: Evaluator-Optimizer (max 3 rounds)
    WF->>UI: broadcast "品質評価中..."
    loop 最大3回
        WF->>Crit: ask(draft + analysis + synthesis)
        Crit-->>WF: { verdict, feedback }
        alt verdict == "pass"
            WF->>UI: broadcast "品質評価: 合格"
        else verdict == "revise"
            WF->>UI: broadcast "改善中..."
            WF->>WA: ask(draft + feedback)
            WA-->>WF: improved_draft
        end
    end

    Note over WF: Step 6: ArticleExportTool (halt)
    WF->>UI: broadcast "記事をエクスポート中..."
    WF->>WF: RubyLLM.chat + ArticleExportTool (halt)
    WF-->>Job: final_article (Markdown with frontmatter)
    Job->>UI: ストリーミング配信
    UI-->>User: 完成記事を表示
```

---

## 4. Agent 設計

### 4.1 ClassifierAgent（記事タイプ分類）

| 項目 | 内容 |
|------|------|
| クラス名 | `ClassifierAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Routing |
| 実証ポイント | インライン Schema DSL による Structured Output |
| 対応要件 | FR-010, FR-040 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `schema`: インライン Schema DSL（ClassificationSchema）

**入出力**:
- 入力: トピックテキスト（String）
- 出力: Hash — `{ "article_type" => "tutorial" | "comparison" | "explanation", "reasoning" => String }`

```ruby
class ClassifierAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは技術記事の分類専門家です。
    ユーザーが入力したトピックを分析し、最適な記事タイプを判定してください。

    分類基準:
    - tutorial: 手順を追って学ぶ形式が適切なトピック（例: 「○○の使い方」「○○入門」）
    - comparison: 複数の選択肢を比較する形式が適切なトピック（例: 「○○ vs ○○」「○○の比較」）
    - explanation: 概念や仕組みを解説する形式が適切なトピック（例: 「○○とは」「○○の仕組み」）

    reasoning には分類の根拠を簡潔に記載してください。
  PROMPT

  # インライン Schema DSL — ClassificationSchema
  schema do
    string :article_type, enum: %w[tutorial comparison explanation],
           description: "記事タイプ"
    string :reasoning, description: "分類の根拠"
  end
end
```

### 4.2 ResearchAgent（トピックリサーチ）

| 項目 | 内容 |
|------|------|
| クラス名 | `ResearchAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Sequential（前段） |
| 実証ポイント | 引数なし `instructions`（ERB テンプレート自動参照）、Tool Calling（KeywordExtractTool） |
| 対応要件 | FR-011 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 引数なし（`app/prompts/research_agent/instructions.txt.erb` を自動参照）
- `tools`: `KeywordExtractTool`

**入出力**:
- 入力: トピック + 記事タイプ（String）
- 出力: リサーチ結果テキスト（String）

```ruby
class ResearchAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  # 引数なし → app/prompts/research_agent/instructions.txt.erb を自動参照
  instructions

  tools KeywordExtractTool
end
```

**ERB テンプレート**（`app/prompts/research_agent/instructions.txt.erb`）:

```erb
あなたは技術リサーチの専門家です。
与えられたトピックと記事タイプに基づき、記事執筆に必要な情報を整理してください。

以下の観点でリサーチ結果をまとめてください:
1. トピックの概要と背景
2. 主要なポイント・論点
3. 具体的な技術的詳細
4. 関連するキーワード（KeywordExtractTool を使用して抽出）

リサーチ結果は構造化されたテキストとして返してください。
```

ResearchAgent は `inputs` を使用しないため、ERB テンプレート単独（引数なし `instructions`）の実証として安全に機能する。テンプレートファイルが存在しない場合は `RubyLLM::PromptNotFoundError` が発生する。

### 4.3 WriterAgent（記事執筆）

| 項目 | 内容 |
|------|------|
| クラス名 | `WriterAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Sequential（後段）、Evaluator-Optimizer（改善側） |
| 実証ポイント | 動的 `instructions`（ブロック + Lambda 併用）、`inputs` マクロ、`temperature` マクロ、Tool Calling |
| 対応要件 | FR-012 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: ブロック形式（`article_type` に応じた動的分岐）+ Lambda 形式（`current_date` のランタイム注入）
- `inputs`: `:article_type`
- `tools`: `CharacterCountTool`
- `temperature`: `0.7`

**入出力**:
- 入力: リサーチ結果テキストまたはフィードバック付き改善指示（String）+ `article_type`（`inputs` 経由）
- 出力: 記事ドラフトテキスト（String）

```ruby
class WriterAgent < RubyLLM::Agent
  model "gemini-2.5-flash"
  temperature 0.7
  inputs :article_type

  # ブロックによる遅延評価 — article_type に応じた動的 instructions
  instructions do
    base = "あなたは技術ブログの執筆専門家です。\n"

    type_guide = case article_type
    when "tutorial"
      "チュートリアル記事を執筆してください。手順を段階的に説明し、各ステップにコードサンプルを含めてください。"
    when "comparison"
      "比較記事を執筆してください。比較対象を明確に定義し、評価基準ごとに比較結果を表形式でまとめてください。"
    when "explanation"
      "解説記事を執筆してください。概念の定義から始め、具体例を交えて説明してください。"
    end

    "#{base}\n#{type_guide}\n\n共通ルール:\n- Markdown形式で記述すること\n- 見出し構造（h2, h3）を適切に使用すること\n- コードブロックには言語指定を付けること\n- 文字数を CharacterCountTool で確認すること"
  end

  tools CharacterCountTool
end
```

**instructions の実証方式**:

WriterAgent では2つの `instructions` 設定方式を実証する。

1. **ブロック形式**（上記コード）: `instructions { "..." }` でランタイムの `article_type` を参照し、記事タイプに応じたプロンプトを動的に構築する。FR-012「ブロックによる遅延評価」の実証。
2. **Lambda 形式**（ERB テンプレートへの変数注入）: 日付等のランタイム値は Lambda で注入可能。以下は参考構文。

```ruby
# Lambda 形式の参考構文（ERBテンプレートの変数として渡す）
# instructions current_date: -> { Time.current.strftime("%Y-%m-%d") }
```

本デモアプリでは WriterAgent に上記ブロック形式を採用し、ERB テンプレート単独の実証は ResearchAgent で行う（セクション 4.2 参照）。

### 4.4 SEOAnalyzerAgent（SEO 分析）

| 項目 | 内容 |
|------|------|
| クラス名 | `SEOAnalyzerAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Parallel |
| 実証ポイント | 複数 Tool の併用（KeywordExtractTool + SeoCheckTool）、Parallel パターン |
| 対応要件 | FR-018 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `tools`: `KeywordExtractTool`, `SeoCheckTool`

**入出力**:
- 入力: 記事ドラフト（String）
- 出力: SEO 分析結果テキスト（String）

```ruby
class SEOAnalyzerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたはSEO分析の専門家です。
    与えられた記事テキストを分析し、SEO観点での評価と改善提案を行ってください。

    まず KeywordExtractTool でキーワードを抽出し、次に SeoCheckTool で定量的な分析を行い、
    結果に基づいて以下を報告してください:
    1. キーワード密度の評価
    2. 見出し構造の適切さ
    3. 改善すべき点の具体的な提案
  PROMPT

  tools KeywordExtractTool, SeoCheckTool
end
```

### 4.5 ReadabilityAnalyzerAgent（可読性分析）

| 項目 | 内容 |
|------|------|
| クラス名 | `ReadabilityAnalyzerAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Parallel |
| 実証ポイント | Tool Calling（ReadabilityScoreTool）、Parallel パターン |
| 対応要件 | FR-019 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `tools`: `ReadabilityScoreTool`

**入出力**:
- 入力: 記事ドラフト（String）
- 出力: 可読性分析結果テキスト（String）

```ruby
class ReadabilityAnalyzerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは文章の可読性分析の専門家です。
    与えられた記事テキストの読みやすさを分析してください。

    ReadabilityScoreTool を使用してスコアを算出し、以下を報告してください:
    1. 可読性スコアの評価
    2. 文章の長さ・複雑さの分析
    3. 読みやすさ向上のための具体的な提案
  PROMPT

  tools ReadabilityScoreTool
end
```

### 4.6 TechnicalAccuracyAgent（技術正確性チェック）

| 項目 | 内容 |
|------|------|
| クラス名 | `TechnicalAccuracyAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Parallel |
| 実証ポイント | Tool Calling（CodeBlockAnalyzerTool）、Parallel パターン |
| 対応要件 | FR-020 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `tools`: `CodeBlockAnalyzerTool`

**入出力**:
- 入力: 記事ドラフト（String）
- 出力: 技術正確性チェック結果テキスト（String）

```ruby
class TechnicalAccuracyAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは技術正確性チェックの専門家です。
    与えられた技術記事のコードブロックと技術的な記述の正確性を検証してください。

    CodeBlockAnalyzerTool を使用してコードブロックを分析し、以下を報告してください:
    1. コードブロックの構文チェック結果
    2. 言語指定の有無の確認
    3. 技術的に不正確な記述の指摘
    4. コード改善の提案
  PROMPT

  tools CodeBlockAnalyzerTool
end
```

### 4.7 GrammarReviewerAgent（文法レビュー）

| 項目 | 内容 |
|------|------|
| クラス名 | `GrammarReviewerAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Fan-Out/Fan-In（Fan-Out 側） |
| 実証ポイント | 外部 Schema クラス（ReviewResultSchema）の共有 |
| 対応要件 | FR-013, FR-041 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `schema`: `ReviewResultSchema`（外部 Schema クラス）

**入出力**:
- 入力: 記事ドラフト（String）
- 出力: Hash — ReviewResultSchema 準拠（`{ "score" => Integer, "issues" => Array, "suggestions" => String }`）

```ruby
class GrammarReviewerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは文法・表現の専門レビュアーです。
    与えられた記事テキストの文法・表現を評価してください。

    以下の観点でレビューしてください:
    - 誤字脱字
    - 文法的な誤り
    - 不自然な表現
    - 表記の一貫性

    score は 0-100 の整数で評価してください（100が最高）。
    issues には検出した問題点をリスト形式で記載してください。
    suggestions には改善提案をまとめて記載してください。
  PROMPT

  # 外部 Schema クラス — 3つのレビュアーAgent で共有
  schema ReviewResultSchema
end
```

### 4.8 StructureReviewerAgent（構成レビュー）

| 項目 | 内容 |
|------|------|
| クラス名 | `StructureReviewerAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Fan-Out/Fan-In（Fan-Out 側） |
| 実証ポイント | 外部 Schema クラスの共有（GrammarReviewerAgent と同一の ReviewResultSchema） |
| 対応要件 | FR-014, FR-041 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `schema`: `ReviewResultSchema`（外部 Schema クラス）

**入出力**:
- 入力: 記事ドラフト（String）
- 出力: Hash — ReviewResultSchema 準拠

```ruby
class StructureReviewerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは記事構成・論理展開の専門レビュアーです。
    与えられた記事テキストの構成と論理的な流れを評価してください。

    以下の観点でレビューしてください:
    - 見出し構造の適切さ（h2, h3 の階層）
    - 論理展開の一貫性
    - 導入→本論→結論の流れ
    - セクション間の遷移の自然さ

    score は 0-100 の整数で評価してください（100が最高）。
    issues には検出した構成上の問題点をリスト形式で記載してください。
    suggestions には改善提案をまとめて記載してください。
  PROMPT

  schema ReviewResultSchema
end
```

### 4.9 TechnicalReviewerAgent（技術レビュー）

| 項目 | 内容 |
|------|------|
| クラス名 | `TechnicalReviewerAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Fan-Out/Fan-In（Fan-Out 側） |
| 実証ポイント | 外部 Schema クラスの共有 |
| 対応要件 | FR-015, FR-041 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `schema`: `ReviewResultSchema`（外部 Schema クラス）

**入出力**:
- 入力: 記事ドラフト（String）
- 出力: Hash — ReviewResultSchema 準拠

```ruby
class TechnicalReviewerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは技術的正確性の専門レビュアーです。
    与えられた技術記事の内容の正確性を評価してください。

    以下の観点でレビューしてください:
    - 技術用語の正確な使用
    - コードサンプルの正確性
    - バージョン情報の妥当性
    - ベストプラクティスとの一致

    score は 0-100 の整数で評価してください（100が最高）。
    issues には検出した技術的問題点をリスト形式で記載してください。
    suggestions には改善提案をまとめて記載してください。
  PROMPT

  schema ReviewResultSchema
end
```

### 4.10 SynthesizerAgent（レビュー統合）

| 項目 | 内容 |
|------|------|
| クラス名 | `SynthesizerAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Fan-Out/Fan-In（Fan-In 側） |
| 実証ポイント | Fan-In パターン — 複数 Agent の結果を統合 |
| 対応要件 | FR-016 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列

**入出力**:
- 入力: 3つのレビュー結果を整形した文字列（String）
- 出力: 統合レビューテキスト（String）

```ruby
class SynthesizerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたはレビュー統合の専門家です。
    3名のレビュアー（文法、構成、技術）のレビュー結果を受け取り、
    統合的なフィードバックを生成してください。

    以下の方針で統合してください:
    1. 各レビュアーのスコアと問題点を比較する
    2. 重複する指摘は統合する
    3. 優先度の高い問題から順に整理する
    4. 具体的で実行可能な改善提案をまとめる

    結果は自然言語テキストとして返してください。
  PROMPT
end
```

### 4.11 CriticAgent（品質評価）

| 項目 | 内容 |
|------|------|
| クラス名 | `CriticAgent` |
| 継承元 | `RubyLLM::Agent` |
| ワークフローパターン | Evaluator-Optimizer（評価側） |
| 実証ポイント | インライン Schema DSL（verdict enum） |
| 対応要件 | FR-017, FR-042 |

**Agent DSL マクロ**:
- `model`: `gemini-2.5-flash`
- `instructions`: 静的文字列
- `schema`: インライン Schema DSL（CriticResultSchema）

**入出力**:
- 入力: 記事ドラフト + 分析結果 + 統合レビュー（String）
- 出力: Hash — `{ "verdict" => "pass" | "revise", "feedback" => String }`

```ruby
class CriticAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは技術記事の品質評価の専門家です。
    記事ドラフト、分析結果、レビュー結果を総合的に評価し、合否を判定してください。

    ## 評価基準
    以下の全てを満たす場合に "pass" と判定:
    - 文法・表現に重大な問題がない
    - 記事構成が論理的である
    - 技術的に正確である
    - 読みやすさが十分である

    いずれかに重大な問題がある場合は "revise" と判定し、
    feedback に具体的な改善点を記載してください。

    軽微な問題のみの場合は "pass" とし、feedback に改善提案を記載してください。
  PROMPT

  # インライン Schema DSL — CriticResultSchema
  schema do
    string :verdict, enum: %w[pass revise],
           description: "合否判定"
    string :feedback,
           description: "改善のための具体的なフィードバック"
  end
end
```

### 4.12 Agent 間の関連図

```mermaid
graph TD
    subgraph "Step 1: Routing"
        CA[ClassifierAgent<br/>インライン Schema]
    end

    subgraph "Step 2: Sequential"
        RA[ResearchAgent<br/>KeywordExtractTool]
        WA[WriterAgent<br/>CharacterCountTool<br/>ブロック instructions<br/>inputs :article_type]
    end

    subgraph "Step 3: Parallel"
        SEO[SEOAnalyzerAgent<br/>KeywordExtractTool + SeoCheckTool]
        READ[ReadabilityAnalyzerAgent<br/>ReadabilityScoreTool]
        TECH_A[TechnicalAccuracyAgent<br/>CodeBlockAnalyzerTool]
    end

    subgraph "Step 4: Fan-Out/Fan-In"
        GR[GrammarReviewerAgent<br/>ReviewResultSchema]
        SR[StructureReviewerAgent<br/>ReviewResultSchema]
        TR[TechnicalReviewerAgent<br/>ReviewResultSchema]
        SYN[SynthesizerAgent]
    end

    subgraph "Step 5: Evaluator-Optimizer"
        CRIT[CriticAgent<br/>インライン Schema]
    end

    CA -->|article_type| RA
    RA -->|research| WA
    WA -->|draft| SEO
    WA -->|draft| READ
    WA -->|draft| TECH_A
    WA -->|draft| GR
    WA -->|draft| SR
    WA -->|draft| TR
    GR -->|review| SYN
    SR -->|review| SYN
    TR -->|review| SYN
    SYN -->|synthesis| CRIT
    CRIT -->|revise + feedback| WA
    CRIT -->|pass| FIN[完成記事]
```

---

## 5. Tool 設計

### 5.1 CharacterCountTool（文字数カウント）

| 項目 | 内容 |
|------|------|
| クラス名 | `CharacterCountTool` |
| 継承元 | `RubyLLM::Tool` |
| 実証ポイント | 基本パラメータ、通常の Tool Calling |
| 対応要件 | FR-030 |

**description**: テキストの文字数・単語数・行数をカウントする

**パラメータ DSL**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|------|------|------|
| `text` | string | yes | カウント対象のテキスト |

**処理ロジック**:
1. `text` が空文字でないことを検証
2. 文字数: `text.length`
3. 単語数: 空白文字で分割し、空要素を除外してカウント
4. 行数: 改行文字で分割してカウント
5. 結果を Hash で返却（LLM が結果を解釈して追加応答を生成する通常の Tool Calling フロー）

```ruby
class CharacterCountTool < RubyLLM::Tool
  description "テキストの文字数・単語数・行数をカウントする"

  params do
    string :text, description: "カウント対象のテキスト"
  end

  def execute(text:)
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    {
      characters: text.length,
      words: text.split(/\s+/).reject(&:empty?).count,
      lines: text.split("\n").count
    }
  end
end
```

### 5.2 KeywordExtractTool（キーワード抽出）

| 項目 | 内容 |
|------|------|
| クラス名 | `KeywordExtractTool` |
| 継承元 | `RubyLLM::Tool` |
| 実証ポイント | パラメータバリデーション（空文字チェック、範囲チェック） |
| 対応要件 | FR-031 |

**description**: テキストからキーワードを統計的に抽出する

**パラメータ DSL**:

| パラメータ | 型 | 必須 | デフォルト | 説明 |
|-----------|------|------|-----------|------|
| `text` | string | yes | — | 抽出対象のテキスト |
| `max_keywords` | integer | no | 10 | 抽出するキーワードの最大数（1-50） |

**処理ロジック**:
1. パラメータバリデーション: `text` 空文字チェック、`max_keywords` 範囲チェック（1-50）
2. テキストを単語に分割（日本語は文字 N-gram、英語は空白区切り）
3. ストップワード（助詞、冠詞等）を除外
4. 単語の出現頻度をカウント
5. 頻度上位 `max_keywords` 件を返却

```ruby
class KeywordExtractTool < RubyLLM::Tool
  description "テキストからキーワードを統計的に抽出する"

  STOP_WORDS_JA = %w[の に は を て で と が た し れ さ ある いる も する から な こと として い お よう ため].freeze
  STOP_WORDS_EN = %w[the a an is are was were be been being have has had do does did will would shall should may might can could of in to for on with at by from].freeze

  params do
    string :text, description: "抽出対象のテキスト"
    integer :max_keywords, description: "抽出するキーワードの最大数（1-50、デフォルト: 10）", required: false
  end

  def execute(text:, max_keywords: 10)
    # パラメータバリデーション
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    max_keywords = max_keywords.to_i
    if max_keywords < 1 || max_keywords > 50
      return { error: "max_keywords は 1-50 の範囲で指定してください（指定値: #{max_keywords}）" }
    end

    # 単語分割と頻度カウント
    words = extract_words(text)
    stop_words = STOP_WORDS_JA + STOP_WORDS_EN

    word_counts = words
      .map(&:downcase)
      .reject { |w| w.length < 2 || stop_words.include?(w) }
      .tally
      .sort_by { |_word, count| -count }
      .first(max_keywords)
      .map { |word, count| { keyword: word, count: count } }

    { keywords: word_counts }
  end

  private

  def extract_words(text)
    # 英数字の単語と、2文字以上の日本語文字列を抽出
    text.scan(/[a-zA-Z0-9_]+|[\p{Han}\p{Hiragana}\p{Katakana}]{2,}/)
  end
end
```

### 5.3 ReadabilityScoreTool（可読性スコア算出）

| 項目 | 内容 |
|------|------|
| クラス名 | `ReadabilityScoreTool` |
| 継承元 | `RubyLLM::Tool` |
| 実証ポイント | ネストオブジェクトパラメータ（`options.include_details`）、回復可能なエラー |
| 対応要件 | FR-032 |

**description**: テキストの可読性を数値スコアで算出する

**パラメータ DSL**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|------|------|------|
| `text` | string | yes | 分析対象のテキスト |
| `options` | object | no | 分析オプション |
| `options.include_details` | boolean | no | 詳細分析を含めるか（デフォルト: false） |

**処理ロジック**:
1. テキスト長の検証（50文字未満は回復可能なエラー）
2. 平均文長の算出（句点・ピリオドで分割）
3. 漢字比率の算出
4. 段落数の算出
5. 各指標を 0-100 のスコアに正規化して加重平均
6. `include_details` が true の場合、各指標の内訳を含める

```ruby
class ReadabilityScoreTool < RubyLLM::Tool
  description "テキストの可読性を数値スコアで算出する"

  params do
    string :text, description: "分析対象のテキスト"

    # ネストオブジェクトパラメータの実証
    object :options, description: "分析オプション", required: false do
      boolean :include_details, description: "詳細分析を含めるか（デフォルト: false）", required: false
    end
  end

  def execute(text:, options: {})
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    # 回復可能なエラー: テキストが短すぎる場合
    if text.length < 50
      return { error: "テキストが短すぎます（#{text.length}文字）。可読性分析には50文字以上が必要です。" }
    end

    include_details = options.is_a?(Hash) && options["include_details"] == true

    sentences = text.split(/[。．.！？!\?]+/).reject { |s| s.strip.empty? }
    paragraphs = text.split(/\n\n+/).reject { |p| p.strip.empty? }
    total_chars = text.length
    kanji_chars = text.scan(/\p{Han}/).count

    avg_sentence_length = sentences.empty? ? 0 : (total_chars.to_f / sentences.count).round(1)
    kanji_ratio = total_chars.zero? ? 0 : (kanji_chars.to_f / total_chars * 100).round(1)

    # スコア算出（各指標を0-100に正規化し加重平均）
    # 平均文長: 40-60文字が最適 → 100点、乖離に応じて減点
    sentence_score = [100 - ((avg_sentence_length - 50).abs * 1.5).to_i, 0].max
    # 漢字比率: 20-30%が最適
    kanji_score = [100 - ((kanji_ratio - 25).abs * 3).to_i, 0].max
    # 段落数: 適度な段落分けを評価
    paragraph_score = paragraphs.count >= 3 ? 100 : (paragraphs.count * 33)

    overall_score = ((sentence_score * 0.4) + (kanji_score * 0.3) + (paragraph_score * 0.3)).round

    result = {
      score: [[overall_score, 0].max, 100].min,
      level: readability_level(overall_score)
    }

    if include_details
      result[:details] = {
        avg_sentence_length:,
        kanji_ratio:,
        sentence_count: sentences.count,
        paragraph_count: paragraphs.count,
        total_characters: total_chars,
        sentence_score:,
        kanji_score:,
        paragraph_score:
      }
    end

    result
  end

  private

  def readability_level(score)
    case score
    when 80..100 then "読みやすい"
    when 60..79 then "標準的"
    when 40..59 then "やや難しい"
    else "難しい"
    end
  end
end
```

### 5.4 SeoCheckTool（SEO チェック）

| 項目 | 内容 |
|------|------|
| クラス名 | `SeoCheckTool` |
| 継承元 | `RubyLLM::Tool` |
| 実証ポイント | 配列パラメータ（`target_keywords`）、パラメータバリデーション |
| 対応要件 | FR-033 |

**description**: 記事テキストとキーワードリストの SEO チェックを行う

**パラメータ DSL**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|------|------|------|
| `text` | string | yes | チェック対象の記事テキスト |
| `target_keywords` | array of string | yes | 対象キーワードのリスト |

**処理ロジック**:
1. パラメータバリデーション: `text` 空文字チェック、`target_keywords` 空配列チェック
2. キーワード密度の算出: 各キーワードの出現回数 / 総単語数 × 100
3. 見出し構造の解析: Markdown `#` の階層チェック
4. メタ情報の有無チェック: タイトル（h1）の存在
5. 各チェック項目のスコアと改善提案を返却

```ruby
class SeoCheckTool < RubyLLM::Tool
  description "記事テキストとキーワードリストのSEOチェックを行う"

  params do
    string :text, description: "チェック対象の記事テキスト"
    # 配列パラメータの実証
    array :target_keywords, of: :string, description: "対象キーワードのリスト"
  end

  def execute(text:, target_keywords:)
    # パラメータバリデーション
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    target_keywords = Array(target_keywords)
    return { error: "target_keywords が空です。1つ以上のキーワードを指定してください。" } if target_keywords.empty?

    total_words = text.split(/\s+/).reject(&:empty?).count
    total_words = 1 if total_words.zero? # ゼロ除算防止

    # キーワード密度チェック
    keyword_density = target_keywords.map do |keyword|
      count = text.scan(/#{Regexp.escape(keyword)}/i).count
      density = (count.to_f / total_words * 100).round(2)
      {
        keyword:,
        count:,
        density_percent: density,
        status: keyword_density_status(density)
      }
    end

    # 見出し構造チェック
    headings = text.scan(/^(#{1,6})\s+(.+)$/)
    heading_structure = {
      total_headings: headings.count,
      h1_count: headings.count { |level, _| level == "#" },
      h2_count: headings.count { |level, _| level == "##" },
      h3_count: headings.count { |level, _| level == "###" },
      has_proper_hierarchy: proper_hierarchy?(headings)
    }

    # 全体スコア
    density_score = keyword_density.sum { |kd| kd[:status] == "適切" ? 25 : 10 } / [keyword_density.count, 1].max
    structure_score = heading_structure[:has_proper_hierarchy] ? 100 : 50
    overall_score = ((density_score + structure_score) / 2.0).round

    {
      overall_score: [[overall_score, 0].max, 100].min,
      keyword_density:,
      heading_structure:,
      suggestions: generate_seo_suggestions(keyword_density, heading_structure)
    }
  end

  private

  def keyword_density_status(density)
    case density
    when 1.0..3.0 then "適切"
    when 0.1...1.0 then "不足"
    when 3.0..Float::INFINITY then "過剰"
    else "未使用"
    end
  end

  def proper_hierarchy?(headings)
    return false if headings.empty?

    levels = headings.map { |level, _| level.length }
    # h1 が最大1つ、h2 が存在すること
    levels.count(1) <= 1 && levels.include?(2)
  end

  def generate_seo_suggestions(keyword_density, heading_structure)
    suggestions = []

    keyword_density.each do |kd|
      case kd[:status]
      when "不足"
        suggestions << "キーワード「#{kd[:keyword]}」の使用頻度を増やしてください（現在: #{kd[:density_percent]}%）"
      when "過剰"
        suggestions << "キーワード「#{kd[:keyword]}」の使用頻度を減らしてください（現在: #{kd[:density_percent]}%）"
      when "未使用"
        suggestions << "キーワード「#{kd[:keyword]}」が記事内に見つかりません"
      end
    end

    unless heading_structure[:has_proper_hierarchy]
      suggestions << "見出し構造を改善してください（h2, h3 の階層を適切に使用）"
    end

    suggestions
  end
end
```

### 5.5 CodeBlockAnalyzerTool（コードブロック解析）

| 項目 | 内容 |
|------|------|
| クラス名 | `CodeBlockAnalyzerTool` |
| 継承元 | `RubyLLM::Tool` |
| 実証ポイント | 回復可能なエラー（コードブロックなし時） |
| 対応要件 | FR-034 |

**description**: Markdown 内のコードブロックを抽出し構文チェックを行う

**パラメータ DSL**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|------|------|------|
| `text` | string | yes | 分析対象の Markdown テキスト |

**処理ロジック**:
1. パラメータバリデーション: `text` 空文字チェック
2. Markdown のコードブロック（` ``` ` で囲まれた部分）を正規表現で抽出
3. コードブロックが存在しない場合、回復可能なエラーを返却
4. 各コードブロックについて:
   - 言語指定の有無をチェック
   - 括弧の対応チェック（`()`, `{}`, `[]`）
   - 空のコードブロックチェック
5. コードブロックごとの分析結果を返却

```ruby
class CodeBlockAnalyzerTool < RubyLLM::Tool
  description "Markdown内のコードブロックを抽出し構文チェックを行う"

  params do
    string :text, description: "分析対象のMarkdownテキスト"
  end

  BRACKET_PAIRS = { "(" => ")", "{" => "}", "[" => "]" }.freeze

  def execute(text:)
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    # コードブロックの抽出（```lang\ncode\n``` 形式）
    code_blocks = text.scan(/```(\w*)\n(.*?)```/m)

    # 回復可能なエラー: コードブロックが存在しない場合
    if code_blocks.empty?
      return { error: "コードブロックが見つかりません。記事内にコードサンプルが含まれていない可能性があります。" }
    end

    results = code_blocks.each_with_index.map do |(language, code), index|
      analysis = {
        index: index + 1,
        language: language.empty? ? nil : language,
        has_language_spec: !language.empty?,
        line_count: code.split("\n").count,
        issues: []
      }

      # 言語指定チェック
      unless analysis[:has_language_spec]
        analysis[:issues] << "言語が指定されていません。コードブロックに言語指定を追加してください。"
      end

      # 空コードブロックチェック
      if code.strip.empty?
        analysis[:issues] << "コードブロックが空です。"
      else
        # 括弧の対応チェック
        bracket_issues = check_bracket_balance(code)
        analysis[:issues].concat(bracket_issues)
      end

      analysis[:status] = analysis[:issues].empty? ? "OK" : "要確認"
      analysis
    end

    {
      total_blocks: code_blocks.count,
      blocks: results,
      summary: {
        with_language: results.count { |r| r[:has_language_spec] },
        without_language: results.count { |r| !r[:has_language_spec] },
        with_issues: results.count { |r| r[:status] == "要確認" }
      }
    }
  end

  private

  def check_bracket_balance(code)
    issues = []

    BRACKET_PAIRS.each do |open, close|
      open_count = code.count(open)
      close_count = code.count(close)

      if open_count != close_count
        issues << "括弧 #{open}#{close} の対応が不一致です（開: #{open_count}, 閉: #{close_count}）"
      end
    end

    issues
  end
end
```

### 5.6 ArticleExportTool（記事エクスポート）

| 項目 | 内容 |
|------|------|
| クラス名 | `ArticleExportTool` |
| 継承元 | `RubyLLM::Tool` |
| 実証ポイント | `halt` の使用（Tool 出力を直接最終応答として返す） |
| 対応要件 | FR-035 |

**description**: 完成した記事を Markdown フロントマター付きで整形しエクスポートする

**パラメータ DSL**:

| パラメータ | 型 | 必須 | 説明 |
|-----------|------|------|------|
| `title` | string | yes | 記事タイトル |
| `content` | string | yes | 記事本文（Markdown） |
| `tags` | array of string | yes | 記事のタグ一覧 |

**処理ロジック**:
1. パラメータバリデーション: `title`, `content` の空文字チェック、`tags` の空配列チェック
2. YAML フロントマター（`title`, `tags`, `date`）を生成
3. フロントマター + 本文を結合した Markdown テキストを構築
4. `halt` で結果を直接返却（LLM による追加応答生成をスキップし、整形済みの記事をそのまま最終応答として返す）

```ruby
class ArticleExportTool < RubyLLM::Tool
  description "完成した記事をMarkdownフロントマター付きで整形しエクスポートする"

  params do
    string :title, description: "記事タイトル"
    string :content, description: "記事本文（Markdown）"
    array :tags, of: :string, description: "記事のタグ一覧"
  end

  def execute(title:, content:, tags:)
    return { error: "タイトルが空です" } if title.nil? || title.strip.empty?
    return { error: "本文が空です" } if content.nil? || content.strip.empty?

    tags = Array(tags)
    return { error: "タグが空です。1つ以上のタグを指定してください。" } if tags.empty?

    markdown = build_markdown(title:, content:, tags:)

    # halt: Tool の出力をそのまま最終応答として返す
    # LLM による追加応答生成をスキップし、整形済みの記事を直接返却する
    halt markdown
  end

  private

  def build_markdown(title:, content:, tags:)
    frontmatter = [
      "---",
      "title: \"#{title}\"",
      "tags: [#{tags.map { |t| "\"#{t}\"" }.join(', ')}]",
      "date: #{Time.current.strftime('%Y-%m-%d')}",
      "---"
    ].join("\n")

    "#{frontmatter}\n\n#{content}"
  end
end
```

---

## 6. Schema 設計

### 6.1 ClassificationSchema（インライン Schema DSL）

| 項目 | 内容 |
|------|------|
| 定義方式 | インライン Schema DSL |
| 使用 Agent | ClassifierAgent |
| 対応要件 | FR-040 |

**フィールド定義**:

| フィールド | 型 | 制約 | 説明 |
|-----------|------|------|------|
| `article_type` | string | enum: `["tutorial", "comparison", "explanation"]` | 記事タイプ |
| `reasoning` | string | — | 分類の根拠 |

```ruby
class ClassifierAgent < RubyLLM::Agent
  # インライン Schema DSL で定義（ClassificationSchema）
  schema do
    string :article_type, enum: %w[tutorial comparison explanation],
           description: "記事タイプ"
    string :reasoning, description: "分類の根拠"
  end
end

# レスポンス例:
# agent.ask("RubyLLM の Agent 機能について").content
# => { "article_type" => "explanation", "reasoning" => "..." }
```

### 6.2 ReviewResultSchema（外部 Schema クラス）

| 項目 | 内容 |
|------|------|
| 定義方式 | 外部 Schema クラス（`RubyLLM::Schema` 継承） |
| 使用 Agent | GrammarReviewerAgent, StructureReviewerAgent, TechnicalReviewerAgent |
| 対応要件 | FR-041 |

**フィールド定義**:

| フィールド | 型 | 制約 | 説明 |
|-----------|------|------|------|
| `score` | integer | — | 0-100 のスコア |
| `issues` | array of string | — | 検出された問題点のリスト |
| `suggestions` | string | — | 改善提案 |

```ruby
# app/schemas/review_result_schema.rb
class ReviewResultSchema < RubyLLM::Schema
  integer :score, description: "0-100のスコア"
  array :issues, of: :string, description: "検出された問題点のリスト"
  string :suggestions, description: "改善提案"
end

# 3つのレビュアー Agent で共有して使用:
class GrammarReviewerAgent < RubyLLM::Agent
  schema ReviewResultSchema
end

class StructureReviewerAgent < RubyLLM::Agent
  schema ReviewResultSchema
end

class TechnicalReviewerAgent < RubyLLM::Agent
  schema ReviewResultSchema
end

# レスポンス例:
# agent.ask("記事テキスト...").content
# => { "score" => 85, "issues" => ["...", "..."], "suggestions" => "..." }
```

### 6.3 CriticResultSchema（インライン Schema DSL）

| 項目 | 内容 |
|------|------|
| 定義方式 | インライン Schema DSL |
| 使用 Agent | CriticAgent |
| 対応要件 | FR-042 |

**フィールド定義**:

| フィールド | 型 | 制約 | 説明 |
|-----------|------|------|------|
| `verdict` | string | enum: `["pass", "revise"]` | 合否判定 |
| `feedback` | string | — | 改善のための具体的なフィードバック |

```ruby
class CriticAgent < RubyLLM::Agent
  # インライン Schema DSL で定義（CriticResultSchema）
  schema do
    string :verdict, enum: %w[pass revise],
           description: "合否判定"
    string :feedback,
           description: "改善のための具体的なフィードバック"
  end
end

# レスポンス例:
# agent.ask("評価対象テキスト...").content
# => { "verdict" => "revise", "feedback" => "..." }
```

---

## 7. Rails 統合設計

### 7.1 モデル設計

```ruby
# app/models/chat.rb
class Chat < ApplicationRecord
  acts_as_chat
end

# app/models/message.rb
class Message < ApplicationRecord
  acts_as_message

  # content の presence バリデーションは付けない
  # （ストリーミング時に空の assistant メッセージが先に作成されるため）

  def broadcast_append_chunk(chunk_content)
    broadcast_append_to "chat_#{chat_id}",
      target: "message_#{id}_content",
      partial: "messages/content",
      locals: { content: chunk_content }
  end
end

# app/models/tool_call.rb
class ToolCall < ApplicationRecord
  acts_as_tool_call
end
```

### 7.2 chat_model 統合

統合ワークフローのエントリポイントとなる Agent に `chat_model` を宣言し、ユーザーとの対話履歴を ActiveRecord 経由で永続化する。

本デモアプリでは、ユーザーとの直接的なチャットインターフェースを担当する専用の Agent を設けず、`ArticleWorkflow` がチャットの起点となる。`chat_model` は、ワークフロー全体のチャット履歴を管理する目的で、エントリポイントの Agent（例: ClassifierAgent）に宣言する。

```ruby
class ClassifierAgent < RubyLLM::Agent
  chat_model Chat  # ActiveRecord 統合を有効化
  model "gemini-2.5-flash"
  # ...
end

# 使用例:
# 新規チャット作成
chat = ClassifierAgent.create!
# 既存チャットの再開
chat = ClassifierAgent.find(params[:id])
```

ワークフロー内部の Agent（ResearchAgent, WriterAgent 等）は `chat_model` を宣言しない。内部 Agent のやり取りは一時的なメモリ上のチャットとして処理され、永続化の対象外とする。

### 7.3 コントローラ設計

```ruby
# app/controllers/chats_controller.rb
class ChatsController < ApplicationController
  def index
    @chats = Chat.order(created_at: :desc)
  end

  def show
    @chat = Chat.find(params[:id])
    @messages = @chat.messages.order(:created_at)
  end

  def create
    # ClassifierAgent.create! で chat_model 統合を使用
    # セクション 7.2 の ClassifierAgent の chat_model Chat 宣言と対応
    @chat = ClassifierAgent.create!
    redirect_to @chat
  end
end
```

```ruby
# app/controllers/messages_controller.rb
class MessagesController < ApplicationController
  def create
    @chat = Chat.find(params[:chat_id])
    @message = @chat.messages.create!(role: :user, content: params[:content])

    # バックグラウンドジョブでワークフローを非同期実行
    ChatStreamJob.perform_later(@chat.id, params[:content])

    head :ok
  end
end
```

### 7.4 ストリーミング設計

ChatStreamJob が ArticleWorkflow を実行し、完成記事を Turbo Streams でストリーミング配信する。

```ruby
# app/jobs/chat_stream_job.rb
class ChatStreamJob < ApplicationJob
  def perform(chat_id, topic)
    chat = Chat.find(chat_id)

    # アシスタントメッセージを先に作成（空の状態）
    assistant_message = chat.messages.create!(role: :assistant, content: "")

    begin
      # ワークフロー実行
      workflow = ArticleWorkflow.new
      final_article = workflow.call(topic:, chat:)

      # 完成記事をチャンク分割してストリーミング配信
      final_article.chars.each_slice(50) do |chunk|
        content = chunk.join
        assistant_message.update!(content: assistant_message.content + content)
        assistant_message.broadcast_append_chunk(content)
        sleep(0.02) # ストリーミング表示のための遅延
      end
    rescue RubyLLM::Error => e
      assistant_message.update!(content: "エラーが発生しました: #{e.message}")
      assistant_message.broadcast_append_chunk("エラーが発生しました: #{e.message}")
    end
  end
end
```

### 7.5 進捗表示設計

ワークフロー実行中のステップをリアルタイムでUIに表示する。ArticleWorkflow 内の `broadcast_progress` メソッドが Turbo Streams の `broadcast_replace_to` で進捗を配信する。

**進捗表示のフロー**:

| ステップ | 表示メッセージ |
|---------|-------------|
| Step 1: Routing | 「記事タイプを分類中...」 |
| Step 2: Sequential（リサーチ） | 「リサーチ中...」 |
| Step 2: Sequential（執筆） | 「記事を執筆中...」 |
| Step 3: Parallel | 「分析中...」 |
| Step 4: Fan-Out/Fan-In | 「レビュー中...」 |
| Step 5: Evaluator-Optimizer | 「品質評価中...」 |
| Step 5: 改善ループ | 「改善中...（N/3回目）」 |
| 完了 | 「完成！」 |

**進捗表示のパーシャル**:

```erb
<%# app/views/chats/_progress.html.erb %>
<div id="workflow_progress" class="text-sm text-gray-500 italic py-2">
  <%= message %>
</div>
```

```erb
<%# app/views/chats/_error.html.erb %>
<div id="workflow_progress" class="text-sm text-red-500 py-2">
  ⚠ <%= message %>
</div>
```

### 7.6 ルーティング設計

```ruby
# config/routes.rb
Rails.application.routes.draw do
  resources :chats, only: %i[index show create] do
    resources :messages, only: %i[create]
  end

  root "chats#index"
end
```

---

## 8. 画面設計

### 8.1 チャット画面のワイヤーフレーム

`ruby_llm:chat_ui` ジェネレータで生成される Tailwind ベースの UI をベースとする。

```
┌─────────────────────────────────────────────┐
│  RubyLLM デモ — 技術ブログ記事作成アシスタント       │
├─────────────────────────────────────────────┤
│                                             │
│  ┌─────────────────────────────────┐        │
│  │ チャット一覧          [新規作成]   │        │
│  │ ├── Chat #1 - 2026/03/28       │        │
│  │ ├── Chat #2 - 2026/03/28       │        │
│  │ └── Chat #3 - 2026/03/28       │        │
│  └─────────────────────────────────┘        │
│                                             │
│  ┌─────────────────────────────────────────┐│
│  │                                         ││
│  │  [User] RubyLLMのAgent機能について      ││
│  │         記事を書いて                     ││
│  │                                         ││
│  │  ─── 記事タイプを分類中... ───            ││
│  │                                         ││
│  │  [Assistant]                             ││
│  │  # RubyLLM Agent機能入門                 ││
│  │  ## はじめに                             ││
│  │  RubyLLMのAgent機能は...                 ││
│  │  （ストリーミングで逐次表示）              ││
│  │                                         ││
│  └─────────────────────────────────────────┘│
│                                             │
│  ┌─────────────────────────────────┐ [送信] │
│  │ トピックを入力してください...       │        │
│  └─────────────────────────────────┘        │
└─────────────────────────────────────────────┘
```

### 8.2 メッセージの表示形式

**ユーザーメッセージ**:
- 右寄せ、背景色付き
- 送信時刻を表示

**アシスタントメッセージ**:
- 左寄せ、白背景
- Markdown をレンダリングして表示（コードブロックのシンタックスハイライト含む）
- ストリーミング表示中はカーソルアニメーション

**進捗表示**:
- 中央寄せ、グレーテキスト、イタリック
- 各ステップの進捗がリアルタイムで更新される
- ステップ完了時に次のステップのメッセージに置き換わる

### 8.3 ストリーミング表示の挙動

1. ユーザーがメッセージを送信
2. 送信ボタンが無効化される
3. 進捗表示エリアに「記事タイプを分類中...」が表示される
4. ワークフローの各ステップが進むごとに進捗表示が更新される
5. 完成記事がチャンク単位でアシスタントメッセージとして表示される
6. ストリーミング完了後、送信ボタンが有効化される

---

## 9. エラーハンドリング設計

### 9.1 RubyLLM.configure の設定

```ruby
# config/initializers/ruby_llm.rb
RubyLLM.configure do |config|
  # Gemini API キー（環境変数から取得）
  config.gemini_api_key = ENV.fetch("GEMINI_API_KEY")

  # 自動リトライ設定
  config.max_retries = 3            # 最大リトライ回数
  config.retry_interval = 0.5       # 初回リトライ間隔（秒）
  config.retry_backoff_factor = 2   # バックオフ係数（指数的に増加）

  # リクエストタイムアウト
  config.request_timeout = 120
end
```

### 9.2 ArticleWorkflow でのエラー階層ごとの rescue

```ruby
class ArticleWorkflow
  def call(topic:, chat:)
    @chat = chat

    classification = classify(topic)
    research = research_topic(topic, classification)
    draft = write_draft(research, classification)
    analysis_results = analyze_in_parallel(draft)
    synthesis = review_and_synthesize(draft)
    final_article = evaluate_and_optimize(
      draft:, analysis_results:, synthesis:, classification:, research:
    )
    final_article
  rescue RubyLLM::RateLimitError
    # 429: レート制限 — 自動リトライで回復しなかった場合
    broadcast_progress("レート制限に達しました。しばらくお待ちください。")
    nil
  rescue RubyLLM::ContextLengthExceededError
    # トークン上限超過 — リトライ対象外
    broadcast_progress("コンテキスト長の上限を超えました。トピックを絞ってお試しください。")
    nil
  rescue RubyLLM::ServerError, RubyLLM::ServiceUnavailableError, RubyLLM::OverloadedError
    # 500/502/503/504/529: プロバイダ障害 — 自動リトライで回復しなかった場合
    broadcast_progress("LLMサービスが一時的に利用できません。しばらくお待ちください。")
    nil
  rescue RubyLLM::Error => e
    # その他の RubyLLM エラー
    broadcast_progress("エラーが発生しました: #{e.message}")
    nil
  end
end
```

### 9.3 Tool 内のバリデーションパターン

全 Tool は以下のバリデーションパターンを統一的に適用する。

```ruby
# パターン1: 必須パラメータの空チェック
return { error: "テキストが空です" } if text.nil? || text.strip.empty?

# パターン2: 数値範囲チェック
if max_keywords < 1 || max_keywords > 50
  return { error: "max_keywords は 1-50 の範囲で指定してください" }
end

# パターン3: 配列の空チェック
return { error: "target_keywords が空です" } if target_keywords.empty?

# パターン4: テキスト長の下限チェック（回復可能なエラー）
if text.length < 50
  return { error: "テキストが短すぎます（#{text.length}文字）" }
end

# パターン5: データ不足の通知（回復可能なエラー）
if code_blocks.empty?
  return { error: "コードブロックが見つかりません" }
end
```

回復可能なエラー（`{ error: "..." }` を返す）は、LLM がエラーメッセージを読み取り、パラメータを修正して再試行するか、ユーザーに状況を説明するかを判断する。`eval`, `system`, `send` は全 Tool で使用しない。

---

## 10. 初期セットアップ手順

### 10.1 Rails アプリケーション作成

```bash
# Rails アプリケーション作成（SQLite、Tailwind CSS）
rails new ruby-llm-demo --css=tailwind --database=sqlite3

cd ruby-llm-demo
```

### 10.2 Gemfile 編集

```ruby
# Gemfile に追加
gem "ruby_llm"
gem "ruby_llm-schema"
gem "async"
gem "solid_queue"  # バックグラウンドジョブ用
```

### 10.3 Bundle install

```bash
bundle install
```

### 10.4 RubyLLM ジェネレータ実行

```bash
# Chat, Message, ToolCall モデルとマイグレーション生成
bin/rails generate ruby_llm:install

# Tailwind ベースのチャット UI 生成
bin/rails generate ruby_llm:chat_ui
```

### 10.5 マイグレーション実行

```bash
bin/rails db:migrate
```

### 10.6 環境変数設定

```bash
# .env または環境変数に設定
export GEMINI_API_KEY="your-gemini-api-key"
```

### 10.7 初期化ファイル作成

`config/initializers/ruby_llm.rb` を作成（9.1 節参照）。

### 10.8 Agent・Tool・Schema ファイル配置

本設計書のセクション 4, 5, 6 に記載した各クラスを、セクション 2.1 のディレクトリ構成に従って配置する。

### 10.9 ワークフロー・コントローラ・ジョブ配置

- `app/workflows/article_workflow.rb`（セクション 3 参照）
- `app/controllers/chats_controller.rb`、`app/controllers/messages_controller.rb`（セクション 7.3 参照）
- `app/jobs/chat_stream_job.rb`（セクション 7.4 参照）
- `config/routes.rb`（セクション 7.6 参照）

### 10.10 サーバー起動

```bash
bin/rails server
```

ブラウザで `http://localhost:3000` にアクセスし、チャット UI からトピックを入力して統合ワークフローの動作を確認する。
