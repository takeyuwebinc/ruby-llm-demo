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
