# 用語集

**作成日**: 2026/03/28
**入力文書**: `docs/requirements/requirements.md`、`docs/rubyllm-agent-features.md`

## 凡例

- **正式用語**: 本プロジェクトのドキュメント・コード内で使用する統一名称
- **別名**: 同義だが統一のため使用しない表現
- **禁止表現**: 誤解を招くため使用禁止の表現
- **カテゴリ**: RubyLLM / アーキテクチャ / ワークフロー / Rails / ドメイン

## 用語一覧

### RubyLLM コア

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| RubyLLM | RubyLLM | RubyLLM | Ruby向けLLM統合ライブラリ（gem）。本プロジェクトではv1.14.0+を使用する | ruby_llm | 「Ruby LLM」（スペース区切り。gem名と一致しない） |
| Agent（クラス） | Agent (class) | RubyLLM | `RubyLLM::Agent` を継承したクラス。モデル、instructions、Tool、Schema をクラスマクロで宣言する。v1.12.0で導入 | エージェントクラス | 「ruby_llm-agents」（別gemとの混同。adham90/ruby_llm-agents はプロダクションモニタリング・コスト管理等を提供する別物） |
| Agent（概念） | Agent (concept) | RubyLLM | LLMにToolやSchemaを組み合わせて自律的にタスクを遂行させる設計パターンの総称 | AIエージェント | 「Bot」「チャットボット」（Agent機能の範囲を過小評価する表現） |
| Agent DSL | Agent DSL | RubyLLM | Agent クラス定義に使用するクラスマクロ群の総称。`model`, `instructions`, `tools`, `schema`, `temperature`, `inputs`, `chat_model`, `context`, `thinking`, `params`, `headers` を含む | エージェントDSL | 「Agent API」（DSLとAPIは異なる概念。DSLはクラスレベルの宣言的構文を指す） |
| Tool | Tool | RubyLLM | `RubyLLM::Tool` を継承したクラス。`description`, `params`, `execute` の3要素で構成し、LLMが自動的に呼び出す | ツール | 「プラグイン」「関数」（RubyLLMの正式名称はTool） |
| Schema | Schema | RubyLLM | Agent の出力を型安全な構造に強制する定義。インラインDSL、外部Schemaクラス（`RubyLLM::Schema`）、JSON Schemaハッシュの3方式がある。RubyLLM固有の機能名として使用する | 出力スキーマ | 「スキーマ」（一般的なDBスキーマとの混同。RubyLLM機能を指す場合は英語表記の「Schema」を使用する） |
| Structured Output | Structured Output | RubyLLM | Schema DSL によりLLMの出力をHashとして受け取る機能の総称 | 構造化出力 | 「JSON出力」（Hashとして返される。JSONはDB永続化時の形式） |
| halt | halt | RubyLLM | Tool内で呼び出すと、LLMによる追加応答生成をスキップし、Toolの出力をそのまま最終応答として返すメカニズム | — | 「停止」「中断」（haltは処理の中断ではなく、Toolの出力を最終応答として確定する制御フロー） |
| Tool Choice | Tool Choice | RubyLLM | LLMによるTool呼び出しの振る舞い制御。`:auto`, `:required`, `:none`, 特定Tool名指定の4モードがある。v1.13.0+で導入 | ツール選択 | 「ツール制御」（Tool Choiceは公式API用語） |

