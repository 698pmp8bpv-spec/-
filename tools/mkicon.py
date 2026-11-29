# Original icon: stacked books + bookmark. Generates every iOS 12 size.
import json, os, sys
from PIL import Image, ImageDraw
out = sys.argv[1]; S = 1024
img = Image.new("RGB", (S, S)); d = ImageDraw.Draw(img)
for y in range(S):
    t = y / S
    d.line([(0, y), (S, y)], fill=(int(28 + 20*t), int(52 + 30*t), int(110 + 40*t)))
books = [((190, 640, 834, 760), (240, 180, 60)), ((230, 520, 794, 640), (220, 90, 70)),
         ((170, 400, 854, 520), (80, 170, 120)), ((250, 280, 774, 400), (245, 240, 225))]
for (x0, y0, x1, y1), c in books:
    d.rounded_rectangle((x0, y0, x1, y1), radius=22, fill=c)
    d.rectangle((x0 + 30, y0 + 22, x1 - 30, y0 + 34), fill=(255, 255, 255))
d.polygon([(640, 280), (700, 280), (700, 450), (670, 420), (640, 450)], fill=(220, 60, 60))
d.rectangle((150, 770, 874, 800), fill=(245, 240, 225))
specs = [("iphone",20,2),("iphone",20,3),("iphone",29,2),("iphone",29,3),("iphone",40,2),("iphone",40,3),
 ("iphone",60,2),("iphone",60,3),("ipad",20,1),("ipad",20,2),("ipad",29,1),("ipad",29,2),("ipad",40,1),
 ("ipad",40,2),("ipad",76,1),("ipad",76,2),("ipad",83.5,2),("ios-marketing",1024,1)]
images = []
for idiom, size, scale in specs:
    px = int(round(size * scale)); name = f"icon-{px}.png"
    if not os.path.exists(os.path.join(out, name)):
        img.resize((px, px), Image.LANCZOS).save(os.path.join(out, name))
    s = f"{size:g}"
    images.append({"filename": name, "idiom": idiom, "scale": f"{scale}x", "size": f"{s}x{s}"})
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(os.path.join(out, "Contents.json"), "w"), indent=2)
