# RubyLLM デモアプリ — 技術ブログ記事作成アシスタント 要件定義書

**作成日**: 2026/03/28
**ステータス**: Draft
**入力文書**: `docs/rubyllm-agent-features.md`（RubyLLM Agent機能 調査報告書）

---

## 1. 概要

### 1.1 目的

RubyLLM の Agent 機能（v1.12.0+）を実証するデモ用 Rails アプリケーションを開発する。以下の3つの用途を満たす。

1. **技術記事の実証コード**: 記事の読者がソースコードを参照し、RubyLLM Agent 機能の使い方を理解できるサンプル
2. **動作デモ**: 画面キャプチャで動作中のアプリを紹介できる状態
3. **機能カバレッジ**: RubyLLM Agent 機能群（Agent DSL, Tool Calling, Structured Output, Agentic Workflows 5パターン, Rails統合, エラーハンドリング）を1つのアプリ内で網羅的に実証する

### 1.2 背景

- RubyLLM の Agent 機能は v1.12.0（2026年2月14日）で導入された新機能である
- 公式ドキュメントには各機能の個別説明はあるが、すべてを統合した実践的なサンプルは存在しない
- 技術記事として「技術ブログ記事作成アシスタント」を題材に、記事作成ワークフローの中で全機能を自然に使用する構成とする

### 1.3 スコープ

**スコープ内:**

- RubyLLM Agent 機能の実証に必要な最小限のRailsアプリケーション
- 記事作成ワークフロー（分類→リサーチ→執筆→分析→レビュー→改善）
- チャットUI（`ruby_llm:chat_ui` ジェネレータベース）
- Turbo Streams によるストリーミング表示

**スコープ外:**

- ユーザー認証・認可
- 本番環境向けのインフラ構成
- 外部APIを使用するTool（全Tool は純Ruby実装）
- マルチテナント対応
- テストコード（デモアプリのため）
- 記事の永続化・編集機能（チャット履歴のみ永続化）

---

## 2. 用語定義

### 2.1 RubyLLM 固有の用語

| 用語 | 定義 |
|------|------|
| Agent | `RubyLLM::Agent` を継承したクラス。モデル、instructions、Tool、Schema をクラスマクロで宣言する |
| Agent DSL | Agent クラス定義に使用するクラスマクロ群の総称。`model`, `instructions`, `tools`, `schema`, `temperature`, `inputs`, `chat_model`, `thinking`, `params`, `headers`, `context` の11種がある。本プロジェクトでは前7つを使用する |
| Tool | `RubyLLM::Tool` を継承したクラス。`description`, `params`, `execute` で構成し、LLMが自動的に呼び出す |
| Schema | Agent の出力を型安全な構造に強制する定義。インラインDSL、外部Schemaクラス（`RubyLLM::Schema`）、JSON Schemaハッシュの3方式がある |
| halt | Tool内で呼び出すと、LLMによる追加応答生成をスキップし、Toolの出力をそのまま最終応答として返すメカニズム |
| Tool Choice | `chat.with_tools` メソッドのオプションとして指定する、LLMによるTool呼び出しの振る舞い制御（`:auto`, `:required`, `:none`, 特定Tool名指定）。v1.13.0+ で導入 |
| acts_as_chat | Rails ActiveRecordモデルにチャット永続化機能を付与するマクロ |
| chat_model | Agent DSL のマクロ。ActiveRecordモデルを指定してRails統合を有効化する |
| Structured Output | Schema DSL によりLLMの出力をHashとして受け取る機能 |

### 2.2 本プロジェクト固有の用語

| 用語 | 定義 |
|------|------|
| 統合ワークフロー | ユーザーのトピック入力から完成記事返却までの一連の処理フロー。5つのAgentic Workflowパターンを1つのフローに統合する |
| 記事タイプ | ClassifierAgent が分類する記事の種別。tutorial（チュートリアル）、comparison（比較記事）、explanation（解説記事）の3種 |
| 分析フェーズ | 記事ドラフトに対する3種の並行分析（SEO分析、可読性分析、技術正確性チェック）を指す。Parallelパターンで実行 |
| レビューフェーズ | 3名のレビュアーAgent（文法、構成、技術）が並行レビューし、SynthesizerAgent が統合する。Fan-Out/Fan-Inパターンで実行 |
| 改善ループ | CriticAgent が記事を評価し、不合格の場合にWriterAgent が改善を行う反復処理。最大3回。Evaluator-Optimizerパターンで実行 |

