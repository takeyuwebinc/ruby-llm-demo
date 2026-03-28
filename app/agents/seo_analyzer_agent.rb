class SEOAnalyzerAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  instructions <<~PROMPT
    あなたはSEO分析の専門家です。
    与えられた記事テキストを分析し、SEO観点での評価と改善提案を行ってください。

    まず KeywordExtractTool でキーワードを抽出し、次に SeoCheckTool で定量的な分析を行い、
    結果に基づいて以下を報告してください:
    1. キーワード密度の評価
    2. 見出し構造の適切さ
    3. 改善すべき点の具体的な提案
  PROMPT

  tools KeywordExtractTool, SeoCheckTool
end
