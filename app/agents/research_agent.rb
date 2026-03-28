class ResearchAgent < RubyLLM::Agent
  model "gemini-2.5-flash"

  # 引数なし → app/prompts/research_agent/instructions.txt.erb を自動参照
  instructions

  tools KeywordExtractTool
end
