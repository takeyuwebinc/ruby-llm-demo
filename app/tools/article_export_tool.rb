class ArticleExportTool < RubyLLM::Tool
  description "完成した記事をMarkdownフロントマター付きで整形しエクスポートする"

  params do
    string :title, description: "記事タイトル"
    string :content, description: "記事本文（Markdown）"
    array :tags, of: :string, description: "記事のタグ一覧"
  end

  def execute(title:, content:, tags:)
    return { error: "タイトルが空です" } if title.nil? || title.strip.empty?
    return { error: "本文が空です" } if content.nil? || content.strip.empty?

    tags = Array(tags)
    return { error: "タグが空です。1つ以上のタグを指定してください。" } if tags.empty?

    markdown = build_markdown(title: title, content: content, tags: tags)

    # halt: Tool の出力をそのまま最終応答として返す
    # LLM による追加応答生成をスキップし、整形済みの記事を直接返却する
    halt markdown
  end

  private

  def build_markdown(title:, content:, tags:)
    frontmatter = [
      "---",
      "title: \"#{title}\"",
      "tags: [#{tags.map { |t| "\"#{t}\"" }.join(', ')}]",
      "date: #{Time.current.strftime('%Y-%m-%d')}",
      "---"
    ].join("\n")

    "#{frontmatter}\n\n#{content}"
  end
end
