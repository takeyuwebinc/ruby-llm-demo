class ClassifierAgent < RubyLLM::Agent
  # ActiveRecord 統合を有効化 — ユーザーとのチャット履歴を永続化
  chat_model Chat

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
