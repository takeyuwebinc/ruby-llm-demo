class CharacterCountTool < RubyLLM::Tool
  description "テキストの文字数・単語数・行数をカウントする"

  params do
    string :text, description: "カウント対象のテキスト"
  end

  def execute(text:)
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    {
      characters: text.length,
      words: text.split(/\s+/).reject(&:empty?).count,
      lines: text.split("\n").count
    }
  end
end