---

## 3. 機能要件

### 3.1 統合ワークフロー

#### FR-001: 統合ワークフローの実行

| 項目 | 内容 |
|------|------|
| 要件ID | FR-001 |
| 要件名 | 統合ワークフローの実行 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agentic Workflows（5パターン統合） |

**説明:**

ユーザーがチャットでトピックを入力すると、以下の一連のワークフローが自動実行され、完成した記事が返される。

**全体フロー:**

```
ユーザー入力: 「〇〇について記事を書いて」
    │
    ▼
[Step 1: Routing]
ClassifierAgent が記事タイプを分類
→ tutorial / comparison / explanation
    │
    ▼
[Step 2: Sequential]
ResearchAgent がトピックをリサーチ
→ リサーチ結果を専門WriterAgent に渡す
→ WriterAgent が記事ドラフトを生成
    │
    ▼
[Step 3: Parallel]
3つの分析を同時実行（Async gem）
├── SEO分析Tool
├── 可読性分析Tool
└── 技術正確性チェックTool
    │
    ▼
[Step 4: Fan-Out/Fan-In]
3つのレビュアーAgentが並行レビュー（Async gem）
├── GrammarReviewerAgent（文法）
├── StructureReviewerAgent（構成）
└── TechnicalReviewerAgent（技術）
→ SynthesizerAgent が統合レビューを生成
    │
    ▼
[Step 5: Evaluator-Optimizer]
CriticAgent が総合評価（pass / revise）
├── pass → 完成記事を返却
└── revise → WriterAgent が改善 → 再評価（最大3回ループ）
    │
    ▼
完成記事をストリーミングで返却
```

**ワークフロー制御クラス:**

統合ワークフロー全体を制御する `ArticleWorkflow` クラス（純Rubyクラス）を設ける。各ステップの呼び出し、データの受け渡し、ループ制御を担当する。

---

### 3.2 Agent 定義

#### FR-010: ClassifierAgent（記事タイプ分類）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-010 |
| 要件名 | ClassifierAgent による記事タイプ分類 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, schema）、Structured Output（インラインSchema）、Routingパターン |

**説明:**

ユーザーが入力したトピックを分析し、最適な記事タイプ（tutorial / comparison / explanation）を分類する。

- Structured Output を使用し、分類結果を型安全なHashで返す
- Schema: `{ article_type: string (enum), reasoning: string }`
- 分類結果に基づき、後続の WriterAgent の instructions を切り替える（Routingパターン）
- モデルは Gemini API 統一とし、instructions の内容で専門性を切り替える

#### FR-011: ResearchAgent（トピックリサーチ）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-011 |
| 要件名 | ResearchAgent によるトピックリサーチ |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, tools）、ERBテンプレート、Tool Calling、Sequentialパターン |

**説明:**

トピックと記事タイプを受け取り、記事執筆に必要な情報をリサーチする。

- Tool（KeywordExtractTool）を使用してトピックのキーワードを抽出する
- instructions は引数なしの ERBテンプレート自動参照（`app/prompts/research_agent/instructions.txt.erb`）で管理する
- リサーチ結果を自然言語テキストとして返す
- 出力は後続の WriterAgent への入力となる（Sequentialパターン）

#### FR-012: WriterAgent（記事執筆）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-012 |
| 要件名 | WriterAgent による記事ドラフト生成 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, tools, temperature）、動的設定（ブロック）、Tool Calling |

**説明:**

リサーチ結果と記事タイプを受け取り、記事ドラフトを生成する。

- 記事タイプに応じた instructions を動的に設定する（ブロックによる遅延評価）
- instructions はブロック形式で article_type に応じた動的プロンプトを構築する
- CharacterCountTool を Agent DSL の `tools` マクロで宣言する。Tool Choice制御（`choice: :required`）はワークフロー側で `chat.with_tools(..., choice: :required)` を使用して実証する
- 改善ループで再呼び出しされる場合は、フィードバックを含むプロンプトで再生成する

