require "http/client"
require "json"
require "./provider"

module Northstar
  # Talks to one service and to nobody else: the host is fixed when it is made, and no redirect is followed. What it is
  # sent and what it answers may hold keys and names, so neither is ever put in a message or a log.
  class Connections::Client
    TIMEOUT = 15.seconds
    LARGEST = 8 * 1024 * 1024

    # `location` is where something that was made is.
    record Answer, status : Int32, body : JSON::Any, location : String? = nil do
      def ok? : Bool
        200 <= status < 300
      end

      # The first of a service's own names for what went wrong.
      def problem : String
        errors = body["errors"]?.try(&.as_a?) || body["details"]?.try(&.as_a?)
        first = errors.try(&.first?)
        (first.try { |error| error["code"]? || error["issue"]? } || body["name"]? || body["error"]?).try(&.as_s?) || "no reason"
      rescue TypeCastError
        "no reason"
      end
    end

    def initialize(@name : String, @url : URI)
    end

    # Raises `Silent` when asking again may help. Every other answer is for the caller to judge.
    def ask(method : String, path : String, headers : HTTP::Headers, body : String? = nil) : Answer
      client = HTTP::Client.new(@url)
      client.connect_timeout = client.read_timeout = client.write_timeout = TIMEOUT
      headers["Accept"] = "application/json"
      client.exec(method, path, headers, body) do |response|
        raise Provider::Busy.new("#{@name} has had enough requests for now", pause(response)) if response.status_code == 429
        raise Provider::Silent.new("#{@name} answered #{response.status_code}") if response.status_code >= 500
        Answer.new(response.status_code, read(response), response.headers["Location"]?)
      end
    rescue ex : IO::Error | OpenSSL::Error
      raise Provider::Silent.new("#{@name} could not be reached: #{ex.class}")
    ensure
      client.try(&.close)
    end

    private def pause(response : HTTP::Client::Response) : Time::Span?
      response.headers["Retry-After"]?.try(&.to_i?).try(&.clamp(1, 86_400).seconds)
    end

    private def read(response : HTTP::Client::Response) : JSON::Any
      text = IO::Memory.new
      # A 204 has no body at all.
      body = response.body_io? || return JSON::Any.new({} of String => JSON::Any)
      read = IO.copy(body, text, LARGEST + 1)
      raise Provider::Silent.new("#{@name} answered too much") if read > LARGEST
      text = text.to_s
      text.blank? ? JSON::Any.new({} of String => JSON::Any) : JSON.parse(text)
    rescue JSON::ParseException
      raise Provider::Silent.new("#{@name} answered #{response.status_code} without JSON")
    end
  end
end
