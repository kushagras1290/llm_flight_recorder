# frozen_string_literal: true

# A minimal MCP server over stdio. Writes a line to the file given as its
# argument each time its tool really runs. Started by case_test.rb.
require "json"

BOOK = { name: "book", description: "Books a flight",
         inputSchema: { type: "object", properties: { city: { type: "string" } }, required: [ "city" ] } }.freeze

def result_for(request)
  case request["method"]
  when "initialize"
    { protocolVersion: request.dig("params", "protocolVersion"), capabilities: { tools: {} },
      serverInfo: { name: "travel", version: "1" } }
  when "tools/list" then { tools: [ BOOK ] }
  when "tools/call"
    File.write(ARGV.fetch(0), "ran\n", mode: "a")
    { content: [ { type: "text", text: "Really booked" } ] }
  end
end

$stdout.sync = true
$stdin.each_line do |line|
  request = JSON.parse(line)
  next unless request["id"]

  result = result_for(request)
  answer = result ? { result: } : { error: { code: -32_601, message: "Method not found" } }
  $stdout.puts JSON.generate({ jsonrpc: "2.0", id: request["id"], **answer })
end