#### FR-013: GrammarReviewerAgent（文法レビュー）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-013 |
| 要件名 | GrammarReviewerAgent による文法レビュー |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, schema）、Structured Output（外部Schemaクラス）、Fan-Out/Fan-Inパターン |

**説明:**

記事ドラフトの文法・表現をレビューする。

- 外部Schemaクラス（`ReviewResultSchema`）を使用して構造化された結果を返す
- Schema: `{ score: integer, issues: array, suggestions: string }`
- Fan-Out/Fan-In パターンの Fan-Out 側として、他のレビュアーAgentと並行実行される

#### FR-014: StructureReviewerAgent（構成レビュー）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-014 |
| 要件名 | StructureReviewerAgent による構成レビュー |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, schema）、Structured Output（外部Schemaクラス共有）、Fan-Out/Fan-Inパターン |

**説明:**

記事ドラフトの構成・論理展開をレビューする。

- GrammarReviewerAgent と同じ `ReviewResultSchema` を共有して使用する（Schemaクラスの再利用を実証）
- Fan-Out/Fan-In パターンの Fan-Out 側として並行実行

#### FR-015: TechnicalReviewerAgent（技術レビュー）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-015 |
| 要件名 | TechnicalReviewerAgent による技術正確性レビュー |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, schema）、Structured Output（外部Schemaクラス共有）、Fan-Out/Fan-Inパターン |

**説明:**

記事ドラフトの技術的正確性をレビューする。

- `ReviewResultSchema` を共有して使用する
- Fan-Out/Fan-In パターンの Fan-Out 側として並行実行

#### FR-016: SynthesizerAgent（レビュー統合）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-016 |
| 要件名 | SynthesizerAgent によるレビュー統合 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions）、Fan-Out/Fan-Inパターン |

**説明:**

3つのレビュアーAgent の結果を受け取り、統合レビューを生成する。

- 各レビュー結果の優先度を判断し、統合的なフィードバックを自然言語テキストとして返す
- Fan-Out/Fan-In パターンの Fan-In 側として機能する

#### FR-017: CriticAgent（品質評価）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-017 |
| 要件名 | CriticAgent による品質評価 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, schema）、Structured Output（インラインSchema）、Evaluator-Optimizerパターン |

**説明:**

記事ドラフト、分析結果、統合レビュー結果を総合的に評価し、合否判定を行う。

- インライン Schema DSL を使用: `{ verdict: string (enum: "pass"/"revise"), feedback: string }`
- verdict が "revise" の場合、feedback を WriterAgent に渡して改善させる
- 最大3回の評価ループを構成する（ループ制御は ArticleWorkflow が担当）

#### FR-018: SEOAnalyzerAgent（SEO分析）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-018 |
| 要件名 | SEOAnalyzerAgent によるSEO分析 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, tools）、Tool Calling、Parallelパターン |

**説明:**

記事ドラフトのSEO観点での分析を行う。

- KeywordExtractTool でキーワードを抽出し、SeoCheckTool でSEO分析を行う
- Parallel パターンの1タスクとして、他の分析Agentと並行実行される
- 分析結果を自然言語テキストとして返す

#### FR-019: ReadabilityAnalyzerAgent（可読性分析）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-019 |
| 要件名 | ReadabilityAnalyzerAgent による可読性分析 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, tools）、Tool Calling、Parallelパターン |

**説明:**

記事ドラフトの可読性を分析する。

- ReadabilityScoreTool を使用して可読性スコアを算出する
- Parallel パターンの1タスクとして並行実行
- 分析結果を自然言語テキストとして返す

#### FR-020: TechnicalAccuracyAgent（技術正確性チェック）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-020 |
| 要件名 | TechnicalAccuracyAgent による技術正確性チェック |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（model, instructions, tools）、Tool Calling、Parallelパターン |

**説明:**

記事ドラフトの技術的正確性をチェックする。

- CodeBlockAnalyzerTool を使用してコードブロックの構文チェックを行う
- Parallel パターンの1タスクとして並行実行
- 分析結果を自然言語テキストとして返す

---

### 3.3 Tool 定義

#### FR-030: CharacterCountTool（文字数カウント）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-030 |
| 要件名 | CharacterCountTool |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool Calling（基本定義、パラメータDSL）、パラメータバリデーション |

