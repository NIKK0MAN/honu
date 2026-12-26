import Foundation

/// Whether iOS trusts a film's server. mpv can't ask iOS itself, and by
/// default takes any certificate: whoever posed as the server would read the
/// sign-in key.
final class ServerCheck: NSObject, URLSessionDelegate {
  private var trusted: [SecCertificate] = []

  /// The certificates iOS approved for [url]'s server, in a file for mpv to
  /// hold it to; nil if there's no server there that iOS trusts.
  static func run(_ url: String, _ reply: @escaping (URL?) -> Void) {
    guard var server = URLComponents(string: url) else { return reply(nil) }
    (server.path, server.query, server.fragment) = ("/", nil, nil)
    guard let root = server.url else { return reply(nil) }
    let check = ServerCheck()
    let session = URLSession(configuration: .ephemeral, delegate: check, delegateQueue: nil)
    var request = URLRequest(url: root, timeoutInterval: 15)
    request.httpMethod = "HEAD"
    session.dataTask(with: request) { _, response, _ in
      guard response != nil, !check.trusted.isEmpty else { return reply(nil) }
      let text = check.trusted.map {
        let data = SecCertificateCopyData($0) as Data
        return "-----BEGIN CERTIFICATE-----\n"
          + data.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
          + "\n-----END CERTIFICATE-----\n"
      }.joined()
      let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(UUID().uuidString).pem")
      do {
        try text.write(to: file, atomically: true, encoding: .utf8)
        reply(file)
      } catch { reply(nil) }
    }.resume()
    session.finishTasksAndInvalidate()
  }

  func urlSession(
    _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    if let trust = challenge.protectionSpace.serverTrust, SecTrustEvaluateWithError(trust, nil) {
      trusted += SecTrustCopyCertificateChain(trust) as? [SecCertificate] ?? []
    }
    completionHandler(.performDefaultHandling, nil)
  }
}
