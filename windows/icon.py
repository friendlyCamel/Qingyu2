from PIL import Image,ImageDraw
import math
im=Image.new("RGBA",(512,512))
d=ImageDraw.Draw(im)
d.rounded_rectangle((12,12,500,500),116,fill="#0b6865")
d.ellipse((257,65,431,239),fill="#ffcc69")
d.rounded_rectangle((98,103,319,389),35,fill="#f4fffa")
d.polygon([(98,350),(319,350),(319,389),(98,389)],fill="#f4fffa")
for y,l in [(165,232),(211,266),(257,224)]:
 d.rounded_rectangle((146,y,l,y+17),8,fill="#16817b")
d.ellipse((218,239,380,401),fill="#0b6865")
d.ellipse((242,263,356,377),fill="#92ddd3")
d.rounded_rectangle((199,302,421,377),36,fill="#92ddd3")
for x in [242,308,374]:
 d.rounded_rectangle((x,395,x+19,444),10,fill="#ffffff")
im.save("qingyu.ico",sizes=[(n,n) for n in (16,20,24,32,40,48,64,128,256)])