**説明:**

テキストの文字数をカウントして返す。

- パラメータ: `text` (string, required)
- パラメータバリデーション: `text` が空文字の場合にエラーHashを返す
- 戻り値: 文字数、単語数（空白区切り）、行数を含むHash
- WriterAgent の Agent DSL `tools` マクロで宣言し、通常の Tool Calling として動作する。Tool Choice制御はワークフロー側で実証する

#### FR-031: KeywordExtractTool（キーワード抽出）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-031 |
| 要件名 | KeywordExtractTool |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool Calling（基本定義、パラメータDSL）、パラメータバリデーション |

**説明:**

テキストからキーワードを抽出する。純Ruby実装（形態素解析ではなく、頻出単語の統計的抽出）。

- パラメータ: `text` (string, required), `max_keywords` (integer, optional, default: 10)
- パラメータバリデーション: `text` が空文字の場合にエラーHashを返す、`max_keywords` の範囲チェック（1-50）
- 戻り値: キーワードの配列

#### FR-032: ReadabilityScoreTool（可読性スコア算出）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-032 |
| 要件名 | ReadabilityScoreTool |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool Calling（パラメータDSL — ネストオブジェクト）、Tool内エラーハンドリング |

**説明:**

テキストの可読性を数値スコアで算出する。純Ruby実装。

- パラメータ: `text` (string, required), `options` (object, optional) — ネストオブジェクトの実証
  - `options.include_details` (boolean): 詳細分析を含めるか
- 平均文長、漢字比率等の簡易的な指標でスコアを算出する
- 戻り値: スコア（0-100）と分析詳細
- エラーハンドリング: テキストが短すぎる場合に `{ error: "..." }` を返す（回復可能なエラー）

#### FR-033: SeoCheckTool（SEOチェック）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-033 |
| 要件名 | SeoCheckTool |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool Calling（パラメータDSL — 配列パラメータ）、パラメータバリデーション |

**説明:**

記事テキストとキーワードリストを受け取り、SEO観点でのチェック結果を返す。純Ruby実装。

- パラメータ: `text` (string, required), `target_keywords` (array of string, required) — 配列パラメータの実証
- チェック項目: キーワード出現頻度、見出し構造（Markdown `#` の階層）、メタ情報の有無
- パラメータバリデーション: `target_keywords` が空配列の場合にエラーHashを返す
- 戻り値: 各チェック項目のスコアと改善提案

#### FR-034: CodeBlockAnalyzerTool（コードブロック解析）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-034 |
| 要件名 | CodeBlockAnalyzerTool |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool Calling（基本定義）、Tool内エラーハンドリング |

**説明:**

Markdownテキスト内のコードブロックを抽出し、基本的な構文チェックを行う。純Ruby実装。

- パラメータ: `text` (string, required)
- チェック項目: コードブロック数、言語指定の有無、括弧の対応チェック
- 回復可能なエラーハンドリング: コードブロックが存在しない場合に `{ error: "..." }` を返す
- 戻り値: コードブロックごとの分析結果の配列

#### FR-035: ArticleExportTool（記事エクスポート）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-035 |
| 要件名 | ArticleExportTool |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool Calling（基本定義）、halt |

**説明:**

完成した記事をMarkdown形式に整形して halt で直接返すTool。ワークフローの最終ステップ（完成記事の返却）で使用する。

- パラメータ: `title` (string, required), `content` (string, required), `tags` (array of string, required)
- Evaluator-Optimizer で "pass" になった後、最終記事を整形して halt で返す
- `halt` を使用してTool結果を直接返す（LLMによる追加応答生成をスキップ）。halt の実証はこのToolで行う
- 戻り値: Markdown形式に整形された記事テキスト

---

### 3.4 Structured Output（Schema定義）

#### FR-040: ClassificationSchema（分類結果スキーマ）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-040 |
| 要件名 | ClassificationSchema |
| 優先度 | Must |
| 実証するRubyLLM機能 | Structured Output — インラインSchema DSL |

**説明:**

ClassifierAgent の出力スキーマ。インライン Schema DSL で定義する。

```
schema do
  string :article_type, enum: ["tutorial", "comparison", "explanation"]
  string :reasoning
end
```