### Agent DSL クラスマクロ

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| `model` マクロ | model macro | RubyLLM | 使用するLLMモデルとプロバイダを指定するクラスマクロ。例: `model "gemini-2.5-flash"` | — | — |
| `instructions` マクロ | instructions macro | RubyLLM | システムプロンプトを設定するクラスマクロ。静的文字列、動的ブロック、Lambda、引数なし（ERBテンプレート自動参照）の4形式がある | — | 「プロンプト設定」（instructionsはAgent DSLの正式名称） |
| `tools` マクロ | tools macro | RubyLLM | Agent が利用可能なToolクラスを宣言するクラスマクロ。ブロック形式でランタイム依存のTool構成も可能 | — | — |
| `schema` マクロ | schema macro | RubyLLM | 出力スキーマを定義するクラスマクロ。インラインDSL、外部Schemaクラス、JSON Schemaハッシュの3方式を受け付ける | — | — |
| `temperature` マクロ | temperature macro | RubyLLM | 応答のランダム性を制御するクラスマクロ。0.0（決定的）〜 2.0（高ランダム性）の範囲 | — | — |
| `inputs` マクロ | inputs macro | RubyLLM | ランタイム入力変数を宣言するクラスマクロ。ERBテンプレート内で参照可能な変数を定義する | — | — |
| `chat_model` マクロ | chat_model macro | RubyLLM | ActiveRecordモデルを指定してRails統合を有効化するクラスマクロ。`chat_model Chat` のように宣言する | — | 「チャットモデル」（ActiveRecordモデルクラスの指定を意味する。LLMのモデルとは無関係） |
| `context` マクロ | context macro | RubyLLM | 設定コンテキストを提供するクラスマクロ | — | — |
| `thinking` マクロ | thinking macro | RubyLLM | Extended Thinking（拡張思考）を有効化するクラスマクロ | — | — |

### Agentic Workflows（5パターン）

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| Agentic Workflows | Agentic Workflows | ワークフロー | 複数のAgentを組み合わせてタスクを遂行するマルチエージェント構成パターンの総称。RubyLLMでは純Rubyのクラスとメソッド呼び出しで構成する（外部フレームワーク不要） | マルチエージェントパターン | 「LangChainワークフロー」「LangGraphフロー」（RubyLLMは独自の純Rubyアプローチを採用しており、LangChain/LangGraphとは異なる） |
| Sequential | Sequential | ワークフロー | あるAgentの出力を次のAgentの入力として渡す直列実行パターン。本プロジェクトではResearchAgent → WriterAgent の連携で使用 | 直列実行、シーケンシャル | 「パイプライン」（パターン名としてSequentialを使用する） |
| Routing | Routing | ワークフロー | 分類Agentがクエリを判別し、適切な専門Agentにルーティングするパターン。本プロジェクトではClassifierAgentが記事タイプを分類して後続処理を切り替える | タスク分類、ルーティング | — |
| Parallel | Parallel | ワークフロー | Async gem を使い、独立した分析を並行実行するパターン。本プロジェクトでは3つの分析Agent（SEO、可読性、技術正確性）を同時実行する | 並列実行 | — |
| Fan-Out/Fan-In | Fan-Out/Fan-In | ワークフロー | 複数の専門Agentが並行して分析（Fan-Out）し、Synthesizer Agentが結果を統合（Fan-In）するパターン。本プロジェクトでは3つのレビュアーAgent → SynthesizerAgent で使用 | 並列分析→統合 | 「Map/Reduce」（パターン名としてFan-Out/Fan-Inを使用する） |
| Evaluator-Optimizer | Evaluator-Optimizer | ワークフロー | Draft Agentが生成→Critic Agentが評価→不合格なら再生成を最大N回繰り返す品質保証ループパターン。本プロジェクトではCriticAgent → WriterAgent の改善ループ（最大3回）で使用 | 品質保証ループ | 「フィードバックループ」（Evaluator-Optimizerはパターンの正式名称） |

