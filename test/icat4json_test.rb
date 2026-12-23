require "test_helper"

class ICat4JSONTest < Minitest::Test
  FIXTURE_PATH = File.join(__dir__, "fixtures", "icat_response.json")

  def setup
    @fixture = File.read(FIXTURE_PATH, encoding: "UTF-8")
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: @fixture, headers: {"Content-Type" => "application/json"})
  end

  def test_json_is_parsed
    data = ICat4JSON.new
    assert_instance_of Hash, data.json
    assert_equal "脆弱性対策情報", data.json["docTitle"]
  end

  def test_icat_struct_fields
    data = ICat4JSON.new
    icat = data.icat
    assert_instance_of ICat4JSON::ICat4JSON::ICATData, icat
    assert_equal "脆弱性対策情報", icat.docTitle
    assert_equal "脆弱性対策情報（固定）", icat.docTitleFix
    assert_equal "https://www.ipa.go.jp/security/vuln/icat.html", icat.docLink
    assert_equal "2024-01-15", icat.docDate
  end

  def test_itemdata_is_array
    data = ICat4JSON.new
    assert_instance_of Array, data.icat.itemdata
    assert_equal 2, data.icat.itemdata.length
  end

  def test_itemdata_fields
    data = ICat4JSON.new
    item = data.icat.itemdata.first
    assert_instance_of ICat4JSON::ICat4JSON::ItemData, item
    assert_equal "テスト脆弱性情報1", item.item_title
    assert_equal "https://jvndb.jvn.jp/ja/contents/2024/JVNDB-2024-000001.html", item.item_link
    assert_equal "2024-01-15", item.item_date
    assert_equal "JVNDB-2024-000001", item.item_identifier
  end

  def test_connection_error_on_network_failure
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_raise(SocketError.new("getaddrinfo: Name or service not known"))

    assert_raises(ICat4JSON::ConnectionError) { ICat4JSON.new }
  end

  def test_connection_error_on_timeout
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_raise(Net::OpenTimeout.new("execution expired"))

    assert_raises(ICat4JSON::ConnectionError) { ICat4JSON.new }
  end

  def test_connection_error_on_http_error_status
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 500, body: "Internal Server Error")

    assert_raises(ICat4JSON::ConnectionError) { ICat4JSON.new }
  end

  def test_parse_error_on_invalid_json
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: "not json", headers: {"Content-Type" => "text/plain"})

    assert_raises(ICat4JSON::ParseError) { ICat4JSON.new }
  end

  def test_error_on_oversized_response
    large_body = "x" * (1_048_576 + 1)
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: large_body)

    assert_raises(ICat4JSON::Error) { ICat4JSON.new }
  end

  def test_empty_itemdata
    json = JSON.parse(@fixture)
    json["itemdata"] = []
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: JSON.generate(json))

    data = ICat4JSON.new
    assert_equal [], data.icat.itemdata
  end

  def test_nil_itemdata
    json = JSON.parse(@fixture)
    json.delete("itemdata")
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: JSON.generate(json))

    data = ICat4JSON.new
    assert_equal [], data.icat.itemdata
  end

  def test_uses_https
    ICat4JSON.new
    assert_requested(:get, /https:\/\/isec-myjvn-feed1\.ipa\.go\.jp/)
  end

  def test_response_at_size_limit_is_accepted
    json = JSON.generate({"docTitle" => "t", "itemdata" => []})
    body = json + (" " * (ICat4JSON::ICat4JSON::MAX_RESPONSE_SIZE - json.bytesize))
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: body)

    assert_equal "t", ICat4JSON.new.icat.docTitle
  end

  [
    OpenSSL::SSL::SSLError.new("certificate verify failed"),
    Errno::ECONNREFUSED.new,
    Errno::ECONNRESET.new,
    Errno::EHOSTUNREACH.new,
    EOFError.new("end of file reached"),
    Net::ReadTimeout.new("read timeout")
  ].each do |error|
    define_method("test_connection_error_on_#{error.class.name.gsub("::", "_").downcase}") do
      stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/).to_raise(error)

      assert_raises(ICat4JSON::ConnectionError) { ICat4JSON.new }
    end
  end

  def test_binary_utf8_body_is_parsed
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: @fixture.b)

    assert_equal "脆弱性対策情報", ICat4JSON.new.icat.docTitle
  end

  def test_parse_error_on_invalid_utf8
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: "{\"docTitle\":\"\xFF\xFE\"}".b)

    assert_raises(ICat4JSON::ParseError) { ICat4JSON.new }
  end

  def test_parse_error_on_non_object_top_level
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: "[1, 2, 3]")

    assert_raises(ICat4JSON::ParseError) { ICat4JSON.new }
  end

  def test_parse_error_on_non_array_itemdata
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: JSON.generate({"itemdata" => "oops"}))

    assert_raises(ICat4JSON::ParseError) { ICat4JSON.new }
  end

  def test_parse_error_on_non_object_item
    stub_request(:get, /isec-myjvn-feed1\.ipa\.go\.jp/)
      .to_return(status: 200, body: JSON.generate({"itemdata" => ["oops"]}))

    assert_raises(ICat4JSON::ParseError) { ICat4JSON.new }
  end

  # gzip の展開と受信速度は WebMock のスタブでは再現できないため、実サーバーで確認する
  def test_connection_error_on_broken_gzip
    body = "not gzip"
    response = "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

    with_server(->(socket) { socket.write(response) }) do |client|
      error = assert_raises(ICat4JSON::ConnectionError) { client.new }
      assert_kind_of Zlib::Error, error.cause
    end
  end

  def test_connection_error_when_body_exceeds_total_timeout
    assert_total_timeout("HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\n")
  end

  def test_connection_error_when_headers_exceed_total_timeout
    assert_total_timeout("HTTP/1.1 200 OK\r\nX-Slow: ")
  end

  def test_gemspec_requires_mfa
    spec = Gem::Specification.load(File.expand_path("../icat4json.gemspec", __dir__))
    assert_equal "true", spec.metadata["rubygems_mfa_required"]
  end

  private

  # 少しずつ送り続ける（read_timeout には掛からない）応答が全体の制限時間で打ち切られること
  def assert_total_timeout(prefix)
    drip = lambda do |socket|
      socket.write(prefix)
      100.times do
        socket.write("x")
        sleep 0.05
      end
    end

    with_server(drip) do |client|
      with_total_timeout(0.3) do
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        error = assert_raises(ICat4JSON::ConnectionError) { client.new }
        assert_kind_of Timeout::Error, error.cause
        assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 3
      end
    end
  end

  def with_total_timeout(seconds)
    klass = ICat4JSON::ICat4JSON
    original = klass.send(:remove_const, :TOTAL_TIMEOUT)
    klass.const_set(:TOTAL_TIMEOUT, seconds)
    yield
  ensure
    klass.send(:remove_const, :TOTAL_TIMEOUT)
    klass.const_set(:TOTAL_TIMEOUT, original)
  end

  def with_server(handler)
    WebMock.disable!
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      loop do
        socket = server.accept
        begin
          nil until socket.gets == "\r\n"
          handler.call(socket)
        rescue SystemCallError, IOError
          # クライアントが先に切断した場合
        ensure
          socket.close
        end
      end
    end
    url = "http://127.0.0.1:#{server.addr[1]}/"
    yield Class.new(ICat4JSON::ICat4JSON) { define_method(:icat4json_url) { url } }
  ensure
    thread&.kill
    thread&.join
    server&.close
    WebMock.enable!
  end
end