#### FR-041: ReviewResultSchema（レビュー結果スキーマ）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-041 |
| 要件名 | ReviewResultSchema |
| 優先度 | Must |
| 実証するRubyLLM機能 | Structured Output — 外部Schemaクラス（`RubyLLM::Schema`）|

**説明:**

3つのレビュアーAgent が共通で使用する出力スキーマ。外部 Schema クラスとして定義する。

```
class ReviewResultSchema < RubyLLM::Schema
  integer :score, description: "0-100のスコア"
  array :issues, of: :string, description: "検出された問題点のリスト"
  string :suggestions, description: "改善提案"
end
```

- 複数のAgentが同一Schemaクラスを共有する構成により、Schemaクラスの再利用性を実証する

#### FR-042: CriticResultSchema（評価結果スキーマ）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-042 |
| 要件名 | CriticResultSchema |
| 優先度 | Must |
| 実証するRubyLLM機能 | Structured Output — インラインSchema DSL |

**説明:**

CriticAgent の出力スキーマ。インライン Schema DSL で定義する。

```
schema do
  string :verdict, enum: ["pass", "revise"]
  string :feedback
end
```

---

### 3.5 Rails 統合

#### FR-050: チャット永続化（acts_as_chat）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-050 |
| 要件名 | acts_as_chat によるチャット永続化 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Rails統合（acts_as_chat, acts_as_message, acts_as_tool_call）、ジェネレータ（ruby_llm:install） |

**説明:**

`rails generate ruby_llm:install` でChat, Message, ToolCallモデルを生成し、チャット履歴をDBに永続化する。

- Chat モデル: `acts_as_chat`
- Message モデル: `acts_as_message`
- ToolCall モデル: `acts_as_tool_call`

#### FR-051: チャットUI（ruby_llm:chat_ui）

| 項目 | 内容 |
|------|------|
| 要件ID | FR-051 |
| 要件名 | Tailwind チャットUI |
| 優先度 | Must |
| 実証するRubyLLM機能 | Rails統合（ジェネレータ: ruby_llm:chat_ui）|

**説明:**

`rails generate ruby_llm:chat_ui` で生成されるTailwindベースのチャットUIを使用する。

- 生成されたUI をベースとし、必要最小限のカスタマイズに留める
- ユーザーのメッセージ送信とアシスタントの応答表示が画面上で確認できること

#### FR-052: Turbo Streams ストリーミング

| 項目 | 内容 |
|------|------|
| 要件ID | FR-052 |
| 要件名 | Turbo Streams によるストリーミング応答 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Rails統合（Turbo Streams ストリーミング）|

**説明:**

最終的な完成記事の返却時に、Turbo Streams を使用してストリーミング表示する。

- `broadcast_append_to` でチャンクごとにUIを更新する
- ワークフロー実行中のステータス表示（「分類中...」「リサーチ中...」等）も Turbo Streams で配信する

#### FR-053: Agent の chat_model 統合

| 項目 | 内容 |
|------|------|
| 要件ID | FR-053 |
| 要件名 | Agent の chat_model によるActiveRecord統合 |
| 優先度 | Must |
| 実証するRubyLLM機能 | Agent DSL（chat_model）、Rails統合 |

**説明:**

ユーザーとの対話を担当するフロントのAgent（またはワークフロー起点のAgent）に `chat_model Chat` を宣言し、チャット履歴がActiveRecord経由でDBに永続化されることを実証する。

- `SupportAgent.create!` による新規チャット作成
- `SupportAgent.find(id)` による既存チャット再開

---

### 3.6 エラーハンドリング

#### FR-060: Tool内パラメータバリデーション

| 項目 | 内容 |
|------|------|
| 要件ID | FR-060 |
| 要件名 | Tool内のパラメータバリデーション |
| 優先度 | Must |
| 実証するRubyLLM機能 | Tool内エラーハンドリング（回復可能なエラー）、セキュリティ |

**説明:**

全Toolの `execute` メソッドにおいて、以下のバリデーションを実装する。

- パラメータの型チェック
- 値の範囲・長さチェック
- 不正入力に対して `{ error: "メッセージ" }` を返す（回復可能なエラー — LLMが再試行を判断）
- `eval`, `system`, `send` は使用しない（公式ドキュメントのセキュリティガイドライン準拠）

