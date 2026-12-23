# frozen_string_literal: true

require "json"
require "fileutils"
require "time"

# The "database" of the example: orders and processed webhook events in a JSON file, behind a lock.
# Use your real database in production (a unique index on the event id does the same job).
class OrderStore
  def initialize(directory)
    FileUtils.mkdir_p(directory, mode: 0o700)
    @file = File.join(directory, "store.json")
    @lock = Mutex.new
  end

  # @return [Hash, nil] { "reference", "session_id", "status", "paid_at" }
  def find(reference)
    @lock.synchronize { read["orders"][reference] }
  end

  def save(reference, order)
    update { |data| data["orders"][reference] = order }
  end

  # Remembers an event id; false if it was already processed (a webhook can be delivered more than once).
  def mark_event_processed(event_id)
    update do |data|
      next false if data["events"].key?(event_id)

      data["events"][event_id] = Time.now.utc.iso8601
      true
    end
  end

  private

  def read
    data = File.exist?(@file) ? JSON.parse(File.read(@file)) : {}
    { "orders" => data["orders"] || {}, "events" => data["events"] || {} }
  rescue JSON::ParserError
    { "orders" => {}, "events" => {} }
  end

  def update
    @lock.synchronize do
      File.open(@file, File::RDWR | File::CREAT, 0o600) do |f|
        f.flock(File::LOCK_EX)
        raw = f.read
        data = raw.empty? ? {} : JSON.parse(raw)
        data = { "orders" => data["orders"] || {}, "events" => data["events"] || {} }
        result = yield data
        f.rewind
        f.truncate(0)
        f.write(JSON.pretty_generate(data))
        result
      end
    end
  end
end