### Rails統合

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| acts_as_chat | acts_as_chat | Rails | Rails ActiveRecordモデルにチャット永続化機能を付与するマクロ。Chatモデルに宣言する | — | 「チャット機能」（acts_as_chatはActiveRecordマクロの正式名称） |
| acts_as_message | acts_as_message | Rails | Rails ActiveRecordモデルにメッセージ永続化機能を付与するマクロ。Messageモデルに宣言する | — | — |
| acts_as_tool_call | acts_as_tool_call | Rails | Rails ActiveRecordモデルにTool呼び出し永続化機能を付与するマクロ。ToolCallモデルに宣言する | — | — |
| ruby_llm:install | ruby_llm:install | Rails | Chat, Message, ToolCallモデルとマイグレーションを一括生成するRailsジェネレータコマンド | — | — |
| ruby_llm:chat_ui | ruby_llm:chat_ui | Rails | TailwindベースのチャットUIを生成するRailsジェネレータコマンド | — | — |
| ruby_llm:agent | ruby_llm:agent | Rails | Agentクラスのスキャフォールドを生成するRailsジェネレータコマンド | — | — |
| ruby_llm:tool | ruby_llm:tool | Rails | Toolクラスのスキャフォールドを生成するRailsジェネレータコマンド | — | — |
| ruby_llm:schema | ruby_llm:schema | Rails | Schemaクラスのスキャフォールドを生成するRailsジェネレータコマンド | — | — |
| Turbo Streams | Turbo Streams | Rails | Hotwireの一部で、サーバーからクライアントへのリアルタイムDOM更新を行う仕組み。本プロジェクトではストリーミング応答表示と進捗表示に使用する | — | 「ストリーミング」（Turbo StreamsはHotwireの技術名。LLMのストリーミング応答とは異なる概念） |
| ストリーミング | Streaming | Rails | LLMからの応答をトークン単位で逐次受信・表示する機能。Turbo Streams経由でUIに配信される | — | 「Turbo Streams」（ストリーミングはLLM応答の受信方式。Turbo StreamsはDOM更新の配信技術。両者は連携するが別概念） |
| Hotwire | Hotwire | Rails | Railsのフロントエンドフレームワーク。Turbo（Turbo Drive, Turbo Frames, Turbo Streams）とStimulusで構成される | — | — |

### エコシステム

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| ruby_llm-schema | ruby_llm-schema | RubyLLM | JSON Schema定義用DSLを提供するエコシステムgem。外部Schemaクラス（`RubyLLM::Schema`）の基盤 | — | 「RubyLLM Schema」（gem名はハイフン区切りの `ruby_llm-schema`） |
| ruby_llm-mcp | ruby_llm-mcp | RubyLLM | Model Context Protocol サーバー連携を提供するエコシステムgem | — | — |
| ruby_llm-instrumentation | ruby_llm-instrumentation | RubyLLM | ActiveSupport::Notifications による計装を提供するエコシステムgem | — | — |
| ruby_llm-monitoring | ruby_llm-monitoring | RubyLLM | コスト・スループット・エラー監視ダッシュボードを提供するエコシステムgem | — | — |
| ruby_llm-agents | ruby_llm-agents | RubyLLM | adham90/ruby_llm-agents。プロダクションモニタリング・コスト管理等を提供する**別gem**。RubyLLM本体のAgent機能とは無関係 | — | 「RubyLLMのAgent gem」「Agent拡張」（RubyLLM本体のAgent機能との混同を防ぐため、常に別gemであることを明記すること） |

### 本プロジェクト固有（ワークフロー）

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| 統合ワークフロー | Integrated Workflow | ドメイン | ユーザーのトピック入力から完成記事返却までの一連の処理フロー。5つのAgentic Workflowパターンを1つのフローに統合する。ArticleWorkflowクラスが制御を担当する | メインフロー、記事作成フロー | — |
| ArticleWorkflow | ArticleWorkflow | ドメイン | 統合ワークフロー全体を制御する純Rubyクラス。各ステップの呼び出し、データの受け渡し、ループ制御を担当する | ワークフローコントローラ | 「ArticleAgent」（ArticleWorkflowはAgentではなくワークフロー制御クラス） |
| 記事タイプ | Article Type | ドメイン | ClassifierAgent が分類する記事の種別。tutorial（チュートリアル）、comparison（比較記事）、explanation（解説記事）の3種 | 記事種別、カテゴリ | — |
| 分析フェーズ | Analysis Phase | ドメイン | 記事ドラフトに対する3種の並行分析（SEO分析、可読性分析、技術正確性チェック）を指す。Parallelパターンで実行される（ワークフローStep 3） | — | 「レビューフェーズ」（分析フェーズとレビューフェーズは別ステップ。分析はTool使用の定量的チェック、レビューはAgentによる定性的評価） |
| レビューフェーズ | Review Phase | ドメイン | 3名のレビュアーAgent（文法、構成、技術）が並行レビューし、SynthesizerAgent が統合する処理。Fan-Out/Fan-Inパターンで実行される（ワークフローStep 4） | — | 「分析フェーズ」（上記参照） |
| 改善ループ | Improvement Loop | ドメイン | CriticAgent が記事を評価し、不合格（revise）の場合にWriterAgent が改善を行う反復処理。最大3回。Evaluator-Optimizerパターンで実行される（ワークフローStep 5） | 品質改善ループ、リビジョンループ | — |

