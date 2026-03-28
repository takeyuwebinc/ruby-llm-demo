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
