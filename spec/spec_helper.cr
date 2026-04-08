require "spec"
require "file_utils"
require "../src/selen/version"
require "../src/selen/protocol/message"

SELEN_TEST_DIR = Path.new(Dir.tempdir) / "selen-test-#{Process.pid}"

# Create the test directory immediately so helpers and integration tests
# can write files into it without needing with_test_dir.
FileUtils.mkdir_p(SELEN_TEST_DIR.to_s)

# Redirect all Selen data to the test directory
Selen.base_dir = SELEN_TEST_DIR

def with_test_dir(&)
  FileUtils.mkdir_p((SELEN_TEST_DIR / "gnupg").to_s, mode: 0o700)
  yield
ensure
  FileUtils.rm_rf(SELEN_TEST_DIR.to_s)
end

def create_test_message(nick : String = "alice", body : String = "hello") : Selen::Protocol::ChatMessage
  Selen::Protocol::ChatMessage.new(
    "ABCD1234ABCD1234ABCD1234ABCD1234ABCD1234",
    nick,
    6,
    Selen::Protocol::MessagePayload.new(body, ["ABCD1234ABCD1234ABCD1234ABCD1234ABCD1234"])
  )
end

at_exit do
  # Kill gpg-agent for the test homedir so it releases any file handles
  # and doesn't linger as a background process.
  Process.run(
    "gpgconf",
    ["--homedir", (SELEN_TEST_DIR / "gnupg").to_s, "--kill", "gpg-agent"],
    output: Process::Redirect::Close,
    error: Process::Redirect::Close
  ) rescue nil

  FileUtils.rm_rf(SELEN_TEST_DIR.to_s) if Dir.exists?(SELEN_TEST_DIR.to_s)
end
