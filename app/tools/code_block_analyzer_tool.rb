class CodeBlockAnalyzerTool < RubyLLM::Tool
  description "Markdown内のコードブロックを抽出し構文チェックを行う"

  params do
    string :text, description: "分析対象のMarkdownテキスト"
  end

  BRACKET_PAIRS = { "(" => ")", "{" => "}", "[" => "]" }.freeze

  def execute(text:)
    return { error: "テキストが空です" } if text.nil? || text.strip.empty?

    # コードブロックの抽出（```lang\ncode\n``` 形式）
    code_blocks = text.scan(/```(\w*)\n(.*?)```/m)

    # 回復可能なエラー: コードブロックが存在しない場合
    if code_blocks.empty?
      return { error: "コードブロックが見つかりません。記事内にコードサンプルが含まれていない可能性があります。" }
    end

    results = code_blocks.each_with_index.map do |(language, code), index|
      analysis = {
        index: index + 1,
        language: language.empty? ? nil : language,
        has_language_spec: !language.empty?,
        line_count: code.split("\n").count,
        issues: []
      }

      unless analysis[:has_language_spec]
        analysis[:issues] << "言語が指定されていません。コードブロックに言語指定を追加してください。"
      end

      if code.strip.empty?
        analysis[:issues] << "コードブロックが空です。"
      else
        bracket_issues = check_bracket_balance(code)
        analysis[:issues].concat(bracket_issues)
      end

      analysis[:status] = analysis[:issues].empty? ? "OK" : "要確認"
      analysis
    end

    {
      total_blocks: code_blocks.count,
      blocks: results,
      summary: {
        with_language: results.count { |r| r[:has_language_spec] },
        without_language: results.count { |r| !r[:has_language_spec] },
        with_issues: results.count { |r| r[:status] == "要確認" }
      }
    }
  end

  private

  def check_bracket_balance(code)
    issues = []

    BRACKET_PAIRS.each do |open, close|
      open_count = code.count(open)
      close_count = code.count(close)

      if open_count != close_count
        issues << "括弧 #{open}#{close} の対応が不一致です（開: #{open_count}, 閉: #{close_count}）"
      end
    end

    issues
  end
end
