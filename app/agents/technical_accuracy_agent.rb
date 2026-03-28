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
