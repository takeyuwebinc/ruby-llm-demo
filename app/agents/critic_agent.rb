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