#### FR-061: リトライ設定

| 項目 | 内容 |
|------|------|
| 要件ID | FR-061 |
| 要件名 | RubyLLM のリトライ設定 |
| 優先度 | Should |
| 実証するRubyLLM機能 | エラーハンドリング（自動リトライ、エラー階層）|

**説明:**

`RubyLLM.configure` で自動リトライの設定を行う。

- `max_retries`, `retry_interval`, `retry_backoff_factor` を明示的に設定する
- 設定値はデモアプリとして妥当なデフォルト値（max_retries: 3）を使用する

#### FR-062: ワークフローレベルのエラーハンドリング

| 項目 | 内容 |
|------|------|
| 要件ID | FR-062 |
| 要件名 | ワークフローレベルのエラーハンドリング |
| 優先度 | Should |
| 実証するRubyLLM機能 | エラーハンドリング（エラー階層の rescue）|

**説明:**

ArticleWorkflow 内で、各ステップのエラーをRubyLLMのエラー階層に基づいて rescue し、ユーザーに適切なエラーメッセージを返す。

- `RubyLLM::RateLimitError`: レート制限時のメッセージ表示
- `RubyLLM::ContextLengthExceededError`: 記事が長すぎる場合のメッセージ表示
- その他の `RubyLLM::Error`: 汎用エラーメッセージ

---

### 3.7 ワークフロー進捗表示

#### FR-070: ワークフロー進捗のリアルタイム表示

| 項目 | 内容 |
|------|------|
| 要件ID | FR-070 |
| 要件名 | ワークフロー実行中の進捗表示 |
| 優先度 | Should |
| 実証するRubyLLM機能 | Rails統合（Turbo Streams）|

**説明:**

ワークフロー実行中に、現在のステップをリアルタイムでUIに表示する。

- 表示例: 「記事タイプを分類中...」→「リサーチ中...」→「記事を執筆中...」→「分析中...」→「レビュー中...」→「品質評価中...」→「完成！」
- Turbo Streams の `broadcast_replace_to` または `broadcast_append_to` で進捗を配信する

---

## 4. 非機能要件

### 4.1 技術スタック

| 項目 | 仕様 |
|------|------|
| Ruby | 最新安定版 |
| Rails | 最新安定版 |
| RubyLLM | 最新安定版（v1.14.0+）|
| LLMプロバイダ | Gemini API（Google AI Studio経由）|
| LLMモデル | gemini-2.5-flash（全Agent共通）|
| 非同期処理 | Async gem |
| ruby_llm-schema | RubyLLM本体のgemspec依存に含まれるが、外部Schemaクラス（`RubyLLM::Schema`）使用のため明示的に追加 |
| CSS | Tailwind CSS（chat_ui ジェネレータ付属）|
| フロントエンド | Hotwire（Turbo + Stimulus）|
| データベース | SQLite（デモ用）|
| バックグラウンドジョブ | Solid Queue または Active Job（Rails標準）|

### 4.2 パフォーマンス

- ワークフロー全体の実行時間について、上限の制約は設けない（LLMのレスポンス時間に依存するため）
- Parallel / Fan-Out ステップでは Async gem による並行実行で、直列実行と比較して実行時間を短縮する
- 改善ループは最大3回に制限する

### 4.3 セキュリティ

- Tool の `execute` メソッドに渡されるパラメータは信頼できない入力として扱う
- `eval`, `system`, `send` を Tool 内で使用しない
- パラメータの型・範囲・形式のバリデーションを各Toolで実施する
- APIキーは環境変数で管理し、コードにハードコードしない

### 4.4 可読性・教育性

- デモアプリとしてのコードの可読性を最優先する
- 各Agent、Tool、Schemaクラスは単一責任で設計する
- コード内コメントは、RubyLLM機能の実証箇所が読者に分かるように記載する

---

## 5. 制約条件

