require "icat4json/version"
require "net/http"
require "openssl"
require "uri"
require "json"
require "timeout"
require "zlib"

module ICat4JSON
  class Error < StandardError; end
  class ConnectionError < Error; end
  class ParseError < Error; end

  class ICat4JSON
    attr_reader :json, :icat

    MAX_RESPONSE_SIZE = 1_048_576
    TOTAL_TIMEOUT = 30

    ICATData = Struct.new(:itemdata, :docTitle, :docTitleFix, :docLink, :docDate)
    ItemData = Struct.new(:item_title, :item_link, :item_date, :item_identifier)

    def initialize
      raw = fetch_feed
      @json = parse_json(raw)
      @icat = build_icat_data(@json)
    end

    private

    def fetch_feed
      # read_timeout は 1 回の読み取りごとの制限なので、少しずつ送られ続ける応答に備えて全体も制限する
      to_utf8(Timeout.timeout(TOTAL_TIMEOUT) { request_feed })
    rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
      Timeout::Error, Net::ProtocolError, Net::HTTPBadResponse, Zlib::Error => e
      raise ConnectionError, "HTTP request failed: #{e.class}: #{e.message}"
    end

    def request_feed
      uri = URI.parse(icat4json_url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = 10
      http.read_timeout = 10

      body = +""
      # 全体を読み込んでから比較すると（gzip 展開後の）巨大な応答がメモリに載るため、
      # 受信しながらサイズを確認して上限超過の時点で打ち切る
      http.request(Net::HTTP::Get.new(uri)) do |response|
        unless response.is_a?(Net::HTTPSuccess)
          raise ConnectionError, "HTTP request failed with status #{response.code}"
        end

        response.read_body do |chunk|
          body << chunk
          if body.bytesize > MAX_RESPONSE_SIZE
            raise Error, "Response too large: exceeds #{MAX_RESPONSE_SIZE} bytes"
          end
        end
      end
      body
    end

    def to_utf8(body)
      body.force_encoding(Encoding::UTF_8)
      raise ParseError, "Response is not valid UTF-8" unless body.valid_encoding?
      body
    end

    def parse_json(raw)
      JSON.parse(raw)
    rescue JSON::ParserError => e
      raise ParseError, "JSON parsing failed: #{e.message}"
    end

    def build_icat_data(json)
      raise ParseError, "Unexpected JSON structure: top level must be an object" unless json.is_a?(Hash)

      ICATData.new(
        itemdata: build_item_data(json["itemdata"]),
        docTitle: json["docTitle"],
        docTitleFix: json["docTitleFix"],
        docLink: json["docLink"],
        docDate: json["docDate"]
      )
    end

    def build_item_data(items)
      return [] if items.nil?
      raise ParseError, "Unexpected JSON structure: itemdata must be an array" unless items.is_a?(Array)

      items.map do |h|
        raise ParseError, "Unexpected JSON structure: itemdata elements must be objects" unless h.is_a?(Hash)

        ItemData.new(
          item_title: h["item_title"],
          item_link: h["item_link"],
          item_date: h["item_date"],
          item_identifier: h["item_identifier"]
        )
      end
    end

    # analize https://www.ipa.go.jp/security/announce/irss/icatw2.js
    def icat4json_url
      "https://isec-myjvn-feed1.ipa.go.jp/IPARssReader.php?#{Time.now.to_i}&tool=icatw"
    end
  end

  def self.new(*args, &block)
    ICat4JSON.new(*args, &block)
  end
end
