class ReadabilityAnalyzerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたは文章の可読性分析の専門家です。
    与えられた記事テキストの読みやすさを分析してください。

    ReadabilityScoreTool を使用してスコアを算出し、以下を報告してください:
    1. 可読性スコアの評価
    2. 文章の長さ・複雑さの分析
    3. 読みやすさ向上のための具体的な提案
  PROMPT

  tools ReadabilityScoreTool
end
