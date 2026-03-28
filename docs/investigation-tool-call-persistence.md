# ToolCall が永続化されない問題の調査報告書

**作成日**: 2026/03/28
**ステータス**: Final

## 概要

### 調査の背景

ruby-llm-demo プロジェクトでは、`ArticleWorkflow` 内の複数の Agent がツール（`KeywordExtractTool`、`SEOCheckTool`、`ReadabilityScoreTool` 等）を呼び出している。DB には `tool_calls` テーブルが存在し、`ToolCall` モデルに `acts_as_tool_call` が設定されているにもかかわらず、ワークフロー実行後に `tool_calls` テーブルにレコードが作成されない。

### 調査の目的

1. ToolCall が永続化されない根本原因を特定する
2. RubyLLM gem (v1.14.0) の永続化メカニズムを明らかにする
3. gem の設計に沿った修正アプローチを比較評価し、推奨案を提示する

### 調査範囲

- **対象**: ruby_llm gem v1.14.0 の ActiveRecord 統合コード、本プロジェクトの Agent・ワークフロー実装
- **対象外**: RubyLLM 以外の LLM フレームワークとの比較、ToolCall の UI 表示、パフォーマンス測定

## 調査内容

### 調査対象

- ruby_llm gem v1.14.0 のソースコード（永続化関連）
- 本プロジェクトの Agent 定義（11ファイル）、ワークフロー実装、モデル定義
- RubyLLM 公式ドキュメント（[Agents](https://rubyllm.com/agents/)、[Rails Integration](https://rubyllm.com/rails/)、[Agentic Workflows](https://rubyllm.com/agentic-workflows/)）

### 調査方法

1. gem ソースコードのコールチェーン解析（永続化パスと非永続化パスの分岐点特定）
2. プロジェクトコードと gem API の突き合わせ
3. 公式ドキュメントおよびジェネレータテンプレートの確認

## 調査結果

### 1. 永続化メカニズムの構造

RubyLLM の ToolCall 永続化は、以下のコールチェーンで実現される（[chat_methods.rb](https://github.com/crmne/ruby_llm/blob/main/lib/ruby_llm/active_record/chat_methods.rb)）:

```
ActiveRecord Chat#to_llm()        ← 起点
  → setup_persistence_callbacks()
    → on_new_message  { persist_new_message }
    → on_end_message  { persist_message_completion(msg) }
      → persist_tool_calls(msg.tool_calls)  ← ToolCall の DB 書き込み
        → message.tool_calls_association.create!(**attributes)
```

`setup_persistence_callbacks` は `to_llm()` メソッド内でのみ呼ばれる（chat_methods.rb:93）。`to_llm()` は ActiveRecord の Chat レコードにのみ存在するメソッドであり、インメモリの `RubyLLM::Chat` オブジェクトには存在しない。

### 2. 非永続化パスとの分岐

| 呼び出し | Chat オブジェクトの型 | `to_llm()` | 永続化コールバック | ToolCall 永続化 |
|---|---|---|---|---|
| `Agent.new.ask(...)` | `RubyLLM::Chat`（インメモリ） | 呼ばれない | 未登録 | されない |
| `Agent.create!.ask(...)` | ActiveRecord `Chat` | 呼ばれる | 登録される | される |
| `Agent.new(chat: ar_record).ask(...)` | ActiveRecord `Chat` | 呼ばれる | 登録される | される |
| `RubyLLM.chat(...).ask(...)` | `RubyLLM::Chat`（インメモリ） | 呼ばれない | 未登録 | されない |
| `Chat.create!.with_tools(...).ask(...)` | ActiveRecord `Chat` | 呼ばれる | 登録される | される |

分岐点は `agent.rb:353` の `@chat = chat || RubyLLM.chat(...)` である。`Agent.new` に `chat:` パラメータを渡さない場合、`RubyLLM.chat(...)` でインメモリ Chat が生成され、永続化パスに入らない。

`Agent.create!` は内部で `resolved_chat_model.create!(...)` を呼び（agent.rb:159）、ActiveRecord Chat レコードを生成する。その後の `apply_configuration` → `llm_chat_for` → `to_llm()` で永続化コールバックが登録される。

### 3. プロジェクトの現状

全 Agent がワークフロー内で `.new.ask(...)` で呼ばれており、永続化パスに入っていない。

| Agent | ツール | `chat_model` 設定 | ワークフローでの呼び出し | 永続化 |
|---|---|---|---|---|
| ClassifierAgent | なし | `Chat`（設定済み） | `.new.ask(...)` | されない |
| ResearchAgent | KeywordExtractTool | なし | `.new.ask(...)` | されない |
| WriterAgent | CharacterCountTool | なし | `.new.ask(...)` | されない |
| SEOAnalyzerAgent | KeywordExtractTool, SEOCheckTool | なし | `.new.ask(...)` | されない |
| ReadabilityAnalyzerAgent | ReadabilityScoreTool | なし | `.new.ask(...)` | されない |
| TechnicalAccuracyAgent | CodeBlockAnalyzerTool | なし | `.new.ask(...)` | されない |
| GrammarReviewerAgent | なし | なし | `.new.ask(...)` | — |
| StructureReviewerAgent | なし | なし | `.new.ask(...)` | — |
| TechnicalReviewerAgent | なし | なし | `.new.ask(...)` | — |
| SynthesizerAgent | なし | なし | `.new.ask(...)` | — |
| CriticAgent | なし | なし | `.new.ask(...)` | — |

加えて、ワークフロー内の直接呼び出し 2 箇所も非永続化パス:

- `article_workflow.rb:79`: `RubyLLM.chat(model: "gemini-2.5-flash").with_tools(CharacterCountTool, choice: :required).ask(...)`
- `article_workflow.rb:203`: `RubyLLM.chat(model: "gemini-2.5-flash").with_tools(ArticleExportTool).ask(...)`

`ClassifierAgent` は `chat_model Chat` が設定されているが、`.new.ask(...)` で呼ばれるため `chat_model` は無視される（`create!` / `find` でのみ使用される）。この設定と実際の使い方の不一致は、修正時に合わせて解消すべきである（不要なら `chat_model` 宣言を削除、必要なら呼び出し方を `create!` に変更）。

### 4. RubyLLM 公式ドキュメントの記載状況

| ドキュメント | 永続化に関する記載 |
|---|---|
| [Agents](https://rubyllm.com/agents/) | `chat_model` / `create!` / `find` の使い方を記載。ToolCall 永続化への直接の言及なし |
| [Rails Integration](https://rubyllm.com/rails/) | 「tool calls and their results are saved as messages」と明記 |
| [Agentic Workflows](https://rubyllm.com/agentic-workflows/) | 永続化に関する記載なし。全例がインメモリパターン |
| ジェネレータテンプレート（agent.rb.tt） | `chat_model Chat` がデフォルト生成。コメントに「Remove this line to skip persistence」 |

ワークフロー内で persistent Agent を使うパターンは公式には文書化されていない。

### 5. gem が提供する修正用 API

gem のコード上、以下の 3 パターンで ToolCall 永続化が可能:

**パターン 1: `chat_model` + `Agent.create!`**

Agent クラスに `chat_model Chat` を宣言し、`Agent.create!` で ActiveRecord Chat レコードを生成する。ジェネレータテンプレートのデフォルトパターン。

**パターン 2: `Agent.new(chat: ar_record)`**

Agent クラスの変更なしに、ワークフロー側で `Chat.create!` した AR レコードを渡す。`agent.rb:353` の `@chat = chat || ...` で AR レコードが使われ、`apply_configuration` → `to_llm()` で永続化コールバックが登録される。公式ドキュメントに記載はないが、コード上はサポートされている。

**パターン 3: `Chat.create!.with_tools(...).ask(...)`**

Agent を経由しない直接呼び出し向け。`RubyLLM.chat(...)` を `Chat.create!(...)` に置き換える。

## 分析・考察

### 修正アプローチの比較

3 つのアプローチを評価した。

#### アプローチ A: `chat_model Chat` + `Agent.create!`（パターン 1 + 3 の組み合わせ）

ツール使用 Agent に `chat_model Chat` を追加し、ワークフローで `.create!.ask(...)` を使う。直接呼び出し箇所は `Chat.create!` に置き換える。

#### アプローチ B: `Agent.new(chat: Chat.create!(...))` + `Chat.create!`（パターン 2 + 3 の組み合わせ）

Agent 定義は変更せず、ワークフロー側で AR Chat レコードを生成して渡す。

#### アプローチ C: `Chat.create!.with_tools(...)` のみ（パターン 3 単体）

Agent 経由のツール呼び出しをカバーできないため、単体では不十分。

| 評価項目 | A (`chat_model` + `create!`) | B (`new(chat:)` + `create!`) |
|---|---|---|
| gem 設計との整合性 | 高い（ジェネレータデフォルト） | 中（コード上サポート、ドキュメント記載なし） |
| Agent 定義の変更 | 必要（6 ファイル） | 不要 |
| ワークフローの変更 | 必要（呼び出し方変更） | 必要（Chat.create! を渡す） |
| Agent の再利用性 | `chat_model` 宣言により永続化が Agent に固定される | ワークフロー側で制御可能 |
| テスト時の挙動 | `Agent.new` でインメモリ動作可能（`chat_model` は無視される） | `Agent.new` でインメモリ動作可能 |
| 永続化対象の可読性 | Agent 定義の `chat_model` 宣言で一目で判別可能 | ワークフローの各メソッドに `Chat.create!` が分散し、把握しにくい |
| `parent_chat_id` の設定 | `create!` のキーワード引数で渡す | ワークフロー側で `Chat.create!` 時に設定 |

### `parent_chat_id` の必要性

いずれのアプローチでも、サブチャットとメインチャットの紐付けにはマイグレーションによる `parent_chat_id` カラム追加が必要になる。gem にはこの機能がない。これがないと「特定のワークフロー実行に関連する ToolCall 一覧」を取得できない。

### ツールなし Agent の扱い

ツールを使わない Agent（GrammarReviewerAgent、StructureReviewerAgent、TechnicalReviewerAgent、SynthesizerAgent、CriticAgent の 5 件）は、永続化する実益が低い。中間出力であり最終記事に反映されるが、個別に保存する価値は限定的。ClassifierAgent はツールなしだが `chat_model Chat` が設定済みのため別途整理が必要（前述）。永続化対象はツール使用 Agent（6 件）と直接呼び出し（2 箇所）に絞るのが妥当。

### リスクと制約

1. **DB レコード増加**: ワークフロー 1 回あたり最大 8 件の Chat レコード（ツール使用 Agent 6 件 + 直接呼び出し 2 箇所）+ 関連 Message/ToolCall が生成される。実害は低いが、長期運用時にはクリーンアップの検討が必要
2. **`Agent.new(chat:)` パターンの非公式性**（アプローチ B のみ）: gem のメジャーバージョンアップで `Agent.new` の初期化ロジックが変更されるリスクがある。v1.14.0 時点では `@chat = chat || ...` のパターンでコード上サポートされているが、公開 API として意図されているかは gem 作者の明示的な言及がなく不明
3. **`parent_chat_id` の管理責務**: gem が提供する機能ではないため、ワークフロー側で一貫して設定する規律が必要
4. **Chat lifecycle 管理の分散**（アプローチ B のみ）: `Chat.create!` がワークフローの各メソッドに分散するため、永続化の有無がコードを読むだけでは把握しにくくなる。アプローチ A では Agent 定義の `chat_model` 宣言から永続化対象を一目で判別できる

## 結論・推奨事項

### 結論

ToolCall が永続化されない原因は、ワークフロー内の全 Agent が `Agent.new.ask(...)` でインメモリ Chat を使用しており、`acts_as_chat` の永続化コールバック（`setup_persistence_callbacks`）が一切呼ばれないことにある。修正には Agent の呼び出し方を変更し、ActiveRecord Chat レコードを経由させる必要がある。

### 推奨事項

1. **アプローチ B（`Agent.new(chat:)` + `Chat.create!`）を採用する**
   - 理由: Agent 定義の変更が不要であり、変更箇所がワークフロー 1 ファイルに集約される。アプローチ A は Agent 6 ファイルの変更が必要
   - トレードオフ: 永続化対象の判別がワークフローを読まないとわからない点、および公式ドキュメント未記載のパターンである点はリスクとして認識する（「リスクと制約」セクション参照）
   - 対象: ツール使用 Agent 6 件 + 直接呼び出し 2 箇所

2. **`parent_chat_id` カラムを `chats` テーブルに追加する**
   - 理由: サブチャットからメインチャットへのトレーサビリティ確保。これがないと ToolCall を永続化しても、どのユーザーリクエストに紐づくか追跡できない

3. **ツールなし Agent は現行の `Agent.new.ask(...)` を維持する**
   - 理由: 中間出力の保存は実益が低く、不要な DB レコード増加を避ける

### 予防策

今後同様の問題を防ぐために:

1. **統合テストの追加**: ワークフロー実行後に `ToolCall.count` が増加することを検証するテストを作成する。永続化の退行を CI で検出できるようにする
2. **Agent 定義のレビュー観点**: ツールを宣言した Agent が `chat_model` なしで `.new.ask(...)` されている場合、ToolCall が永続化されない。新規 Agent 追加時にこの点を確認する

### 次のアクション

- [ ] マイグレーション作成: `chats` テーブルに `parent_chat_id` (self-referential FK) を追加
- [ ] `Chat` モデルに `parent_chat` / `sub_chats` アソシエーションを追加
- [ ] `ArticleWorkflow` のツール使用 Agent 呼び出し（6 箇所）を `Agent.new(chat: Chat.create!(...))` に変更
- [ ] `ArticleWorkflow` の `RubyLLM.chat(...)` 直接呼び出し 2 箇所を `Chat.create!.with_tools(...)` に変更
- [ ] 動作確認: ワークフロー実行後に `tool_calls` テーブルにレコードが作成されることを検証
- [ ] 統合テスト追加: ToolCall 永続化の退行検知テストを作成
- [ ] `ClassifierAgent` の `chat_model Chat` 宣言を整理（不要なら削除）

## 参考資料

- [RubyLLM - Agents](https://rubyllm.com/agents/) — Agent の `chat_model`、`create!`、`find` の使い方
- [RubyLLM - Rails Integration](https://rubyllm.com/rails/) — `acts_as_*` の永続化メカニズムと ToolCall の自動保存
- [RubyLLM - Agentic Workflows](https://rubyllm.com/agentic-workflows/) — ワークフローパターン（永続化の記載なし）
- [ruby_llm gem v1.14.0 ソースコード](https://github.com/crmne/ruby_llm) — `agent.rb`、`chat_methods.rb`、`chat.rb`

## 付録

### 再現手順

ToolCall が永続化されないことを確認するための手順:

```ruby
# rails console で実行

# 1. 現在の ToolCall 件数を記録
before_count = ToolCall.count

# 2. ワークフローを実行（ツール使用 Agent が動作する）
chat = Chat.create!
workflow = ArticleWorkflow.new
workflow.call(topic: "Rubyのメモリ管理", chat: chat)

# 3. ToolCall 件数が変化しないことを確認（= 永続化されていない）
after_count = ToolCall.count
puts "ToolCall count: #{before_count} → #{after_count}"
# 期待結果（修正前）: 件数が変化しない
# 期待結果（修正後）: 件数が増加する
```

### 永続化コールバックのコードパス詳細

```
# 永続化パス（ActiveRecord Chat 経由）
Agent.new(chat: Chat.create!(...))
  → agent.rb:353  @chat = chat  (AR レコードが設定される)
  → agent.rb:354  apply_configuration(@chat, ...)
    → agent.rb:166  llm_chat = llm_chat_for(@chat)
      → agent.rb:233  @chat.respond_to?(:to_llm) → true
      → chat_methods.rb:78-94  to_llm()
        → chat_methods.rb:93  setup_persistence_callbacks()
          → chat_methods.rb:261  @chat.on_new_message { persist_new_message }
          → chat_methods.rb:262  @chat.on_end_message { |msg| persist_message_completion(msg) }

# ask 実行時
ar_record.ask("question")  (ChatMethods#ask)
  → chat_methods.rb:216  add_message(role: :user, ...)  → DB に user メッセージ作成
  → chat_methods.rb:217  complete()
    → chat.rb:153  @on[:new_message].call  → persist_new_message (空の assistant メッセージ作成)
    → chat.rb:163  add_message(response)
    → chat.rb:164  @on[:end_message].call(response)  → persist_message_completion
      → chat_methods.rb:362  persist_tool_calls(msg.tool_calls)  → DB に ToolCall 作成

# 非永続化パス（インメモリ Chat）
Agent.new  (chat: パラメータなし)
  → agent.rb:353  @chat = RubyLLM.chat(...)  (インメモリ Chat)
  → apply_configuration(@chat, ...)
    → llm_chat_for(@chat)
      → @chat.respond_to?(:to_llm) → false
      → インメモリ Chat がそのまま返される
      → setup_persistence_callbacks() は呼ばれない
```
