require "async"

class ArticleWorkflow
  MAX_ROUNDS = 3

  # @param topic [String] ユーザーが入力したトピック
  # @param chat [Chat] Turbo Streams broadcast 用の Chat インスタンス
  # @return [String] 完成した記事テキスト
  def call(topic:, chat:)
    @chat = chat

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

  private

  attr_reader :chat

  # Step 1: Routing パターン
  def classify(topic)
    broadcast_progress("記事タイプを分類中...")

    result = ClassifierAgent.new.ask(topic).content
    # result => { "article_type" => "tutorial", "reasoning" => "..." }
    result
  end

  # Step 2: Sequential パターン（前段）
  def research_topic(topic, classification)
    broadcast_progress("リサーチ中...")

    article_type = classification.fetch("article_type")
    ResearchAgent.new.ask(
      "トピック: #{topic}\n記事タイプ: #{article_type}\n" \
      "このトピックについて記事執筆に必要な情報をリサーチしてください。"
    ).content
  end

  # Step 2: Sequential パターン（後段）— Tool Choice 制御の実証
  def write_draft(research, classification)
    broadcast_progress("記事を執筆中...")

    article_type = classification.fetch("article_type")

    # Tool Choice 制御の実証:
    # Agent DSL の tools マクロでは choice: オプションを指定しない。
    # ワークフロー側で RubyLLM.chat を直接使い、with_tools の choice: :required で
    # CharacterCountTool の呼び出しを強制する。
    RubyLLM.chat(model: "gemini-2.5-flash")
      .with_tools(CharacterCountTool, choice: :required)
      .ask(
        "あなたは技術ブログの執筆専門家です。\n\n" \
        "以下のリサーチ結果を元に#{article_type}形式の記事を執筆してください。" \
        "文字数を CharacterCountTool で確認してください。\n\n#{research}"
      ).content
  end

  # Step 3: Parallel パターン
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

  # Step 4: Fan-Out/Fan-In パターン
  def review_and_synthesize(draft)
    broadcast_progress("レビュー中...")

    # Fan-Out: 3つのレビュアーAgent を並行実行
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

  # Step 5: Evaluator-Optimizer パターン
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

  # Step 6: ArticleExportTool による最終整形（halt で直接返却）
  def export_article(article, classification)
    broadcast_progress("記事をエクスポート中...")

    article_type = classification.fetch("article_type")

    RubyLLM.chat(model: "gemini-2.5-flash")
      .with_tools(ArticleExportTool)
      .ask(
        "以下の記事を ArticleExportTool でエクスポートしてください。\n\n" \
        "記事タイプ: #{article_type}\n\n#{article}"
      ).content
  end

  def format_review(review)
    return review if review.is_a?(String)

    "スコア: #{review['score']}/100\n" \
    "問題点: #{review['issues']&.join(', ')}\n" \
    "改善提案: #{review['suggestions']}"
  end

  def broadcast_progress(message)
    Turbo::StreamsChannel.broadcast_replace_to(
      "chat_#{chat.id}",
      target: "workflow_progress",
      partial: "chats/progress",
      locals: { message: message }
    )
  end
end
