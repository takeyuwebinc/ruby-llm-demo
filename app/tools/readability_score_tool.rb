class ReadabilityScoreTool < RubyLLM::Tool
  description "テキストの可読性を数値スコアで算出する"

  params do
    string :text, description: "分析対象のテキスト"

    # ネストオブジェクトパラメータの実証
    object :options, description: "分析オプション", required: false do
      boolean :include_details, description: "詳細分析を含めるか（デフォルト: false）", required: false
    end
  end

  def execute(text:, options: {})
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    # 回復可能なエラー: テキストが短すぎる場合
    if text.length < 50
      return { error: "テキストが短すぎます（#{text.length}文字）。可読性分析には50文字以上が必要です。" }
    end

    include_details = options.is_a?(Hash) && options["include_details"] == true

    sentences = text.split(/[。．.！？!\?]+/).reject { |s| s.strip.empty? }
    paragraphs = text.split(/\n\n+/).reject { |p| p.strip.empty? }
    total_chars = text.length
    kanji_chars = text.scan(/\p{Han}/).count

    avg_sentence_length = sentences.empty? ? 0 : (total_chars.to_f / sentences.count).round(1)
    kanji_ratio = total_chars.zero? ? 0 : (kanji_chars.to_f / total_chars * 100).round(1)

    # スコア算出（各指標を0-100に正規化し加重平均）
    sentence_score = [100 - ((avg_sentence_length - 50).abs * 1.5).to_i, 0].max
    kanji_score = [100 - ((kanji_ratio - 25).abs * 3).to_i, 0].max
    paragraph_score = paragraphs.count >= 3 ? 100 : (paragraphs.count * 33)

    overall_score = ((sentence_score * 0.4) + (kanji_score * 0.3) + (paragraph_score * 0.3)).round

    result = {
      score: [[overall_score, 0].max, 100].min,
      level: readability_level(overall_score)
    }

    if include_details
      result[:details] = {
        avg_sentence_length: avg_sentence_length,
        kanji_ratio: kanji_ratio,
        sentence_count: sentences.count,
        paragraph_count: paragraphs.count,
        total_characters: total_chars,
        sentence_score: sentence_score,
        kanji_score: kanji_score,
        paragraph_score: paragraph_score
      }
    end

    result
  end

  private

  def readability_level(score)
    case score
    when 80..100 then "読みやすい"
    when 60..79 then "標準的"
    when 40..59 then "やや難しい"
    else "難しい"
    end
  end
end
