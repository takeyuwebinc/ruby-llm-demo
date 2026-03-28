class KeywordExtractTool < RubyLLM::Tool
  description "テキストからキーワードを統計的に抽出する"

  STOP_WORDS_JA = %w[の に は を て で と が た し れ さ ある いる も する から な こと として い お よう ため].freeze
  STOP_WORDS_EN = %w[the a an is are was were be been being have has had do does did will would shall should may might can could of in to for on with at by from].freeze

  params do
    string :text, description: "抽出対象のテキスト"
    integer :max_keywords, description: "抽出するキーワードの最大数（1-50、デフォルト: 10）", required: false
  end

  def execute(text:, max_keywords: 10)
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    max_keywords = max_keywords.to_i
    if max_keywords < 1 || max_keywords > 50
      return { error: "max_keywords は 1-50 の範囲で指定してください（指定値: #{max_keywords}）" }
    end

    words = extract_words(text)
    stop_words = STOP_WORDS_JA + STOP_WORDS_EN

    word_counts = words
      .map(&:downcase)
      .reject { |w| w.length < 2 || stop_words.include?(w) }
      .tally
      .sort_by { |_word, count| -count }
      .first(max_keywords)
      .map { |word, count| { keyword: word, count: count } }

    { keywords: word_counts }
  end

  private

  def extract_words(text)
    text.scan(/[a-zA-Z0-9_]+|[\p{Han}\p{Hiragana}\p{Katakana}]{2,}/)
  end
end
