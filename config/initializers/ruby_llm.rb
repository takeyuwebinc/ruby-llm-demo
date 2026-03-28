RubyLLM.configure do |config|
  # Gemini API（Google AI Studio 経由）— 全 Agent 共通
  config.gemini_api_key = ENV.fetch("GEMINI_API_KEY", Rails.application.credentials.dig(:gemini_api_key))

  # リトライ設定
  config.max_retries = 3
  config.retry_interval = 1
  config.retry_backoff_factor = 2

  # Use the new association-based acts_as API (recommended)
  config.use_new_acts_as = true
end
