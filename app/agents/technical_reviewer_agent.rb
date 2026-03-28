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
