import Foundation
import Testing
@testable import InfoKit

@Suite struct SignedOutTests {
  let page = URL(string: "https://info.obu.edu/info/p3/STUSCHED.php?P3PROG=STU_STUSCHED")

  @Test func redirectScriptMeansSignedOut() {
    let html = "<script type=\"text/javascript\">\n\twindow.open(\"/info/p3/index.php\", \"_top\");\n</script><script>(function(){})()</script>"
    #expect(InfoParser.isSignedOut(html, url: page))
  }
  @Test func publicCourseFrameMeansSignedOut() {
    #expect(InfoParser.isSignedOut("<html><title>Ouachita Baptist University</title></html>", url: URL(string: "https://info.obu.edu/info/p3/PublicIFrame.php?ProgName=CLASSSCHED.php")))
  }
  @Test(arguments: ["STUSCHED.php", "WS_STUHOURS.php", "P4LMENU.php", "USPSBOX.php", "CLASSSCHED.php"])
  func realPagesAreSignedIn(_ name: String) throws {
    let file = try #require(Bundle.module.url(forResource: name, withExtension: "html", subdirectory: "Fixtures"))
    #expect(!InfoParser.isSignedOut(try String(contentsOf: file, encoding: .utf8), url: page))
  }
}