### 本プロジェクト固有（Agent）

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| ClassifierAgent | ClassifierAgent | ドメイン | 記事タイプ分類を行うAgent。Structured Output（インラインSchema）でtutorial/comparison/explanationを返す。Routingパターンの起点 | 分類Agent | — |
| ResearchAgent | ResearchAgent | ドメイン | トピックリサーチを行うAgent。KeywordExtractToolを使用。Sequentialパターンの前段 | リサーチAgent | — |
| WriterAgent | WriterAgent | ドメイン | 記事ドラフトを生成・改善するAgent。記事タイプに応じた動的instructions、ERBテンプレート、CharacterCountTool（choice: :required）を使用。SequentialパターンとEvaluator-Optimizerパターンの両方で使用される | 執筆Agent | — |
| SEOAnalyzerAgent | SEOAnalyzerAgent | ドメイン | 記事ドラフトのSEO分析を行うAgent。SeoCheckToolを使用。Parallelパターンの1タスク | SEO分析Agent | — |
| ReadabilityAnalyzerAgent | ReadabilityAnalyzerAgent | ドメイン | 記事ドラフトの可読性分析を行うAgent。ReadabilityScoreToolを使用。Parallelパターンの1タスク | 可読性分析Agent | — |
| TechnicalAccuracyAgent | TechnicalAccuracyAgent | ドメイン | 記事ドラフトの技術正確性チェックを行うAgent。CodeBlockAnalyzerToolを使用。Parallelパターンの1タスク | 技術正確性Agent | — |
| GrammarReviewerAgent | GrammarReviewerAgent | ドメイン | 記事ドラフトの文法・表現レビューを行うAgent。ReviewResultSchemaを使用。Fan-Out/Fan-InパターンのFan-Out側 | 文法レビュアー | — |
| StructureReviewerAgent | StructureReviewerAgent | ドメイン | 記事ドラフトの構成・論理展開レビューを行うAgent。ReviewResultSchemaを使用。Fan-Out/Fan-InパターンのFan-Out側 | 構成レビュアー | — |
| TechnicalReviewerAgent | TechnicalReviewerAgent | ドメイン | 記事ドラフトの技術的正確性レビューを行うAgent。ReviewResultSchemaを使用。Fan-Out/Fan-InパターンのFan-Out側 | 技術レビュアー | — |
| SynthesizerAgent | SynthesizerAgent | ドメイン | 3つのレビュアーAgent の結果を受け取り統合レビューを生成するAgent。Fan-Out/Fan-InパターンのFan-In側 | 統合Agent | — |
| CriticAgent | CriticAgent | ドメイン | 記事の品質評価を行うAgent。インラインSchemaでverdict（pass/revise）とfeedbackを返す。Evaluator-Optimizerパターンの評価側 | 品質評価Agent | — |

### 本プロジェクト固有（Tool）

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| CharacterCountTool | CharacterCountTool | ドメイン | テキストの文字数・単語数・行数をカウントして返すTool。パラメータバリデーションの実証に使用。WriterAgentからchoice: :requiredで呼び出される | 文字数カウントツール | — |
| KeywordExtractTool | KeywordExtractTool | ドメイン | テキストからキーワードを統計的に抽出するTool。純Ruby実装。パラメータバリデーション実装 | キーワード抽出ツール | — |
| ReadabilityScoreTool | ReadabilityScoreTool | ドメイン | テキストの可読性を数値スコアで算出するTool。ネストオブジェクトパラメータ（options.include_details）を持つ。純Ruby実装 | 可読性スコアツール | — |
| SeoCheckTool | SeoCheckTool | ドメイン | 記事テキストとキーワードリストのSEOチェックを行うTool。配列パラメータ（target_keywords）を持つ。純Ruby実装 | SEOチェックツール | — |
| CodeBlockAnalyzerTool | CodeBlockAnalyzerTool | ドメイン | Markdown内のコードブロックを抽出し構文チェックを行うTool。純Ruby実装。回復可能なエラーハンドリング実装 | コードブロック解析ツール | — |

