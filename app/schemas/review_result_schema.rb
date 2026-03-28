# 3つのレビュアーAgent（Grammar, Structure, Technical）が共有する外部Schemaクラス。
# Schemaクラスの再利用性を実証する。
class ReviewResultSchema < RubyLLM::Schema
  integer :score, description: "0-100のスコア"
  array :issues, of: :string, description: "検出された問題点のリスト"
  string :suggestions, description: "改善提案"
end
