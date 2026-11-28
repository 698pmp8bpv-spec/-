# Generates an original "door" icon in every size iOS 12 needs.
import json, os, sys
from PIL import Image, ImageDraw
out = sys.argv[1]
S = 1024
img = Image.new("RGB", (S, S))
d = ImageDraw.Draw(img)
for y in range(S):                      # teal -> deep blue gradient
    t = y / S
    d.line([(0, y), (S, y)], fill=(int(18 + 10*t), int(150 - 70*t), int(150 - 10*t)))
# door frame + open door (original design)
d.rounded_rectangle((300, 200, 724, 840), radius=40, fill=(250, 244, 225))
d.rounded_rectangle((350, 250, 674, 840), radius=24, fill=(30, 70, 110))
d.polygon([(350, 250), (560, 300), (560, 880), (350, 840)], fill=(255, 196, 70))
d.ellipse((515, 560, 545, 590), fill=(30, 70, 110))
d.rectangle((240, 840, 784, 880), fill=(250, 244, 225))
img.save(os.path.join(out, "preview.png")) if False else None
specs = [  # (idiom, size, scale)
 ("iphone",20,2),("iphone",20,3),("iphone",29,2),("iphone",29,3),("iphone",40,2),("iphone",40,3),
 ("iphone",60,2),("iphone",60,3),
 ("ipad",20,1),("ipad",20,2),("ipad",29,1),("ipad",29,2),("ipad",40,1),("ipad",40,2),
 ("ipad",76,1),("ipad",76,2),("ipad",83.5,2),("ios-marketing",1024,1)]
images = []
for idiom, size, scale in specs:
    px = int(round(size * scale))
    name = f"icon-{px}.png"
    if not os.path.exists(os.path.join(out, name)):
        img.resize((px, px), Image.LANCZOS).save(os.path.join(out, name))
    s = f"{size:g}"
    images.append({"filename": name, "idiom": idiom, "scale": f"{scale}x", "size": f"{s}x{s}"})
json.dump({"images": images, "info": {"author": "xcode", "version": 1}},
          open(os.path.join(out, "Contents.json"), "w"), indent=2)
