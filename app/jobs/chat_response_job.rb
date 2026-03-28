class ChatResponseJob < ApplicationJob
  def perform(chat_id, content)
    chat = Chat.find(chat_id)

    # ユーザーメッセージを作成
    chat.messages.create!(role: :user, content: content)

    # アシスタントメッセージを先に作成（空の状態）
    assistant_message = chat.messages.create!(role: :assistant, content: "")

    begin
      # ワークフロー実行
      workflow = ArticleWorkflow.new
      final_article = workflow.call(topic: content, chat: chat)

      if final_article
        # 完成記事をチャンク分割してストリーミング配信
        final_article.chars.each_slice(50) do |chunk|
          chunk_content = chunk.join
          assistant_message.update!(content: assistant_message.content + chunk_content)
          assistant_message.broadcast_append_chunk(chunk_content)
          sleep(0.02)
        end
      else
        # ワークフローがnilを返した場合（エラー発生時）
        error_msg = "ワークフローの実行中にエラーが発生しました。"
        assistant_message.update!(content: error_msg)
        assistant_message.broadcast_append_chunk(error_msg)
      end
    rescue StandardError => e
      error_msg = "エラーが発生しました: #{e.message}"
      assistant_message.update!(content: error_msg)
      assistant_message.broadcast_append_chunk(error_msg)
    end
  end
end
