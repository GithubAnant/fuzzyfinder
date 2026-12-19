import Foundation

/// Pure Sparkle 2 appcast XML generator for deterministic unit testing and release automation.
public enum AppcastFormatter {
    public static func render(
        appTitle: String = "FuzzyFinder",
        shortVersion: String,
        buildVersion: String,
        dmgDownloadURL: String,
        edSignature: String,
        fileLengthBytes: Int,
        pubDateRFC2822: String,
        releaseNotesURL: String,
        minimumSystemVersion: String = "14.0"
    ) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
          <channel>
            <title>\(escapeXML(appTitle)) Updates</title>
            <link>https://github.com/akshat2474/fuzzyfinder</link>
            <description>Latest releases of \(escapeXML(appTitle)) for macOS.</description>
            <language>en</language>
            <item>
              <title>Version \(escapeXML(shortVersion))</title>
              <pubDate>\(escapeXML(pubDateRFC2822))</pubDate>
              <sparkle:version>\(escapeXML(buildVersion))</sparkle:version>
              <sparkle:shortVersionString>\(escapeXML(shortVersion))</sparkle:shortVersionString>
              <sparkle:minimumSystemVersion>\(escapeXML(minimumSystemVersion))</sparkle:minimumSystemVersion>
              <sparkle:releaseNotesLink>\(escapeXML(releaseNotesURL))</sparkle:releaseNotesLink>
              <enclosure
                url="\(escapeXML(dmgDownloadURL))"
                sparkle:edSignature="\(escapeXML(edSignature))"
                length="\(fileLengthBytes)"
                type="application/octet-stream" />
            </item>
          </channel>
        </rss>
        """
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