| # | 制約 | 理由 |
|---|------|------|
| C-1 | LLMプロバイダは Gemini API（Google AI Studio経由）に統一する | ユーザー指定。Routingパターンではモデルを変えず、instructions で専門性を切り替える |
| C-2 | 全Toolは外部API不要の純Ruby実装とする | デモ環境の再現性確保。外部APIへの依存を排除し、誰でもすぐに動かせる状態にする |
| C-3 | Async gem を使用して並列実行する | RubyLLM が Net::HTTP を使用しており、Fiber scheduler と協調するため、Async との組み合わせが公式推奨 |
| C-4 | `ruby_llm:chat_ui` ジェネレータで生成されたUIをベースとする | UIの自作を避け、RubyLLMのRails統合機能の実証に集中する |
| C-5 | 本番運用を想定した要件は含めない | デモアプリとしての簡潔さを重視。認証・認可、スケーラビリティ、監視等は対象外 |
| C-6 | 改善ループは最大3回とする | 無限ループ防止。デモとして妥当な回数 |
| C-7 | RubyLLM v1.12.0 以降の Agent 機能を使用する | Agent DSL は v1.12.0 で導入。v1.13.0 で複数のバグ修正あり。最新版を使用すること |

---

## 6. RubyLLM 機能カバレッジマトリクス

本アプリで実証する RubyLLM 機能と、各機能要件の対応関係を示す。

### 6.1 Agent DSL

| RubyLLM機能 | 対応する機能要件 | 実証方法 |
|-------------|-----------------|---------|
| `model` マクロ | FR-010 〜 FR-020（全Agent） | 全Agent で `model "gemini-2.5-flash"` を宣言 |
| `instructions` マクロ（静的） | FR-010, FR-013 〜 FR-020 | 各Agent に固定の instructions を設定 |
| `instructions` マクロ（動的ブロック） | FR-012 | WriterAgent で記事タイプに応じた instructions をブロックで動的設定 |
| ERBテンプレート | FR-011 | ResearchAgent の instructions を `app/prompts/` のERBテンプレートで管理 |
| `tools` マクロ | FR-011, FR-012, FR-018 〜 FR-020 | 各Agent にTool を宣言 |
| `schema` マクロ | FR-010, FR-013 〜 FR-015, FR-017 | 分類結果、レビュー結果、評価結果の構造化出力 |
| `temperature` マクロ | FR-012 | WriterAgent で創造性を制御 |
| `inputs` マクロ | FR-012 | WriterAgent でランタイム入力変数（記事タイプ等）を宣言 |
| `chat_model` マクロ | FR-053 | フロントAgent で ActiveRecord統合を有効化 |

### 6.2 Tool Calling

| RubyLLM機能 | 対応する機能要件 | 実証方法 |
|-------------|-----------------|---------|
| 基本的なTool定義 | FR-030 〜 FR-035 | 6つのToolクラスを定義 |
| パラメータDSL（基本型） | FR-030, FR-031, FR-034 | string, integer パラメータ |
| パラメータDSL（ネストオブジェクト） | FR-032 | ReadabilityScoreTool の `options` パラメータ |
| パラメータDSL（配列） | FR-033 | SeoCheckTool の `target_keywords` パラメータ |
| halt | FR-035 | ArticleExportTool で完成記事を直接返却 |
| Tool Choice 制御 | FR-012 | ワークフロー側で `chat.with_tools(..., choice: :required)` を使用 |

### 6.3 Structured Output

| RubyLLM機能 | 対応する機能要件 | 実証方法 |
|-------------|-----------------|---------|
| インライン Schema DSL | FR-040, FR-042 | ClassifierAgent, CriticAgent |
| 外部 Schema クラス | FR-041 | ReviewResultSchema を3つのレビュアーAgent で共有 |

### 6.4 Agentic Workflows

| RubyLLM機能 | 対応する機能要件 | 実証方法 |
|-------------|-----------------|---------|
| Sequential | FR-001（Step 2）, FR-011, FR-012 | ResearchAgent → WriterAgent の直列実行 |
| Routing | FR-001（Step 1）, FR-010 | ClassifierAgent の分類結果に基づくWriterAgent の instructions 切り替え |
| Parallel | FR-001（Step 3）, FR-018 〜 FR-020 | 3つの分析Agent を Async gem で並行実行 |
| Fan-Out/Fan-In | FR-001（Step 4）, FR-013 〜 FR-016 | 3つのレビュアーAgent（Fan-Out）→ SynthesizerAgent（Fan-In）|
| Evaluator-Optimizer | FR-001（Step 5）, FR-012, FR-017 | CriticAgent → WriterAgent の改善ループ（最大3回）|

