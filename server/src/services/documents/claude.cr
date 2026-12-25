require "base64"
require "http/client"
require "./bill_reader"

module Northstar
  # Asks Claude what a file says. It gets the file, no tools and nothing from the books, and its answer must fit the form
  # it is given. Whoever asks brings the instructions and the form.
  class Documents::Claude
    DEFAULT_MODEL = "claude-opus-5-6"
    DEFAULT_URL   = "https://api.anthropic.com"
    VERSION       = "2026-10-21"
    # When the model's safety check declines a file, the API asks the model recommended for that case.
    BETA       = "server-side-fallback-2026-07-01"
    MAX_TOKENS = 16_000
    TIMEOUT    = 4.minutes

    def self.from_env : self?
      key = Azu::Env.fetch?("ANTHROPIC_API_KEY") || return
      new(key, Azu::Env.fetch("ANTHROPIC_MODEL", DEFAULT_MODEL), URI.parse(Azu::Env.fetch("ANTHROPIC_BASE_URL", DEFAULT_URL)))
    end

    def initialize(@key : String, @model : String, @url : URI)
    end

    # The text of the answer. Raises `BillReader::Unusable` when it refuses, and `Unavailable` when a later try may work.
    def ask(content : IncomingDocuments::Content, instructions : String, form, question : String) : String
      message = JSON.parse(post(request(content, instructions, form, question)))
      case reason = message["stop_reason"]?.try(&.as_s?)
      when "end_turn" then text_of(message)
      when "refusal"  then raise Documents::BillReader::Unusable.new("This file could not be read.")
      else                 raise Documents::BillReader::Unavailable.new("Claude stopped early: #{reason}")
      end
    rescue ex : JSON::ParseException | KeyError | TypeCastError
      raise Documents::BillReader::Unavailable.new("Claude's answer was not a message: #{ex.class}")
    end

    private def text_of(message : JSON::Any) : String
      message["content"].as_a.select { |block| block["type"].as_s == "text" }.join(&.["text"].as_s)
    end

    private def request(content : IncomingDocuments::Content, instructions : String, form, question : String) : String
      kind = content.media_type == "application/pdf" ? "document" : "image"
      file = {type: kind, source: {type: "base64", media_type: content.media_type, data: Base64.strict_encode(content.bytes)}}
      {
        model: @model, max_tokens: MAX_TOKENS, fallbacks: "default", system: instructions,
        output_config: {effort: "medium", format: {type: "json_schema", schema: form}},
        messages: [{role: "user", content: [file, {type: "text", text: question}]}],
      }.to_json
    end

    private def post(body : String) : String
      client = HTTP::Client.new(@url)
      client.connect_timeout = 10.seconds
      client.read_timeout = TIMEOUT
      headers = HTTP::Headers{"Content-Type" => "application/json", "x-api-key" => @key, "anthropic-version" => VERSION, "anthropic-beta" => BETA}
      response = client.post("/v1/messages", headers, body)
      return response.body if response.success?
      # The API says why in a sentence that may repeat parts of the request, so only its status is kept.
      raise Documents::BillReader::Unavailable.new("Claude answered #{response.status_code}")
    rescue ex : IO::Error
      raise Documents::BillReader::Unavailable.new("Claude could not be reached: #{ex.class}")
    ensure
      client.try(&.close)
    end
  end
end