### 本プロジェクト固有（Schema）

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| ClassificationSchema | ClassificationSchema | ドメイン | ClassifierAgentの出力スキーマ。インラインSchema DSLで定義。フィールド: article_type（enum）、reasoning | 分類スキーマ | — |
| ReviewResultSchema | ReviewResultSchema | ドメイン | 3つのレビュアーAgentが共有する外部Schemaクラス（`RubyLLM::Schema` 継承）。フィールド: score（integer）、issues（array）、suggestions（string） | レビュー結果スキーマ | — |
| CriticResultSchema | CriticResultSchema | ドメイン | CriticAgentの出力スキーマ。インラインSchema DSLで定義。フィールド: verdict（enum: pass/revise）、feedback | 評価結果スキーマ | — |

### アーキテクチャ・技術基盤

| 正式用語 | 英語表記 | カテゴリ | 定義 | 別名 | 禁止表現 |
|---------|---------|---------|------|------|---------|
| Async gem | Async gem | アーキテクチャ | Ruby の非同期I/Oライブラリ。Fiber scheduler と協調し、RubyLLMの Net::HTTP 通信をノンブロッキング化する。Parallel/Fan-Out パターンの並行実行基盤 | async | 「スレッド」（AsyncはFiberベースでありスレッドではない） |
| ERBテンプレート（プロンプト） | ERB Template (Prompt) | アーキテクチャ | `app/prompts/` ディレクトリに配置するAgent instructionsのテンプレートファイル。引数なしの `instructions` マクロで規約ベースのパスを自動参照する（例: `app/prompts/research_agent/instructions.txt.erb`） | プロンプトファイル | — |
| パラメータDSL | Parameter DSL | RubyLLM | Tool の `params` ブロック内で使用する型定義DSL。基本型（string, integer, boolean）、ネストオブジェクト（object）、配列（array）、Union型（any_of）をサポート。v1.9+ | — | — |
| エラー階層 | Error Hierarchy | RubyLLM | RubyLLMが提供する階層的なエラークラス群。`BadRequestError`, `UnauthorizedError`, `RateLimitError`, `ContextLengthExceededError`, `ServerError`, `ServiceUnavailableError`, `OverloadedError` 等を含む | エラークラス | — |
| 自動リトライ | Auto Retry | RubyLLM | ネットワークタイムアウト、429、500系エラーに対してRubyLLMが自動的にリトライする機能。`RubyLLM.configure` で `max_retries`, `retry_interval`, `retry_backoff_factor` を設定する。`ContextLengthExceededError` はリトライ対象外 | リトライ | — |
| 回復可能なエラー | Recoverable Error | RubyLLM | Tool内で `{ error: "メッセージ" }` を返すことでLLMに再試行の判断を委ねるエラーハンドリングパターン | ソフトエラー | — |
| インラインSchema DSL | Inline Schema DSL | RubyLLM | Agent クラス内の `schema` ブロックで直接フィールドを定義する方式。単一Agentでのみ使用するSchemaに適する | — | — |
| 外部Schemaクラス | External Schema Class | RubyLLM | `RubyLLM::Schema` を継承した独立クラスとしてSchemaを定義する方式。複数Agentでの共有に適する。ruby_llm-schema gemが基盤 | Schemaクラス | — |
| Gemini API | Gemini API | アーキテクチャ | Google AI Studio経由で提供されるLLM API。本プロジェクトではgemini-2.5-flashモデルを全Agent共通で使用する | Google AI | 「Vertex AI」（本プロジェクトはGoogle AI Studio経由のGemini APIを使用。Vertex AIは別の提供形態） |
| Action Cable | Action Cable | Rails | RailsのWebSocket統合フレームワーク。Turbo Streamsのリアルタイム配信基盤として使用される。メッセージの並行処理によりトークンの到着順序が保証されない点に注意 | — | — |