### 6.5 Rails 統合

| RubyLLM機能 | 対応する機能要件 | 実証方法 |
|-------------|-----------------|---------|
| acts_as_chat | FR-050 | Chat モデルに宣言 |
| chat_model | FR-053 | フロントAgent に宣言 |
| Turbo Streams ストリーミング | FR-052, FR-070 | 完成記事のストリーミング表示、進捗表示 |
| ジェネレータ（ruby_llm:install） | FR-050 | Chat/Message/ToolCall モデル生成 |
| ジェネレータ（ruby_llm:chat_ui） | FR-051 | Tailwind チャットUI 生成 |

### 6.6 エラーハンドリング

| RubyLLM機能 | 対応する機能要件 | 実証方法 |
|-------------|-----------------|---------|
| エラー階層 | FR-062 | ArticleWorkflow でのエラー種別ごとの rescue |
| 自動リトライ | FR-061 | RubyLLM.configure でリトライ設定 |
| Tool内エラーハンドリング（回復可能） | FR-030, FR-031, FR-032, FR-033, FR-034, FR-060 | 各Tool で `{ error: "..." }` を返す |
| Tool内セキュリティ（バリデーション） | FR-060 | 全Tool でパラメータバリデーション実装 |

---

## 付録A: Agent・Tool・Schema 一覧

### Agent 一覧

| Agent クラス名 | 役割 | 使用Tool | 使用Schema | Workflowパターン |
|---------------|------|----------|-----------|-----------------|
| ClassifierAgent | 記事タイプ分類 | なし | インライン（FR-040） | Routing |
| ResearchAgent | トピックリサーチ | KeywordExtractTool | なし | Sequential |
| WriterAgent | 記事ドラフト生成・改善 | CharacterCountTool | なし | Sequential, Evaluator-Optimizer |
| SEOAnalyzerAgent | SEO分析 | KeywordExtractTool, SeoCheckTool | なし | Parallel |
| ReadabilityAnalyzerAgent | 可読性分析 | ReadabilityScoreTool | なし | Parallel |
| TechnicalAccuracyAgent | 技術正確性チェック | CodeBlockAnalyzerTool | なし | Parallel |
| GrammarReviewerAgent | 文法レビュー | なし | ReviewResultSchema（FR-041） | Fan-Out/Fan-In |
| StructureReviewerAgent | 構成レビュー | なし | ReviewResultSchema（FR-041） | Fan-Out/Fan-In |
| TechnicalReviewerAgent | 技術レビュー | なし | ReviewResultSchema（FR-041） | Fan-Out/Fan-In |
| SynthesizerAgent | レビュー統合 | なし | なし | Fan-Out/Fan-In |
| CriticAgent | 品質評価 | なし | インライン（FR-042） | Evaluator-Optimizer |

### Tool 一覧

| Tool クラス名 | 機能 | パラメータ | 特殊機能 |
|--------------|------|-----------|---------|
| CharacterCountTool | 文字数カウント | text (string) | パラメータバリデーション |
| KeywordExtractTool | キーワード抽出 | text (string), max_keywords (integer) | パラメータバリデーション |
| ReadabilityScoreTool | 可読性スコア算出 | text (string), options (object) | ネストパラメータ, エラーハンドリング |
| SeoCheckTool | SEOチェック | text (string), target_keywords (array) | 配列パラメータ, バリデーション |
| CodeBlockAnalyzerTool | コードブロック解析 | text (string) | エラーハンドリング |
| ArticleExportTool | 記事エクスポート | title (string), body (string), tags (array) | halt |

### Schema 一覧

| Schema | 定義方式 | 使用Agent | フィールド |
|--------|---------|----------|-----------|
| ClassificationSchema | インラインDSL | ClassifierAgent | article_type (enum), reasoning |
| ReviewResultSchema | 外部Schemaクラス | GrammarReviewer, StructureReviewer, TechnicalReviewer | score (integer), issues (array), suggestions (string) |
| CriticResultSchema | インラインDSL | CriticAgent | verdict (enum), feedback |
