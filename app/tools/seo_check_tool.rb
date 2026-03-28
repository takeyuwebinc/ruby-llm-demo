class SEOCheckTool < RubyLLM::Tool
  description "記事テキストとキーワードリストのSEOチェックを行う"

  params do
    string :text, description: "チェック対象の記事テキスト"
    # 配列パラメータの実証
    array :target_keywords, of: :string, description: "対象キーワードのリスト"
  end

  def execute(text:, target_keywords:)
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    target_keywords = Array(target_keywords)
    return { error: "target_keywords が空です。1つ以上のキーワードを指定してください。" } if target_keywords.empty?

    total_words = text.split(/\s+/).reject(&:empty?).count
    total_words = 1 if total_words.zero?

    # キーワード密度チェック
    keyword_density = target_keywords.map do |keyword|
      count = text.scan(/#{Regexp.escape(keyword)}/i).count
      density = (count.to_f / total_words * 100).round(2)
      {
        keyword: keyword,
        count: count,
        density_percent: density,
        status: keyword_density_status(density)
      }
    end

    # 見出し構造チェック
    headings = text.scan(/^(\#{1,6})\s+(.+)$/)
    heading_structure = {
      total_headings: headings.count,
      h1_count: headings.count { |level, _| level == "#" },
      h2_count: headings.count { |level, _| level == "##" },
      h3_count: headings.count { |level, _| level == "###" },
      has_proper_hierarchy: proper_hierarchy?(headings)
    }

    # 全体スコア
    density_score = keyword_density.sum { |kd| kd[:status] == "適切" ? 25 : 10 } / [keyword_density.count, 1].max
    structure_score = heading_structure[:has_proper_hierarchy] ? 100 : 50
    overall_score = ((density_score + structure_score) / 2.0).round

    {
      overall_score: [[overall_score, 0].max, 100].min,
      keyword_density: keyword_density,
      heading_structure: heading_structure,
      suggestions: generate_seo_suggestions(keyword_density, heading_structure)
    }
  end

  private

  def keyword_density_status(density)
    case density
    when 1.0..3.0 then "適切"
    when 0.1...1.0 then "不足"
    when 3.0..Float::INFINITY then "過剰"
    else "未使用"
    end
  end

  def proper_hierarchy?(headings)
    return false if headings.empty?

    levels = headings.map { |level, _| level.length }
    levels.count(1) <= 1 && levels.include?(2)
  end

  def generate_seo_suggestions(keyword_density, heading_structure)
    suggestions = []

    keyword_density.each do |kd|
      case kd[:status]
      when "不足"
        suggestions << "キーワード「#{kd[:keyword]}」の使用頻度を増やしてください（現在: #{kd[:density_percent]}%）"
      when "過剰"
        suggestions << "キーワード「#{kd[:keyword]}」の使用頻度を減らしてください（現在: #{kd[:density_percent]}%）"
      when "未使用"
        suggestions << "キーワード「#{kd[:keyword]}」が記事内に見つかりません"
      end
    end

    unless heading_structure[:has_proper_hierarchy]
      suggestions << "見出し構造を改善してください（h2, h3 の階層を適切に使用）"
    end

    suggestions
  end
end
