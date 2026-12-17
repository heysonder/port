// Splits the flat pictures that port.py and more.py draw into the layers of the finished icons.
//   python3 port.py flat; swift layers.swift flat .     (then scripts/icons.sh)
// Splits each pixel icon into layers for Icon Composer. Front group first. Parts behind reach a little way under the
// parts in front, so no gap shows at the edges.
import AppKit
struct Part { var name: String; var colors: [[Int]]; var rows: ClosedRange<Int>? = nil }
let icons: [(String, [[Part]])] = [
 ("A-glass", [[Part(name:"shine",colors:[[255,255,255],[236,84,120]])],[Part(name:"glass",colors:[[236,232,240]])],[Part(name:"wine",colors:[[196,30,74],[150,18,58]])]]),
 ("B-porthole", [[Part(name:"rivets",colors:[[150,100,36]]),Part(name:"ring",colors:[[226,168,72],[250,208,120]])],[Part(name:"foam",colors:[[255,255,255]])],[Part(name:"water",colors:[[40,132,226],[26,96,184]])],[Part(name:"sky",colors:[[150,214,250]])]]),
 ("H-pixel-port-porthole", [[Part(name:"rivets",colors:[[150,100,36]]),Part(name:"ring",colors:[[226,168,72],[250,208,120]])],[Part(name:"foam",colors:[[240,96,130]])],[Part(name:"wine",colors:[[196,30,74],[150,18,58]])],[Part(name:"dark",colors:[[52,26,40]])]]),
 ("C-anchor", [[Part(name:"bar",colors:[[70,214,196]],rows:374...465)],[Part(name:"anchor",colors:[[70,214,196]])]]),
 ("D-sailboat", [[Part(name:"sea",colors:[[64,156,240]])],[Part(name:"stripe",colors:[[250,110,124]]),Part(name:"hull",colors:[[232,64,84]])],[Part(name:"mast",colors:[[226,168,72]])],[Part(name:"sail",colors:[[246,244,250]])]]),
 ("I-eggplant", [[Part(name:"leaf",colors:[[88,190,96],[140,226,140]])],[Part(name:"shine",colors:[[188,134,246]])],[Part(name:"body",colors:[[140,72,214],[104,48,170]])]]),
 ("J-lighthouse", [[Part(name:"sea",colors:[[64,156,240]])],[Part(name:"bands",colors:[[232,64,84],[184,40,62]])],[Part(name:"light",colors:[[255,214,90]])],[Part(name:"tower",colors:[[246,244,250],[206,200,222]])]]),
 ("K-cannon", [[Part(name:"muzzle",colors:[[250,200,104]])],[Part(name:"barrel",colors:[[176,120,44],[252,214,130],[226,168,72]])],[Part(name:"balls",colors:[[126,134,154],[88,94,112],[196,202,218]])]]),
]
let source = CommandLine.arguments[1], out = CommandLine.arguments[2], S = 1024
for (name, groups) in icons {
  let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "\(source)/\(name).icon/Assets/art.png")))!
  var px = [Int](repeating: -1, count: S*S)      // packed colour, -1 is empty
  for y in 0..<S { for x in 0..<S { var v=[Int](repeating:0,count:5); rep.getPixel(&v,atX:x,y:y); if v[3]>127 { px[y*S+x]=v[0]<<16|v[1]<<8|v[2] } } }
  var front = [Bool](repeating: false, count: S*S), json: [[String: Any]] = []
  let dir = "\(out)/\(name).icon"; try? FileManager.default.removeItem(atPath: dir); try! FileManager.default.createDirectory(atPath: dir+"/Assets", withIntermediateDirectories: true)
  for group in groups {
    var layers: [[String: Any]] = []
    for part in group {
      let wanted = Set(part.colors.map { $0[0]<<16|$0[1]<<8|$0[2] })
      var l = [Int](repeating: -1, count: S*S), edge: [Int] = []
      for i in 0..<S*S where px[i] >= 0 && !front[i] && wanted.contains(px[i]) && (part.rows?.contains(i/S) ?? true) { l[i]=px[i]; edge.append(i) }
      let own = edge
      for _ in 0..<40 { var next:[Int]=[]; for i in edge { for j in [i-1,i+1,i-S,i+S] where j>=0 && j<S*S && l[j]<0 && front[j] { l[j]=l[i]; next.append(j) } }; edge=next }
      for i in own { front[i]=true }
      let r = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:S,pixelsHigh:S,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:S*4,bitsPerPixel:32)!
      let d = r.bitmapData!; for i in 0..<S*S { let c=l[i]; d[i*4]=c<0 ? 0:UInt8(c>>16&255); d[i*4+1]=c<0 ? 0:UInt8(c>>8&255); d[i*4+2]=c<0 ? 0:UInt8(c&255); d[i*4+3]=c<0 ? 0:255 }
      try! r.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(dir)/Assets/\(part.name).png"))
      layers.append(["glass":true,"image-name":part.name+".png","name":part.name])
    }
    json.append(["layers":layers,"shadow":["kind":"neutral","opacity":0.9],"specular":true,"translucency":["enabled":false,"value":0.5]])
  }
  let doc: [String: Any] = ["fill":["automatic-gradient":"extended-srgb:0.11000,0.11000,0.12500,1.00000"],"groups":json,"supported-platforms":["squares":["macOS"]]]
  try! JSONSerialization.data(withJSONObject:doc,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:dir+"/icon.json"))
}
