require "json"
require "file_utils"
require "../version"
require "../protocol/message"

module Selen
  module Server
    # Persists the room's message buffer to disk as a versioned JSON file.
    # Writes are atomic (tmp → rename). Corrupt or version-mismatched files
    # are silently ignored and an empty history is returned.
    module HistoryStore
      CURRENT_VERSION = 1

      def self.history_file : Path
        Selen.selen_dir / "history.json"
      end

      # Load persisted messages. Returns an empty array on any error.
      def self.load : Array(Protocol::ChatMessage)
        path = history_file.to_s
        return [] of Protocol::ChatMessage unless File.exists?(path)

        begin
          data = JSON.parse(File.read(path))

          version = data["version"]?.try(&.as_i) || 0
          unless version == CURRENT_VERSION
            STDERR.puts "selen-server: history version #{version} != #{CURRENT_VERSION}, skipping"
            return [] of Protocol::ChatMessage
          end

          msgs = data["messages"]?.try(&.as_a) || [] of JSON::Any
          msgs.compact_map do |m|
            Protocol::ChatMessage.from_json(m.to_json)
          rescue
            nil
          end
        rescue ex
          STDERR.puts "selen-server: could not load history: #{ex.message}"
          [] of Protocol::ChatMessage
        end
      end

      # Persist messages to disk atomically.
      def self.save(messages : Array(Protocol::ChatMessage)) : Nil
        path = history_file.to_s
        FileUtils.mkdir_p(File.dirname(path))
        tmp = "#{path}.tmp"
        envelope = {version: CURRENT_VERSION, messages: messages}
        File.write(tmp, envelope.to_json)
        File.rename(tmp, path)
      rescue ex
        STDERR.puts "selen-server: could not save history: #{ex.message}"
        File.delete("#{history_file}.tmp") rescue nil
      end

      # Delete the history file (called on /clear).
      def self.delete : Nil
        path = history_file.to_s
        File.delete(path) if File.exists?(path)
      rescue ex
        STDERR.puts "selen-server: could not delete history: #{ex.message}"
      end
    end
  end
end
