# dmgbuild supplies volume_name and the command-line defines.
app = f"{volume_name}.app"
files = [f".build/{app}"]
symlinks = {"Applications": "/Applications"}
icon = f".build/{app}/Contents/Resources/AppIcon.icns"
format = "UDZO"

background = defines["background"]
window_rect = ((100, 100), (768, 512))
icon_size = 128
text_size = 14
# Align the app with the glow and center the arrow between the icons.
icon_locations = {app: (207, 210), "Applications": (561, 210)}
