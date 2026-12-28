import Foundation; import CoreGraphics; import ImageIO
let a = CommandLine.arguments
let img = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath:a[1]) as CFURL,nil)!,0,nil)!
let w=img.width,h=img.height,N=w*h; let cs=CGColorSpaceCreateDeviceRGB()
var p=[UInt8](repeating:0,count:N*4)
CGContext(data:&p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:cs,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(img,in:CGRect(x:0,y:0,width:w,height:h))
// box blur (separable, radius r) of premultiplied channels -> smooth colour estimate
func blur(_ ch:[Float], _ r:Int) -> [Float] {
  var t=[Float](repeating:0,count:N), o=[Float](repeating:0,count:N)
  for y in 0..<h { var s:Float=0; let row=y*w
    for x in 0..<min(r,w) { s+=ch[row+x] }
    for x in 0..<w { if x+r<w {s+=ch[row+x+r]}; if x-r-1>=0 {s-=ch[row+x-r-1]}; t[row+x]=s/Float(2*r+1) } }
  for x in 0..<w { var s:Float=0
    for y in 0..<min(r,h) { s+=t[y*w+x] }
    for y in 0..<h { if y+r<h {s+=t[(y+r)*w+x]}; if y-r-1>=0 {s-=t[(y-r-1)*w+x]}; o[y*w+x]=s/Float(2*r+1) } }
  return o
}
var R=[Float](repeating:0,count:N),G=R,B=R,A=R,O=R
for i in 0..<N { R[i]=Float(p[i*4]);G[i]=Float(p[i*4+1]);B[i]=Float(p[i*4+2]);A[i]=Float(p[i*4+3]); O[i]=p[i*4+3]>=250 ? 1:0 }
let br=blur(R,6), bg=blur(G,6), bb=blur(B,6), ba=blur(A,6)
let near=blur(O,2)   // >0 close to the solid object
func ss(_ e0:Float,_ e1:Float,_ x:Float)->Float{ let t=max(0,min(1,(x-e0)/(e1-e0))); return t*t*(3-2*t) }
let lo=Float(a[3])!, hi=Float(a[4])!
for i in 0..<N {
  let al=p[i*4+3]; if al==0 || al>=250 { continue }
  if ba[i] < 0.5 { continue }
  // lightness of the light carried here, unpremultiplied from the blurred estimate
  let L=(0.3*br[i]+0.59*bg[i]+0.11*bb[i])/ba[i]*255
  var keep=ss(lo,hi,L)
  keep=max(keep, ss(0.1,0.45,near[i]))      // object edges stay
  let k=keep
  for c in 0..<4 { p[i*4+c]=UInt8(Float(p[i*4+c])*k+0.5) }
}
func save(_ path:String, _ bgv:Double?) {
  var q=p
  var im=CGContext(data:&q,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:cs,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
  if let g=bgv { let c2=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:cs,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c2.setFillColor(CGColor(red:g,green:g,blue:g,alpha:1)); c2.fill(CGRect(x:0,y:0,width:w,height:h)); c2.draw(im,in:CGRect(x:0,y:0,width:w,height:h)); im=c2.makeImage()! }
  let d=CGImageDestinationCreateWithURL(URL(fileURLWithPath:path) as CFURL,"public.png" as CFString,1,nil)!
  CGImageDestinationAddImage(d,im,nil); CGImageDestinationFinalize(d)
}
save(a[2]+"/icon-noshadow.png",nil); save(a[2]+"/ns_white.png",1.0); save(a[2]+"/ns_dark.png",0.15)
