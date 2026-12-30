import CoreGraphics
import Foundation
// Prints the id of the pid's largest on-screen normal window.
let pid = Int32(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
var best: (Int, Double)? = nil
for w in list where (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 {
  let b = w[kCGWindowBounds as String] as! NSDictionary
  let area = (b["Width"] as! NSNumber).doubleValue * (b["Height"] as! NSNumber).doubleValue
  if area > (best?.1 ?? 0) { best = ((w[kCGWindowNumber as String] as! NSNumber).intValue, area) }
}
if let b = best { print(b.0) }
