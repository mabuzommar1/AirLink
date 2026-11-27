"""Reconstructed paper-plane brand mark; original conversation image was unavailable."""
from pathlib import Path
from PIL import Image, ImageDraw
import json
root = Path(__file__).resolve().parent.parent
canvas = Image.new('RGB', (1024, 1024), '#080b08')
d = ImageDraw.Draw(canvas)
d.rounded_rectangle((60, 60, 964, 964), radius=228, fill='#b2ff40')
d.polygon([(245, 300), (815, 512), (245, 724), (355, 550), (650, 512), (355, 474)], fill='#080b08')
def save(path, size):
    path.parent.mkdir(parents=True, exist_ok=True)
    canvas.resize((size, size), Image.Resampling.LANCZOS).save(path)
for density, size in [('mdpi',48), ('hdpi',72), ('xhdpi',96), ('xxhdpi',144), ('xxxhdpi',192)]:
    save(root/f'android/app/src/main/res/mipmap-{density}/ic_launcher.png',size)
for entry in json.loads((root/'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json').read_text())['images']:
    if 'filename' in entry: save(root/'ios/Runner/Assets.xcassets/AppIcon.appiconset'/entry['filename'], round(float(entry['size'].split('x')[0])*float(entry['scale'][:-1])))
for entry in json.loads((root/'macos/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json').read_text())['images']:
    if 'filename' in entry: save(root/'macos/Runner/Assets.xcassets/AppIcon.appiconset'/entry['filename'], round(float(entry['size'].split('x')[0])*float(entry['scale'][:-1])))
canvas.save(root/'windows/runner/resources/app_icon.ico', sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])
save(root/'assets/airlink-icon.png',512)
save(root/'web/favicon.png',32)
for name in ['Icon-192.png','Icon-maskable-192.png']: save(root/'web/icons'/name,192)
for name in ['Icon-512.png','Icon-maskable-512.png']: save(root/'web/icons'/name,512)
print('AirLink icons generated for all native targets.')
